import { randomUUID } from "node:crypto";

import { FieldValue, Timestamp } from "firebase-admin/firestore";
import { onSchedule } from "firebase-functions/v2/scheduler";

import {
  dailyReminderDedupeKey,
  dailyReminderRetryDelayMs,
  MISSION_QUEUE_LEASE_MS,
  MISSION_QUEUE_MAX_ATTEMPTS,
  MISSION_QUEUE_MAX_PAGES,
  MISSION_QUEUE_PAGE_SIZE,
  missionQueueClaimDecision,
  reminderWindowForDate,
  type ReminderQueueStatus,
} from "../domain/daily_missions";
import { localDateIso } from "../domain/time";
import { db, paths } from "../lib/firestore";
import { log, logError } from "../lib/logger";
import {
  hasEligibleMissionForDate,
  readReminderContext,
} from "./daily_missions";
import { sendNotificationToUser } from "./send_notification";

export type DailyReminderJobOutcome =
  | "accepted"
  | "suppressed"
  | "retry"
  | "expired"
  | "skipped";

export interface DailyReminderSweepResult {
  pages: number;
  candidates: number;
  accepted: number;
  suppressed: number;
  retried: number;
  expired: number;
  skipped: number;
}

function errorCode(error: unknown): string {
  if (error && typeof error === "object" && "code" in error) {
    const code = (error as { code?: unknown }).code;
    if (typeof code === "string" && code.length <= 120) return code;
  }
  return error instanceof Error ? error.name : "unknown";
}

async function finishJob(
  ref: FirebaseFirestore.DocumentReference,
  claimToken: string,
  fields: Record<string, unknown>,
): Promise<boolean> {
  const firestore = db();
  return firestore.runTransaction(async (tx) => {
    const snapshot = await tx.get(ref);
    if (snapshot.get("workerClaim") !== claimToken) return false;
    tx.update(ref, {
      ...fields,
      workerClaim: FieldValue.delete(),
      leaseUntil: FieldValue.delete(),
      updatedAt: FieldValue.serverTimestamp(),
    });
    return true;
  });
}

async function retryOrExpireJob(
  jobRef: FirebaseFirestore.DocumentReference,
  claimToken: string,
  attempts: number,
  now: Date,
  windowEnd: Date,
  reasonCode: string,
): Promise<DailyReminderJobOutcome> {
  if (attempts >= MISSION_QUEUE_MAX_ATTEMPTS) {
    await finishJob(jobRef, claimToken, {
      status: "expired",
      reason: "retry_exhausted",
      lastErrorCode: reasonCode,
      nextAttemptAt: FieldValue.delete(),
    });
    log("notifications", "daily_reminder_expired", {
      attempts,
      reason: "retry_exhausted",
    });
    return "expired";
  }
  const retryAt = now.getTime() + dailyReminderRetryDelayMs(attempts);
  if (retryAt >= windowEnd.getTime()) {
    await finishJob(jobRef, claimToken, {
      status: "expired",
      reason: "window_ended",
      lastErrorCode: reasonCode,
      nextAttemptAt: FieldValue.delete(),
    });
    log("notifications", "daily_reminder_expired", {
      attempts,
      reason: "window_ended",
    });
    return "expired";
  }
  await finishJob(jobRef, claimToken, {
    status: "retry",
    lastErrorCode: reasonCode,
    nextAttemptAt: Timestamp.fromMillis(retryAt),
  });
  log("notifications", "daily_reminder_retry_scheduled", {
    attempts,
    retryDelayMs: retryAt - now.getTime(),
  });
  return "retry";
}

/**
 * Processes one indexed queue job: claim with a lease, recheck current
 * mission/completion/access/consent/preferences at the decision point, send
 * one consolidated parent reminder, and record a bounded retry or terminal
 * outcome. External FCM acceptance is not proof of device delivery.
 */
