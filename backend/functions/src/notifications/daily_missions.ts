import { FieldValue, Timestamp } from "firebase-admin/firestore";
import { HttpsError } from "firebase-functions/v2/https";

import { deletionBlocksOperations } from "../domain/account_deletion";
import { validTimezone } from "../domain/active_time";
import { canAccessModule } from "../domain/content_access";
import { consentAllowsPurpose, consentRefusal } from "../domain/consent";
import {
  DAILY_MISSION_SCHEMA_VERSION,
  DAILY_REMINDER_QUEUE_TYPE,
  dailyReminderQueueDocId,
  isMissionStatusActive,
  reminderWindowForDate,
  type DailyMissionStatus,
  type ReminderQueueStatus,
} from "../domain/daily_missions";
import { localDateIso } from "../domain/time";
import {
  db,
  DEFAULT_PREFERENCES_ID,
  paths,
  PREMIUM_ENTITLEMENT_ID,
} from "../lib/firestore";
import { logError } from "../lib/logger";
import {
  entitlementSnapshot,
  hasLessonAccess,
} from "../learning/lesson_access";

export interface ReminderContext {
  parentExists: boolean;
  dailyReminder: boolean;
  timezone: string;
  preferredTime: string;
  consentRecord: Record<string, unknown> | null;
  consentCurrent: boolean;
  consentAllowsNotifications: boolean;
  deletionBlocked: boolean;
  preferencesUpdatedAtMillis: number | null;
}

function timestampMillis(value: unknown): number | null {
  if (value instanceof Date) return value.getTime();
  if (value instanceof Timestamp) return value.toMillis();
  if (typeof value === "number" && Number.isFinite(value)) return value;
  if (value && typeof value === "object") {
    const toMillis = (value as { toMillis?: unknown }).toMillis;
    if (typeof toMillis === "function") {
      const result = toMillis.call(value);
      return typeof result === "number" && Number.isFinite(result)
        ? result
        : null;
    }
  }
  return null;
}

export interface DailyMissionRecord extends Record<string, unknown> {
  localDate: string;
  childId: string;
  lessonId: string;
  timezone: string;
  status: DailyMissionStatus;
}

function defaultPreferencesRef(uid: string) {
  return db().doc(
    `${paths.notificationPreferences(uid)}/${DEFAULT_PREFERENCES_ID}`,
  );
}

/** Current parent settings + safety gates read at the decision point. */
export async function readReminderContext(
  uid: string,
): Promise<ReminderContext> {
  const firestore = db();
  const [userSnap, prefsSnap, consentSnap, deletionSnap] = await Promise.all([
    firestore.doc(paths.user(uid)).get(),
    defaultPreferencesRef(uid).get(),
    firestore.doc(paths.parentConsent(uid)).get(),
    firestore.doc(paths.accountDeletion(uid)).get(),
  ]);
  const prefsTimezone = prefsSnap.get("timezone");
  const userTimezone = userSnap.get("timezone");
  const timezone = validTimezone(
    typeof prefsTimezone === "string" && prefsTimezone.length > 0
      ? prefsTimezone
      : userTimezone,
  );
  const rawPreferredTime = prefsSnap.get("preferredTime");
  const preferredTime = typeof rawPreferredTime === "string"
    ? rawPreferredTime
    : "18:00";
  const consentRecord = consentSnap.exists
    ? (consentSnap.data() ?? null)
    : null;
  const deletionStatus = deletionSnap.exists
    ? deletionSnap.get("status")
    : undefined;
  return {
    parentExists: userSnap.exists,
    dailyReminder: prefsSnap.get("dailyReminder") === true,
    timezone,
    preferredTime,
    consentRecord,
    consentCurrent: consentRefusal(consentRecord, uid) === null,
    consentAllowsNotifications: consentAllowsPurpose(
      consentRecord,
      uid,
      "notifications",
    ),
    deletionBlocked:
      deletionSnap.exists && deletionBlocksOperations(deletionStatus),
    preferencesUpdatedAtMillis: timestampMillis(prefsSnap.get("updatedAt")),
  };
}

/**
 * Ensures one server-owned daily mission for an owned child and today's local
 * date. Only the child's current lesson is considered, and only when it is
 * published and accessible under the entitlement authority. Returns null when
 * there is no eligible mission (the caller sends no reminder).
 */
