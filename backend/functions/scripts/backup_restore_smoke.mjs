/**
 * Emulator-only backup -> isolated restore -> deletion-reapply drill (T20).
 *
 * Seeds two synthetic families in a source demo-* project namespace, takes a
 * logical backup, restores it into a fresh isolated demo-* namespace,
 * reapplies account-deletion tombstones and verifies that active family data
 * survives while deleted-family data, queues and notification endpoints are
 * scrubbed (tombstone + financial placeholder preserved). Emits aggregate
 * evidence without uids, names, tokens or other PII.
 */
import assert from "node:assert/strict";
import { randomBytes } from "node:crypto";
import { writeFileSync } from "node:fs";

import { initializeApp } from "firebase-admin/app";
import { getFirestore, Timestamp } from "firebase-admin/firestore";

import {
  assertEmulatorProject,
  backupFirestore,
  reapplyDeletions,
  restoreFirestore,
  summarizeBackup,
  wipeEmulatorProject,
} from "./firestore_backup_restore.mjs";

assert.match(
  process.env.FIRESTORE_EMULATOR_HOST ?? "",
  /^(localhost|127\.0\.0\.1):\d+$/,
  "FIRESTORE_EMULATOR_HOST must point to a local emulator",
);
const sourceProject = "demo-letrando-t20-source";
const targetProject = "demo-letrando-t20-restore";
assertEmulatorProject(sourceProject);
assertEmulatorProject(targetProject);

const run = randomBytes(4).toString("hex");
const activeUid = `active_${run}`;
const deletedUid = `deleted_${run}`;
const activeChild = `child_${run}`;
const deletedChild = `child_deleted_${run}`;
const activeToken = `synthetic_token_active_${run}`;
const deletedToken = `synthetic_token_deleted_${run}`;
const activeDevice = `device_active_${run}`;
const deletedDevice = `device_deleted_${run}`;
const now = Timestamp.now();

const sourceApp = initializeApp({ projectId: sourceProject }, "t20-source");
const targetApp = initializeApp({ projectId: targetProject }, "t20-target");
const source = getFirestore(sourceApp);
const target = getFirestore(targetApp);

function arg(name) {
  const index = process.argv.indexOf(`--${name}`);
  return index === -1 ? undefined : process.argv[index + 1];
}