export async function processDailyReminderJob(
  jobId: string,
  now = new Date(),
): Promise<DailyReminderJobOutcome> {
  const firestore = db();
  const jobRef = firestore.doc(`${paths.scheduledNotifications}/${jobId}`);
  const nowMillis = now.getTime();
  const claimToken = randomUUID();
  const leaseUntil = Timestamp.fromMillis(nowMillis + MISSION_QUEUE_LEASE_MS);

  type Claim =
    | { claimed: false; outcome: DailyReminderJobOutcome }
    | { claimed: true; job: FirebaseFirestore.DocumentData };
  const claim = await firestore.runTransaction(async (tx): Promise<Claim> => {
    const snapshot = await tx.get(jobRef);
    if (!snapshot.exists) return { claimed: false, outcome: "skipped" };
    const job = snapshot.data() ?? {};
    if (job.type !== "daily_reminder") {
      return { claimed: false, outcome: "skipped" };
    }
    if (typeof job.uid !== "string" || typeof job.localDate !== "string") {
      tx.update(jobRef, {
        status: "suppressed",
        reason: "malformed_job",
        nextAttemptAt: FieldValue.delete(),
        updatedAt: FieldValue.serverTimestamp(),
      });
      return { claimed: false, outcome: "suppressed" };
    }
    const decision = missionQueueClaimDecision(job, nowMillis);
    if (decision === "expire") {
      tx.update(jobRef, {
        status: "expired",
        reason: "retry_exhausted",
        lastErrorCode: "retry_exhausted",
        nextAttemptAt: FieldValue.delete(),
        workerClaim: FieldValue.delete(),
        leaseUntil: FieldValue.delete(),
        updatedAt: FieldValue.serverTimestamp(),
      });
      return { claimed: false, outcome: "expired" };
    }
    if (decision !== "claim") {
      return { claimed: false, outcome: "skipped" };
    }

    const notificationRef = firestore.doc(
      `${paths.notifications(job.uid)}/${dailyReminderDedupeKey(job.localDate)}`,
    );
    const notification = await tx.get(notificationRef);
    if (
      notification.exists &&
      (notification.get("status") === "accepted" || notification.get("sentAt"))
    ) {
      tx.update(jobRef, {
        status: "accepted",
        acceptedAt:
          notification.get("acceptedAt") ?? FieldValue.serverTimestamp(),
        completedAt: FieldValue.serverTimestamp(),
        nextAttemptAt: FieldValue.delete(),
        workerClaim: FieldValue.delete(),
        leaseUntil: FieldValue.delete(),
        updatedAt: FieldValue.serverTimestamp(),
      });
      return { claimed: false, outcome: "accepted" };
    }

    const attempts = Number(job.attempts ?? 0) + 1;
    tx.update(jobRef, {
      status: "processing",
      attempts,
      workerClaim: claimToken,
      leaseUntil,
      nextAttemptAt: leaseUntil,
      lastAttemptAt: FieldValue.serverTimestamp(),
      lastErrorCode: FieldValue.delete(),
      updatedAt: FieldValue.serverTimestamp(),
    });
    return { claimed: true, job: { ...job, attempts } };
  });

  if (!claim.claimed) return claim.outcome;
  const uid = String(claim.job.uid);
  const localDate = String(claim.job.localDate);
  const attempts = Number(claim.job.attempts);

  const finishSuppressed = async (
    reason: string,
  ): Promise<DailyReminderJobOutcome> => {
    await finishJob(jobRef, claimToken, {
      status: "suppressed",
      reason,
      nextAttemptAt: FieldValue.delete(),
    });
    log("notifications", "daily_reminder_suppressed", { attempts, reason });
    return "suppressed";
  };
  const finishExpired = async (
    reason: string,
    code?: string,
  ): Promise<DailyReminderJobOutcome> => {
    await finishJob(jobRef, claimToken, {
      status: "expired",
      reason,
      ...(code ? { lastErrorCode: code } : {}),
      nextAttemptAt: FieldValue.delete(),
    });
    log("notifications", "daily_reminder_expired", { attempts, reason });
    return "expired";
  };

  try {
    const context = await readReminderContext(uid);
    if (!context.parentExists) return await finishSuppressed("parent_missing");
    if (context.deletionBlocked) {
      return await finishSuppressed("account_deletion");
    }
    if (!context.consentCurrent) {
      return await finishSuppressed("consent_required");
    }
    if (!context.consentAllowsNotifications) {
      return await finishSuppressed("notifications_purpose_disabled");
    }
    if (!context.dailyReminder) {
      return await finishSuppressed("preference_disabled");
    }

    const currentLocalDate = localDateIso(now, context.timezone);
    if (currentLocalDate !== localDate) {
      return await finishExpired("stale_local_date");
    }

    const window = reminderWindowForDate(
      localDate,
      context.preferredTime,
      context.timezone,
    );
    if (!window) return await finishSuppressed("quiet_window");
    if (now.getTime() < window.start.getTime()) {
      // The parent changed time/timezone after this job was scheduled. Give
      // back the attempt and wait for the recomputed window start.
      const priorAttempts = Math.max(0, attempts - 1);
      const status: ReminderQueueStatus =
        priorAttempts > 0 ? "retry" : "pending";
      await finishJob(jobRef, claimToken, {
        status,
        attempts: priorAttempts,
        dueAt: Timestamp.fromDate(window.start),
        windowEndsAt: Timestamp.fromDate(window.end),
        expiresAt: Timestamp.fromDate(window.end),
        timezone: context.timezone,
        preferredTime: context.preferredTime,
        nextAttemptAt: Timestamp.fromDate(window.start),
        reason: FieldValue.delete(),
      });
      return "skipped";
    }
    if (now.getTime() >= window.end.getTime()) {
      return await finishExpired("window_ended");
    }

    const eligible = await hasEligibleMissionForDate(uid, localDate, now);
    if (!eligible) return await finishSuppressed("no_eligible_missions");

    let accepted = false;
    try {
      accepted = await sendNotificationToUser(
        uid,
        {
          type: "daily_reminder",
          title: "Letrando",
          body: "\u{1F31F} Hora da nossa aventura de hoje!",
        },
        dailyReminderDedupeKey(localDate),
      );
    } catch (error) {
      const code = errorCode(error);
      logError("notifications", "daily_reminder_send_failed", {
        attempts,
        errorCode: code,
      });
      return await retryOrExpireJob(
        jobRef,
        claimToken,
        attempts,
        now,
        window.end,
        code,
      );
    }

    if (accepted) {
      await finishJob(jobRef, claimToken, {
        status: "accepted",
        acceptedAt: FieldValue.serverTimestamp(),
        completedAt: FieldValue.serverTimestamp(),
        nextAttemptAt: FieldValue.delete(),
        reason: FieldValue.delete(),
      });
      log("notifications", "daily_reminder_accepted", { attempts });
      return "accepted";
    }

    const notification = await firestore
      .doc(`${paths.notifications(uid)}/${dailyReminderDedupeKey(localDate)}`)
      .get();
    if (
      notification.get("status") === "accepted" ||
      notification.get("sentAt")
    ) {
      await finishJob(jobRef, claimToken, {
        status: "accepted",
        acceptedAt:
          notification.get("acceptedAt") ?? FieldValue.serverTimestamp(),
        completedAt: FieldValue.serverTimestamp(),
        nextAttemptAt: FieldValue.delete(),
      });
      return "accepted";
    }
    if (notification.get("status") === "suppressed") {
      return await finishSuppressed("notifications_suppressed");
    }
    return await retryOrExpireJob(
      jobRef,
      claimToken,
      attempts,
      now,
      window.end,
      "delivery_retry",
    );
  } catch (error) {
    const code = errorCode(error);
    logError("notifications", "daily_reminder_job_failed", {
      attempts,
      errorCode: code,
    });
    return await retryOrExpireJob(
      jobRef,
      claimToken,
      attempts,
      now,
      // If context/window could not be resolved, cap the retry by the lease
      // horizon already stored on the job so a broken job cannot loop forever.
      new Date(now.getTime() + 60 * 60_000),
      code,
    );
  }
}