export async function ensureDailyMissionForChild(
  uid: string,
  childId: string,
  now = new Date(),
): Promise<DailyMissionRecord | null> {
  const firestore = db();
  const context = await readReminderContext(uid);
  const localDate = localDateIso(now, context.timezone);
  const childRef = firestore.collection(paths.children(uid)).doc(childId);
  const missionRef = firestore
    .collection(paths.dailyMissions(uid, childId))
    .doc(localDate);

  const mission = await firestore.runTransaction(async (tx) => {
    const [childSnap, missionSnap] = await Promise.all([
      tx.get(childRef),
      tx.get(missionRef),
    ]);
    if (!childSnap.exists) {
      throw new HttpsError("not-found", "Perfil da criança não encontrado.");
    }
    const existing = missionSnap.exists
      ? (missionSnap.data() ?? null)
      : null;
    if (existing?.status === "completed") {
      return existing as DailyMissionRecord;
    }
    if (existing && !isMissionStatusActive(existing.status)) {
      return null;
    }

    const currentLessonId = childSnap.get("currentLessonId");
    if (typeof currentLessonId !== "string" || currentLessonId.length === 0) {
      return null;
    }
    const lessonSnap = await tx.get(
      firestore.collection(paths.lessons).doc(currentLessonId),
    );
    const lesson = lessonSnap.exists ? lessonSnap.data() ?? {} : null;
    if (!lesson || lesson.published !== true) return null;
    const courseId = childSnap.get("currentCourseId");
    if (
      typeof lesson.courseId !== "string" ||
      (typeof courseId === "string" && lesson.courseId !== courseId)
    ) {
      return null;
    }
    if (!(await hasLessonAccess(tx, uid, lesson))) return null;

    if (existing) {
      const updates: Record<string, unknown> = {};
      if (existing.lessonId !== currentLessonId) {
        updates.lessonId = currentLessonId;
      }
      if (existing.timezone !== context.timezone) {
        updates.timezone = context.timezone;
      }
      if (Object.keys(updates).length > 0) {
        tx.update(missionRef, {
          ...updates,
          updatedAt: FieldValue.serverTimestamp(),
        });
        return {
          ...existing,
          ...updates,
        } as DailyMissionRecord;
      }
      return existing as DailyMissionRecord;
    }

    const created: Record<string, unknown> = {
      schemaVersion: DAILY_MISSION_SCHEMA_VERSION,
      localDate,
      childId,
      lessonId: currentLessonId,
      timezone: context.timezone,
      status: "pending",
      createdAt: FieldValue.serverTimestamp(),
      updatedAt: FieldValue.serverTimestamp(),
    };
    tx.create(missionRef, created);
    return created as DailyMissionRecord;
  });

  if (mission && isMissionStatusActive(mission.status)) {
    await scheduleDailyReminderJob(uid, localDate, context, now);
  }
  return mission;
}

function queueRefFor(uid: string, localDate: string) {
  return db().doc(
    `${paths.scheduledNotifications}/${dailyReminderQueueDocId(uid, localDate)}`,
  );
}

/**
 * Creates or refreshes the single parent/day reminder queue job. Existing
 * terminal outcomes are never reopened, except a job suppressed only because
 * the old time preference had no valid window and a preference update now
 * provides one. Retry backoff is preserved unless the schedule itself changed.
 */