async function seedFixtures(db) {
  // Active family: all normal data including a pending reminder queue job.
  await db.doc(`users/${activeUid}`).set({
    displayName: "Synthetic Active",
    locale: "pt-BR",
    timezone: "America/Sao_Paulo",
    onboardingState: "onboarding_complete",
    createdAt: now,
    updatedAt: now,
  });
  await db.doc(`users/${activeUid}/consent/current`).set({
    schemaVersion: 1,
    textVersion: "d07-placeholder-v1",
    purposes: { notifications: false, marketing: false, analytics: false },
    origin: "parent_app",
    uid: activeUid,
    acceptedAt: now,
    updatedAt: now,
  });
  await db.doc(`users/${activeUid}/children/${activeChild}`).set({
    name: "Synthetic Child",
    age: 5,
    avatarId: "orange",
    currentCourseId: "course_001",
    currentLessonId: "lesson_001",
    createdAt: now,
    updatedAt: now,
  });
  await db.doc(`users/${activeUid}/children/${activeChild}/learningProgress/${activeChild}_lesson_001`).set({
    childId: activeChild,
    lessonId: "lesson_001",
    status: "completed",
    completedAt: now,
  });
  await db.doc(`users/${activeUid}/children/${activeChild}/dailySummaries/2026-12-18`).set({
    schemaVersion: 1,
    localDate: "2026-12-18",
    lessonsCompleted: 1,
  });
  await db.doc(`users/${activeUid}/children/${activeChild}/dailyMissions/2026-12-18`).set({
    schemaVersion: 1,
    localDate: "2026-12-18",
    lessonId: "lesson_001",
    timezone: "America/Sao_Paulo",
    status: "completed",
  });
  await db.doc(`users/${activeUid}/notificationPreferences/default`).set({
    dailyReminder: true,
    preferredTime: "18:00",
    timezone: "America/Sao_Paulo",
    updatedAt: now,
  });
  await db.doc(`users/${activeUid}/devices/${activeDevice}`).set({
    platform: "android",
    fcmToken: activeToken,
    tokenHash: `hash_active_${run}`,
    permission: "authorized",
    notificationsEnabled: true,
  });
  await db.doc(`notificationTokens/hash_active_${run}`).set({
    uid: activeUid,
    deviceId: activeDevice,
  });
  await db.doc(`notificationInstallations/${activeDevice}`).set({
    uid: activeUid,
    deviceId: activeDevice,
    tokenHash: `hash_active_${run}`,
  });
  await db.doc(`scheduledNotifications/daily_reminder_${activeUid}_2026-12-18`).set({
    schemaVersion: 1,
    type: "daily_reminder",
    uid: activeUid,
    localDate: "2026-12-18",
    status: "pending",
  });
  await db.doc(`users/${activeUid}/subscriptions/sub_active`).set({
    provider: "stripe",
    status: "active",
    amountCents: 1990,
  });
  await db.doc("modules/module_001").set({ number: 1, published: true });
  await db.doc("lessons/lesson_001").set({ moduleId: "module_001", published: true });

  // Deleted family: stale backup still contains child data alongside tombstone.
  await db.doc(`users/${deletedUid}`).set({
    displayName: "Synthetic Deleted",
    locale: "pt-BR",
    timezone: "America/Sao_Paulo",
    onboardingState: "onboarding_complete",
    createdAt: now,
    updatedAt: now,
  });
  await db.doc(`users/${deletedUid}/consent/current`).set({
    schemaVersion: 1,
    textVersion: "d07-placeholder-v1",
    purposes: { notifications: false, marketing: false, analytics: false },
    origin: "parent_app",
    uid: deletedUid,
    acceptedAt: now,
    updatedAt: now,
  });
  await db.doc(`users/${deletedUid}/children/${deletedChild}`).set({
    name: "Synthetic Child",
    age: 5,
    avatarId: "teal",
    currentCourseId: "course_001",
    currentLessonId: "lesson_001",
    createdAt: now,
    updatedAt: now,
  });
  await db.doc(`users/${deletedUid}/children/${deletedChild}/learningProgress/${deletedChild}_lesson_001`).set({
    childId: deletedChild,
    lessonId: "lesson_001",
    status: "completed",
    completedAt: now,
  });
  await db.doc(`users/${deletedUid}/children/${deletedChild}/dailyMissions/2026-12-18`).set({
    schemaVersion: 1,
    localDate: "2026-12-18",
    lessonId: "lesson_001",
    timezone: "America/Sao_Paulo",
    status: "pending",
  });
  await db.doc(`users/${deletedUid}/devices/${deletedDevice}`).set({
    platform: "android",
    fcmToken: deletedToken,
    tokenHash: `hash_deleted_${run}`,
    permission: "authorized",
    notificationsEnabled: true,
  });
  await db.doc(`notificationTokens/hash_deleted_${run}`).set({
    uid: deletedUid,
    deviceId: deletedDevice,
  });
  await db.doc(`notificationInstallations/${deletedDevice}`).set({
    uid: deletedUid,
    deviceId: deletedDevice,
    tokenHash: `hash_deleted_${run}`,
  });
  await db.doc(`scheduledNotifications/daily_reminder_${deletedUid}_2026-12-18`).set({
    schemaVersion: 1,
    type: "daily_reminder",
    uid: deletedUid,
    localDate: "2026-12-18",
    status: "pending",
  });
  await db.doc(`users/${deletedUid}/billing/trial`).set({ state: "consumed" });
  await db.doc(`users/${deletedUid}/deletion/current`).set({
    schemaVersion: 1,
    flowVersion: "t08b-placeholder-v1",
    status: "requested",
    requestId: `delete_${run}`,
    uid: deletedUid,
    requestedAt: now,
    updatedAt: now,
  });
  await db.doc(`users/${deletedUid}/subscriptions/sub_financial`).set({
    provider: "stripe",
    status: "canceled",
    amountCents: 1990,
  });
}