/**
 * Indexed, paginated sweep of due reminder jobs. It never scans parents or
 * children globally; only due queue docs enter the loop.
 */
export async function runDailyReminderSweep(
  now = new Date(),
): Promise<DailyReminderSweepResult> {
  const firestore = db();
  const nowTimestamp = Timestamp.fromDate(now);
  const result: DailyReminderSweepResult = {
    pages: 0,
    candidates: 0,
    accepted: 0,
    suppressed: 0,
    retried: 0,
    expired: 0,
    skipped: 0,
  };
  let cursor: FirebaseFirestore.QueryDocumentSnapshot | null = null;

  while (result.pages < MISSION_QUEUE_MAX_PAGES) {
    let query = firestore
      .collection(paths.scheduledNotifications)
      .where("type", "==", "daily_reminder")
      .where("status", "in", ["pending", "retry", "processing"])
      .where("nextAttemptAt", "<=", nowTimestamp)
      .orderBy("nextAttemptAt", "asc")
      .limit(MISSION_QUEUE_PAGE_SIZE);
    if (cursor) query = query.startAfter(cursor);
    const snapshot = await query.get();
    if (snapshot.empty) break;
    result.pages += 1;

    for (const document of snapshot.docs) {
      cursor = document;
      result.candidates += 1;
      try {
        const outcome = await processDailyReminderJob(document.id, now);
        if (outcome === "accepted") result.accepted += 1;
        else if (outcome === "suppressed") result.suppressed += 1;
        else if (outcome === "retry") result.retried += 1;
        else if (outcome === "expired") result.expired += 1;
        else result.skipped += 1;
      } catch (error) {
        result.skipped += 1;
        logError("notifications", "daily_reminder_job_crashed", {
          errorCode: errorCode(error),
        });
      }
    }
    if (snapshot.size < MISSION_QUEUE_PAGE_SIZE) break;
  }

  log("notifications", "daily_reminder_sweep_done", { ...result });
  return result;
}

/**
 * Durable daily reminder sweep (T18, ADR 0027). Replaces the legacy hourly
 * parentwide scan: the queue is indexed by due time and every send revalidates
 * mission, completion, access, consent and preferences.
 */
export const sendDailyReminders = onSchedule(
  {
    schedule: "every 5 minutes",
    timeZone: "UTC",
    region: "southamerica-east1",
    timeoutSeconds: 120,
  },
  async () => {
    await runDailyReminderSweep();
  },
);