async function scheduleDailyReminderJob(
  uid: string,
  localDate: string,
  context: ReminderContext,
  now: Date,
  forceReschedule = false,
): Promise<boolean> {
  const window = reminderWindowForDate(
    localDate,
    context.preferredTime,
    context.timezone,
  );
  if (!window || now.getTime() >= window.end.getTime()) return false;
  const firestore = db();
  const queueRef = queueRefFor(uid, localDate);
  const dueAt = window.start;
  const nextAttempt =
    dueAt.getTime() > now.getTime() ? dueAt : now;
  const dueTimestamp = Timestamp.fromDate(dueAt);
  const nextAttemptTimestamp = Timestamp.fromDate(nextAttempt);
  const windowEndTimestamp = Timestamp.fromDate(window.end);
  const preferencesUpdatedAt = context.preferencesUpdatedAtMillis === null
    ? null
    : Timestamp.fromMillis(context.preferencesUpdatedAtMillis);
  const schedule = {
    timezone: context.timezone,
    preferredTime: context.preferredTime,
    dueAt: dueTimestamp,
    windowEndsAt: windowEndTimestamp,
    expiresAt: windowEndTimestamp,
    ...(preferencesUpdatedAt ? { preferencesUpdatedAt } : {}),
  };

  return firestore.runTransaction(async (tx) => {
    const snapshot = await tx.get(queueRef);
    if (!snapshot.exists) {
      tx.create(queueRef, {
        schemaVersion: 1,
        type: DAILY_REMINDER_QUEUE_TYPE,
        uid,
        localDate,
        ...schedule,
        status: "pending",
        attempts: 0,
        nextAttemptAt: nextAttemptTimestamp,
        createdAt: FieldValue.serverTimestamp(),
        updatedAt: FieldValue.serverTimestamp(),
      });
      return true;
    }

    const data = snapshot.data() ?? {};
    // Two rapid preference updates can have triggers finish out of order.
    // Never let an older preference snapshot overwrite a newer schedule.
    const storedPrefsMillis = timestampMillis(data.preferencesUpdatedAt);
    if (
      context.preferencesUpdatedAtMillis !== null &&
      storedPrefsMillis !== null &&
      storedPrefsMillis > context.preferencesUpdatedAtMillis
    ) {
      return false;
    }
    const status = String(data.status) as ReminderQueueStatus;
    if (
      status === "accepted" ||
      status === "processing" ||
      !["pending", "retry", "suppressed", "expired"].includes(status)
    ) {
      // A live worker owns processing jobs; accepted reminders are final.
      return false;
    }
    const reopenable = status === "suppressed" &&
      ["quiet_window", "no_active_mission", "window_ended"].includes(
        String(data.reason ?? ""),
      );
    if (status === "expired" || (status === "suppressed" && !reopenable)) {
      return false;
    }
    const scheduleChanged =
      data.timezone !== context.timezone ||
      data.preferredTime !== context.preferredTime ||
      data.windowEndsAt?.toMillis?.() !== window.end.getTime();
    if (!forceReschedule && !reopenable && !scheduleChanged) return true;

    if (reopenable) {
      tx.update(queueRef, {
        ...schedule,
        status: "pending",
        attempts: 0,
        nextAttemptAt: nextAttemptTimestamp,
        reason: FieldValue.delete(),
        lastErrorCode: FieldValue.delete(),
        workerClaim: FieldValue.delete(),
        leaseUntil: FieldValue.delete(),
        updatedAt: FieldValue.serverTimestamp(),
      });
    } else {
      tx.update(queueRef, {
        ...schedule,
        nextAttemptAt: nextAttemptTimestamp,
        updatedAt: FieldValue.serverTimestamp(),
      });
    }
    return true;
  });
}

async function hasActiveMissionForDate(
  uid: string,
  localDate: string,
): Promise<boolean> {
  const firestore = db();
  const children = await firestore.collection(paths.children(uid)).get();
  for (const child of children.docs) {
    const mission = await firestore
      .doc(`${paths.dailyMissions(uid, child.id)}/${localDate}`)
      .get();
    if (mission.exists && isMissionStatusActive(mission.get("status"))) {
      return true;
    }
  }
  return false;
}

/**
 * Called after a reminder preference/timezone change and at the decision
 * point: recomputes the parent's local date/window, refreshes a pending job,
 * or suppresses a stale job when there is no active mission or valid window.
 */
export async function rescheduleDailyReminderQueue(
  uid: string,
  now = new Date(),
): Promise<void> {
  const firestore = db();
  const context = await readReminderContext(uid);
  if (!context.parentExists) return;
  const localDate = localDateIso(now, context.timezone);
  const queueRef = queueRefFor(uid, localDate);
  const active = await hasActiveMissionForDate(uid, localDate);
  const window = reminderWindowForDate(
    localDate,
    context.preferredTime,
    context.timezone,
  );

  if (!active || !window || now.getTime() >= window.end.getTime()) {
    const reason = !active
      ? "no_active_mission"
      : window
        ? "window_ended"
        : "quiet_window";
    const status: ReminderQueueStatus = window && active ? "expired" : "suppressed";
    await firestore.runTransaction(async (tx) => {
      const snapshot = await tx.get(queueRef);
      if (!snapshot.exists) return;
      const current = String(snapshot.get("status"));
      if (current !== "pending" && current !== "retry") return;
      tx.update(queueRef, {
        status,
        reason,
        nextAttemptAt: FieldValue.delete(),
        updatedAt: FieldValue.serverTimestamp(),
      });
    });
    return;
  }
  await scheduleDailyReminderJob(uid, localDate, context, now, true);
}