let evidencePath = arg("evidence");
try {
  await wipeEmulatorProject(source);
  await wipeEmulatorProject(target);
  await seedFixtures(source);

  const sourceBefore = summarizeBackup(await backupFirestore(source));
  assert.equal(sourceBefore.deletionTombstones, 1);

  const backupStarted = Date.now();
  const backup = await backupFirestore(source);
  const backupMs = Date.now() - backupStarted;
  const sourceSummary = summarizeBackup(backup);
  assert.equal(sourceSummary.deletionTombstones, 1);
  assert.equal(backup.documentCount >= 18, true);

  // The JSON round-trip is what the backup file holds; it must contain no
  // secrets and be restorable without Admin snapshots.
  const serialized = JSON.stringify(backup);
  assert.equal(serialized.includes("eyJ"), false);

  const restoreStarted = Date.now();
  const restored = await restoreFirestore(target, JSON.parse(serialized));
  const restoreMs = Date.now() - restoreStarted;
  assert.equal(restored.restoredDocuments, backup.documentCount);

  const targetBeforeReapply = summarizeBackup(await backupFirestore(target));
  assert.equal(targetBeforeReapply.documentCount, backup.documentCount);

  const dryRun = await reapplyDeletions(target, { apply: false });
  assert.equal(dryRun.tombstones, 1);
  assert.equal(dryRun.targetedUserProfiles, 1);
  assert.equal(dryRun.targetedUserDocuments > 0, true);
  assert.equal(dryRun.preservedSubscriptions, 1);
  assert.equal(
    (await target.doc(`users/${deletedUid}/children/${deletedChild}`).get()).exists,
    true,
    "dry-run must not delete anything",
  );

  const reapplyStarted = Date.now();
  const applied = await reapplyDeletions(target, { apply: true });
  const reapplyMs = Date.now() - reapplyStarted;
  assert.equal(applied.tombstones, 1);
  assert.equal(applied.usersScrubbed, 1);
  assert.equal(applied.deletedDocuments > 0, true);
  assert.equal(applied.preservedSubscriptions, 1);
  assert.equal(applied.preservedTombstones, 1);
  assert.equal(applied.targetedQueueJobs, 1);
  assert.equal(applied.targetedNotificationTokens, 1);
  assert.equal(applied.targetedNotificationInstallations, 1);

  // Deleted family data, profile, queue and endpoints are gone; tombstone and
  // subscription placeholder survive.
  for (const path of [
    `users/${deletedUid}`,
    `users/${deletedUid}/children/${deletedChild}`,
    `users/${deletedUid}/children/${deletedChild}/learningProgress/${deletedChild}_lesson_001`,
    `users/${deletedUid}/children/${deletedChild}/dailyMissions/2026-12-18`,
    `users/${deletedUid}/devices/${deletedDevice}`,
    `users/${deletedUid}/billing/trial`,
    `users/${deletedUid}/consent/current`,
    `notificationTokens/hash_deleted_${run}`,
    `notificationInstallations/${deletedDevice}`,
    `scheduledNotifications/daily_reminder_${deletedUid}_2026-12-18`,
  ]) {
    assert.equal((await target.doc(path).get()).exists, false, `${path} must be removed`);
  }
  assert.equal((await target.doc(`users/${deletedUid}/deletion/current`).get()).exists, true);
  assert.equal((await target.doc(`users/${deletedUid}/subscriptions/sub_financial`).get()).exists, true);

  // Active family data survives intact.
  for (const path of [
    `users/${activeUid}`,
    `users/${activeUid}/children/${activeChild}`,
    `users/${activeUid}/children/${activeChild}/learningProgress/${activeChild}_lesson_001`,
    `users/${activeUid}/children/${activeChild}/dailySummaries/2026-12-18`,
    `users/${activeUid}/children/${activeChild}/dailyMissions/2026-12-18`,
    `users/${activeUid}/devices/${activeDevice}`,
    `users/${activeUid}/notificationPreferences/default`,
    `notificationTokens/hash_active_${run}`,
    `notificationInstallations/${activeDevice}`,
    `scheduledNotifications/daily_reminder_${activeUid}_2026-12-18`,
    `users/${activeUid}/subscriptions/sub_active`,
    "modules/module_001",
    "lessons/lesson_001",
  ]) {
    assert.equal((await target.doc(path).get()).exists, true, `${path} must be restored`);
  }
  assert.equal(
    (await target.doc(`users/${deletedUid}/deletion/current`).get()).get("status"),
    "requested",
  );

  // Reapplying is idempotent: no additional deleted documents.
  const secondApply = await reapplyDeletions(target, { apply: true });
  assert.equal(secondApply.deletedDocuments, 0);
  assert.equal(secondApply.tombstones, 1);
  assert.equal(secondApply.preservedSubscriptions, 1);

  const targetAfter = summarizeBackup(await backupFirestore(target));
  assert.equal(
    targetAfter.documentCount,
    targetBeforeReapply.documentCount - applied.deletedDocuments,
  );

  const evidence = {
    drill: "firestore-backup-restore-isolated",
    date: new Date().toISOString(),
    environment: "firestore-emulator",
    sourceProject,
    targetProject,
    sourceDocuments: sourceSummary.documentCount,
    restoredDocuments: restored.restoredDocuments,
    reapply: {
      tombstones: applied.tombstones,
      usersScrubbed: applied.usersScrubbed,
      deletedDocuments: applied.deletedDocuments,
      preservedTombstones: applied.preservedTombstones,
      preservedSubscriptions: applied.preservedSubscriptions,
      targetedQueueJobs: applied.targetedQueueJobs,
      targetedNotificationTokens: applied.targetedNotificationTokens,
      targetedNotificationInstallations: applied.targetedNotificationInstallations,
      secondApplyDeletedDocuments: secondApply.deletedDocuments,
    },
    counts: {
      beforeReapply: targetBeforeReapply.documentCount,
      afterReapply: targetAfter.documentCount,
      activeFamilyPreserved: true,
      deletedFamilyScrubbed: true,
    },
    timingsMs: { backup: backupMs, restore: restoreMs, reapplyDeletions: reapplyMs },
    proposedCloudTargets: {
      rpoHours: 24,
      rtoHours: 8,
      note: "Proposed MVP targets; not measured without cloud credentials and D07 retention decision.",
    },
    notes: [
      "No credentials, real project or real push/billing were used.",
      "Emulator drill runs no Functions/schedulers, so no notifications can be sent.",
      "Evidence contains no uids, names, tokens or other PII.",
    ],
  };
  if (evidencePath) writeFileSync(evidencePath, `${JSON.stringify(evidence, null, 2)}\n`);
  console.log(JSON.stringify(evidence, null, 2));
  console.log("backup/restore/reapply-deletions drill passed on isolated emulator namespaces.");
} finally {
  await wipeEmulatorProject(source).catch(() => {});
  await wipeEmulatorProject(target).catch(() => {});
  await sourceApp.delete().catch(() => {});
  await targetApp.delete().catch(() => {});
}
