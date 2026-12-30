import { FieldValue, Timestamp } from "firebase-admin/firestore";
import { HttpsError, onCall } from "firebase-functions/v2/https";

import { reauthRefusal } from "../domain/account_deletion";
import {
  CHILD_ID_FIELD_COLLECTIONS,
  CHILD_KEYED_COLLECTIONS,
  childDeletionIds,
  childDeletionNextAttemptMs,
  parseChildDeletionRequest,
} from "../domain/child_deletion";
import { requireNoPendingDeletion } from "../lib/deletion";
import { db, paths } from "../lib/firestore";
import { callableOptions, requireAuth } from "../lib/guards";
import { log, logError } from "../lib/logger";
import {
  logReminderScheduleError,
  rescheduleDailyReminderQueue,
} from "../notifications/daily_missions";

const DELETE_PAGE_SIZE = 200;
const SWEEP_PAGE_SIZE = 50;

function errorCode(error: unknown): string {
  const code = (error as { code?: unknown } | null)?.code;
  if (typeof code === "string" || typeof code === "number") return String(code).slice(0, 120);
  return error instanceof Error ? error.name : "unknown";
}

/** Idempotent: deleting what is already gone is not an error. */
async function deleteChildData(uid: string, childIds: string[]): Promise<void> {
  const firestore = db();
  for (const childId of childIds) {
    // Bookmarks, daily missions and daily summaries live under the profile.
    await firestore.recursiveDelete(
      firestore.collection(paths.children(uid)).doc(childId),
    );
    for (const collection of CHILD_KEYED_COLLECTIONS) {
      await firestore.doc(`users/${uid}/${collection}/${childId}`).delete();
    }
    for (const collection of CHILD_ID_FIELD_COLLECTIONS) {
      const owned = firestore
        .collection(`users/${uid}/${collection}`)
        .where("childId", "==", childId)
        .limit(DELETE_PAGE_SIZE);
      for (;;) {
        const snapshot = await owned.get();
        if (snapshot.empty) break;
        const batch = firestore.batch();
        for (const document of snapshot.docs) batch.delete(document.ref);
        await batch.commit();
      }
    }
  }
}

/**
 * Finishes one job and removes it, so nothing keeps pointing at the child. A
 * failure leaves the job for the sweep. Two runs at once are harmless.
 */
async function processChildDeletion(jobId: string): Promise<boolean> {
  const jobRef = db().collection(paths.childDeletionJobs).doc(jobId);
  const job = await jobRef.get();
  if (!job.exists) return true;
  const uid = job.get("uid") as string;
  const attempts = Number(job.get("attempts") ?? 0) + 1;
  try {
    await deleteChildData(uid, job.get("childIds") as string[]);
    await jobRef.delete();
    log("deletion", "child_deletion_completed", { attempts });
  } catch (error) {
    logError("deletion", "child_deletion_failed", {
      attempts,
      errorCode: errorCode(error),
    });
    // If this write fails too, the time set at creation still brings it back.
    await jobRef.update({
      attempts,
      nextAttemptAt: Timestamp.fromMillis(
        childDeletionNextAttemptMs(attempts, Date.now()),
      ),
    }).catch(() => undefined);
    return false;
  }
  // The removed child may have been the only reason for today's reminder.
  try {
    await rescheduleDailyReminderQueue(uid);
  } catch (error) {
    logReminderScheduleError("child_deletion_reminder_sync_failed", error);
  }
  return true;
}

/** Retries due jobs; called by the scheduled deletion sweep. */
export async function runChildDeletionSweep(nowMillis = Date.now()): Promise<void> {
  const due = await db()
    .collection(paths.childDeletionJobs)
    .where("nextAttemptAt", "<=", Timestamp.fromMillis(nowMillis))
    .orderBy("nextAttemptAt")
    .limit(SWEEP_PAGE_SIZE)
    .get();
  for (const job of due.docs) {
    try {
      await processChildDeletion(job.id);
    } catch (error) {
      logError("deletion", "child_deletion_job_crashed", { errorCode: errorCode(error) });
    }
  }
}

/**
 * Deletes one child of the signed-in parent, keeping the account (ADR 0031).
 *
 * The profile goes first, in the same transaction that records the job. Every
 * writer of child data requires the profile to exist when it commits, so
 * nothing new can appear while the rest is being removed. Consent is not
 * required: a parent who has not accepted new terms may still delete data.
 */
export const deleteChildProfile = onCall(
  callableOptions({ timeoutSeconds: 120 }),
  async (request) => {
    const uid = requireAuth(request);
    const input = parseChildDeletionRequest(request.data);
    if (!input) {
      throw new HttpsError("invalid-argument", "Perfil da criança inválido.");
    }
    const reauth = reauthRefusal(
      request.auth?.token?.auth_time,
      Math.floor(Date.now() / 1000),
    );
    if (reauth) {
      throw new HttpsError(
        "failed-precondition",
        "Reautentique-se antes de excluir o perfil.",
        reauth,
      );
    }
    await requireNoPendingDeletion(uid);

    const firestore = db();
    const children = firestore.collection(paths.children(uid));
    const jobId = `${uid}_${input.childId}`;
    const jobRef = firestore.collection(paths.childDeletionJobs).doc(jobId);
    const migrationRef = firestore.doc(paths.primaryChildMigration(uid));

    const pending = await firestore.runTransaction(async (tx) => {
      const [job, migration, child] = await Promise.all([
        tx.get(jobRef),
        tx.get(migrationRef),
        tx.get(children.doc(input.childId)),
      ]);
      // A lost response or a second tap: the profile is already gone.
      if (!child.exists) return job.exists;

      const childIds = childDeletionIds(input.childId, migration.data());
      const now = Date.now();
      tx.set(jobRef, {
        uid,
        childIds,
        attempts: 0,
        createdAt: FieldValue.serverTimestamp(),
        // This call does the work; the sweep only takes over if it does not.
        nextAttemptAt: Timestamp.fromMillis(childDeletionNextAttemptMs(1, now)),
      });
      for (const childId of childIds) tx.delete(children.doc(childId));
      if (childIds.length > 1) tx.delete(migrationRef);
      return true;
    });

    const completed = pending ? await processChildDeletion(jobId) : true;
    return { ok: true, status: completed ? "completed" : "processing" };
  },
);