/** Marks today's mission in progress after the child starts their lesson. */
export async function recordDailyMissionStarted(
  uid: string,
  childId: string,
  lessonId: string,
  now = new Date(),
): Promise<void> {
  const childSnap = await db().collection(paths.children(uid)).doc(childId).get();
  if (!childSnap.exists || childSnap.get("currentLessonId") !== lessonId) {
    return;
  }
  const mission = await ensureDailyMissionForChild(uid, childId, now);
  if (
    !mission ||
    mission.lessonId !== lessonId ||
    mission.status !== "pending"
  ) {
    return;
  }
  await db()
    .doc(`${paths.dailyMissions(uid, childId)}/${mission.localDate}`)
    .update({
      status: "in_progress",
      startedAt: FieldValue.serverTimestamp(),
      updatedAt: FieldValue.serverTimestamp(),
    });
}

/** Completes an existing mission for the completion date; never creates one. */
export async function completeDailyMissionIfExists(
  uid: string,
  childId: string,
  localDate: string,
): Promise<void> {
  const firestore = db();
  const ref = firestore.doc(`${paths.dailyMissions(uid, childId)}/${localDate}`);
  await firestore.runTransaction(async (tx) => {
    const snapshot = await tx.get(ref);
    if (!snapshot.exists) return;
    if (!isMissionStatusActive(snapshot.get("status"))) return;
    tx.update(ref, {
      status: "completed",
      completedAt: FieldValue.serverTimestamp(),
      updatedAt: FieldValue.serverTimestamp(),
    });
  });
}

/** Whether a lesson is published and accessible under the current entitlement. */
export async function isLessonPublishedAndAccessible(
  uid: string,
  lessonId: unknown,
  now = new Date(),
): Promise<boolean> {
  if (typeof lessonId !== "string" || lessonId.length === 0) return false;
  const firestore = db();
  const lessonSnap = await firestore
    .collection(paths.lessons)
    .doc(lessonId)
    .get();
  if (!lessonSnap.exists || lessonSnap.get("published") !== true) return false;
  const lesson = lessonSnap.data() ?? {};
  if (typeof lesson.moduleId !== "string" || lesson.moduleId.length === 0) {
    return false;
  }
  const [moduleSnap, entitlementSnap] = await Promise.all([
    firestore.collection(paths.modules).doc(lesson.moduleId).get(),
    firestore
      .doc(`${paths.entitlements(uid)}/${PREMIUM_ENTITLEMENT_ID}`)
      .get(),
  ]);
  if (!moduleSnap.exists || moduleSnap.get("published") !== true) return false;
  return canAccessModule(
    moduleSnap.get("number"),
    entitlementSnapshot(entitlementSnap.data()),
    now,
  );
}

/**
 * Final gate immediately before a send: at least one child has an active
 * mission for that local date, has not completed a lesson today, and still has
 * an accessible published lesson. Child identifiers never leave this check.
 */
export async function hasEligibleMissionForDate(
  uid: string,
  localDate: string,
  now = new Date(),
): Promise<boolean> {
  const firestore = db();
  const children = await firestore.collection(paths.children(uid)).get();
  for (const child of children.docs) {
    const missionSnap = await firestore
      .doc(`${paths.dailyMissions(uid, child.id)}/${localDate}`)
      .get();
    if (!missionSnap.exists) continue;
    if (!isMissionStatusActive(missionSnap.get("status"))) continue;
    const summary = await firestore
      .doc(`${paths.dailySummaries(uid, child.id)}/${localDate}`)
      .get();
    if (Number(summary.get("lessonsCompleted") ?? 0) >= 1) continue;
    if (
      await isLessonPublishedAndAccessible(
        uid,
        missionSnap.get("lessonId"),
        now,
      )
    ) {
      return true;
    }
  }
  return false;
}

export function serializeDailyMission(
  mission: DailyMissionRecord | null,
  context: ReminderContext,
) {
  if (!mission) return null;
  const window = isMissionStatusActive(mission.status)
    ? reminderWindowForDate(
        mission.localDate,
        context.preferredTime,
        context.timezone,
      )
    : null;
  return {
    localDate: mission.localDate,
    lessonId: mission.lessonId,
    timezone: mission.timezone,
    status: mission.status,
    preferredTime: context.preferredTime,
    sendAt: window?.start.toISOString() ?? null,
    windowEndsAt: window?.end.toISOString() ?? null,
  };
}

export function logReminderScheduleError(message: string, error: unknown): void {
  const code =
    error && typeof error === "object" && "code" in error &&
    typeof (error as { code?: unknown }).code === "string"
      ? (error as { code: string }).code.slice(0, 120)
      : error instanceof Error
        ? error.name
        : "unknown";
  logError("notifications", message, { errorCode: code });
}
