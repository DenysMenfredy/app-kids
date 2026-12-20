/**
 * Local logical Firestore backup/restore + deletion-reapplication drill tool.
 *
 * Emulator-only by design: refuses any non-loopback FIRESTORE_EMULATOR_HOST,
 * any project not named `demo-*`, and any restore target that is not empty.
 * Cloud backup/restore uses managed Firebase/GCP tooling documented in
 * backend/docs/backup-restore-alerts-runbook.md; this script mirrors the
 * logical drill locally and never holds credentials.
 *
 * CLI:
 *   node scripts/firestore_backup_restore.mjs backup \
 *     --project demo-letrando --out /tmp/opencode/backup.json
 *   node scripts/firestore_backup_restore.mjs restore \
 *     --project demo-letrando-restore --in /tmp/opencode/backup.json
 *   node scripts/firestore_backup_restore.mjs reapply-deletions \
 *     --project demo-letrando-restore [--apply]
 *
 * Build first (`npm run build`) because the deletion collection list comes
 * from the compiled domain policy.
 */
import { readFileSync, writeFileSync } from "node:fs";
import { resolve } from "node:path";
import { pathToFileURL } from "node:url";

import { initializeApp } from "firebase-admin/app";
import {
  GeoPoint,
  Timestamp,
  getFirestore,
} from "firebase-admin/firestore";

import { DELETION_USER_COLLECTIONS } from "../lib/domain/deletion_worker.js";

export const BACKUP_SCHEMA_VERSION = 1;

export function assertEmulatorProject(project) {
  if (!/^(localhost|127\.0\.0\.1):\d+$/.test(process.env.FIRESTORE_EMULATOR_HOST ?? "")) {
    throw new Error("Refusing non-emulator run: FIRESTORE_EMULATOR_HOST must be loopback.");
  }
  if (typeof project !== "string" || !/^demo-[a-z0-9-]+$/i.test(project)) {
    throw new Error("Refusing project outside demo-* namespace; this drill is emulator-only.");
  }
  if (/production/i.test(project)) {
    throw new Error("Refusing production-named project in local restore drill.");
  }
}

export function encodeBackupValue(value) {
  if (value instanceof Timestamp) {
    return {
      __letrandoType: "timestamp",
      seconds: value.seconds,
      nanoseconds: value.nanoseconds,
    };
  }
  if (value instanceof GeoPoint) {
    return {
      __letrandoType: "geopoint",
      latitude: value.latitude,
      longitude: value.longitude,
    };
  }
  if (value instanceof Date) {
    return { __letrandoType: "date", iso: value.toISOString() };
  }
  if (Buffer.isBuffer(value)) {
    return { __letrandoType: "bytes", base64: value.toString("base64") };
  }
  if (Array.isArray(value)) return value.map(encodeBackupValue);
  if (value && typeof value === "object") {
    return Object.fromEntries(
      Object.entries(value).map(([key, nested]) => [key, encodeBackupValue(nested)]),
    );
  }
  return value;
}

export function decodeBackupValue(value) {
  if (Array.isArray(value)) return value.map(decodeBackupValue);
  if (value && typeof value === "object") {
    if (value.__letrandoType === "timestamp") {
      return new Timestamp(value.seconds, value.nanoseconds);
    }
    if (value.__letrandoType === "geopoint") {
      return new GeoPoint(value.latitude, value.longitude);
    }
    if (value.__letrandoType === "date") return new Date(value.iso);
    if (value.__letrandoType === "bytes") return Buffer.from(value.base64, "base64");
    return Object.fromEntries(
      Object.entries(value).map(([key, nested]) => [key, decodeBackupValue(nested)]),
    );
  }
  return value;
}

function sortedCollections(collections) {
  return [...collections].sort((left, right) => left.id.localeCompare(right.id));
}

async function exportCollection(collectionRef, documents, path) {
  const snapshot = await collectionRef.get();
  for (const document of snapshot.docs) {
    const documentPath = `${path}/${document.id}`;
    documents[documentPath] = encodeBackupValue(document.data() ?? {});
    const subcollections = sortedCollections(await document.ref.listCollections());
    for (const subcollection of subcollections) {
      await exportCollection(
        subcollection,
        documents,
        `${documentPath}/${subcollection.id}`,
      );
    }
  }
}

/**
 * Preserved subcollections can survive after the parent user document is
 * deleted (real deletion worker deletes `users/{uid}` but keeps the tombstone
 * and financial placeholder). Walk those collection groups explicitly so a
 * logical backup does not miss orphaned subcollection documents.
 */
async function mergePreservedCollectionGroups(db, documents) {
  for (const groupId of ["deletion", "subscriptions"]) {
    const snapshot = await db.collectionGroup(groupId).get();
    for (const document of snapshot.docs) {
      if (documents[document.ref.path] !== undefined) continue;
      documents[document.ref.path] = encodeBackupValue(document.data() ?? {});
      const subcollections = sortedCollections(await document.ref.listCollections());
      for (const subcollection of subcollections) {
        await exportCollection(
          subcollection,
          documents,
          `${document.ref.path}/${subcollection.id}`,
        );
      }
    }
  }
}

/** Logical JSON export of every reachable Firestore document in this db. */
export async function backupFirestore(db) {
  const topLevel = sortedCollections(await db.listCollections());
  const documents = {};
  for (const collection of topLevel) {
    await exportCollection(collection, documents, collection.id);
  }
  await mergePreservedCollectionGroups(db, documents);
  const paths = Object.keys(documents).sort();
  return {
    schemaVersion: BACKUP_SCHEMA_VERSION,
    exportedAt: new Date().toISOString(),
    topLevelCollections: topLevel.map((collection) => collection.id),
    documentCount: paths.length,
    documents,
  };
}

export function summarizeBackup(backup) {
  const documents = backup?.documents ?? {};
  const countsByTopLevel = {};
  let userDocuments = 0;
  let deletionTombstones = 0;
  for (const path of Object.keys(documents)) {
    const segments = path.split("/");
    if (segments.length < 2 || segments.some((part) => !part || part === "." || part === "..")) {
      throw new Error("Backup contains an invalid document path.");
    }
    const top = segments[0];
    countsByTopLevel[top] = (countsByTopLevel[top] ?? 0) + 1;
    if (top === "users") userDocuments += 1;
    if (/^users\/[^/]+\/deletion\/[^/]+$/.test(path)) deletionTombstones += 1;
  }
  return {
    documentCount: Object.keys(documents).length,
    topLevelCollections: backup?.topLevelCollections ?? [],
    countsByTopLevel,
    userDocuments,
    deletionTombstones,
  };
}

/** Restores a logical backup into an empty emulator project namespace. */
export async function restoreFirestore(db, backup, { batchSize = 400 } = {}) {
  if (!backup || backup.schemaVersion !== BACKUP_SCHEMA_VERSION ||
      typeof backup.documents !== "object" || backup.documents === null ||
      Array.isArray(backup.documents)) {
    throw new Error("Unsupported or malformed backup file.");
  }
  const existing = await db.listCollections();
  if (existing.length > 0) {
    throw new Error("Restore target is not empty; use a fresh isolated demo project/namespace.");
  }
  const entries = Object.entries(backup.documents);
  let batches = 0;
  for (let offset = 0; offset < entries.length; offset += batchSize) {
    const batch = db.batch();
    for (const [path, raw] of entries.slice(offset, offset + batchSize)) {
      if (!path || path.startsWith("/") || path.split("/").some((part) => !part || part === "." || part === "..")) {
        throw new Error("Backup contains an invalid document path.");
      }
      batch.set(db.doc(path), decodeBackupValue(raw));
    }
    await batch.commit();
    batches += 1;
  }
  return { restoredDocuments: entries.length, batches };
}

async function countCollectionTree(collectionRef) {
  const snapshot = await collectionRef.get();
  let count = snapshot.size;
  for (const document of snapshot.docs) {
    for (const subcollection of await document.ref.listCollections()) {
      count += await countCollectionTree(subcollection);
    }
  }
  return count;
}

function tombstonesFromSnapshot(snapshot) {
  return snapshot.docs
    .filter((doc) => /^users\/[^/]+\/deletion\/[^/]+$/.test(doc.ref.path))
    .map((doc) => ({
      path: doc.ref.path,
      uid: doc.ref.parent.parent?.id,
    }))
    .filter((entry) => typeof entry.uid === "string" && entry.uid.length > 0);
}

/**
 * Reapplies the account-deletion fence to a restored project. For every
 * tombstone still present, removes the explicit user data collections, the
 * user document, billing trial marker, notification queues/tokens/installations
 * and the Firestore user profile, while preserving `deletion` and
 * `subscriptions` (minimal financial placeholder pending D07). Idempotent.
 */
export async function reapplyDeletions(db, { apply = false } = {}) {
  const tombstones = tombstonesFromSnapshot(
    await db.collectionGroup("deletion").get(),
  );
  const topLevelCollections = await db.listCollections();
  const topLevelNames = new Set(topLevelCollections.map((collection) => collection.id));
  const topLevelDocs = {
    scheduledNotifications: [],
    notificationTokens: [],
    notificationInstallations: [],
  };
  if (topLevelNames.has("scheduledNotifications")) {
    topLevelDocs.scheduledNotifications = (await db.collection("scheduledNotifications").get()).docs;
  }
  if (topLevelNames.has("notificationTokens")) {
    topLevelDocs.notificationTokens = (await db.collection("notificationTokens").get()).docs;
  }
  if (topLevelNames.has("notificationInstallations")) {
    topLevelDocs.notificationInstallations = (await db.collection("notificationInstallations").get()).docs;
  }

  const summary = {
    mode: apply ? "apply" : "dry-run",
    tombstones: tombstones.length,
    userScopedCollections: [...DELETION_USER_COLLECTIONS],
    targetedUserDocuments: 0,
    targetedUserDocumentsByCollection: {},
    targetedBillingTrials: 0,
    targetedUserProfiles: 0,
    targetedQueueJobs: 0,
    targetedNotificationTokens: 0,
    targetedNotificationInstallations: 0,
    deletedDocuments: 0,
    preservedTombstones: tombstones.length,
    preservedSubscriptions: 0,
    usersScrubbed: 0,
  };

  for (const { uid, path: tombstonePath } of tombstones) {
    let userTargeted = 0;
    for (const collectionName of DELETION_USER_COLLECTIONS) {
      const collectionRef = db.collection(`users/${uid}/${collectionName}`);
      const count = await countCollectionTree(collectionRef);
      summary.targetedUserDocumentsByCollection[collectionName] =
        (summary.targetedUserDocumentsByCollection[collectionName] ?? 0) + count;
      summary.targetedUserDocuments += count;
      userTargeted += count;
      if (apply && count > 0) {
        await db.recursiveDelete(collectionRef);
        summary.deletedDocuments += count;
      }
    }
    const trialRef = db.doc(`users/${uid}/billing/trial`);
    const trialExists = (await trialRef.get()).exists;
    if (trialExists) {
      summary.targetedBillingTrials += 1;
      userTargeted += 1;
      if (apply) {
        await trialRef.delete();
        summary.deletedDocuments += 1;
      }
    }
    const userRef = db.doc(`users/${uid}`);
    const userExists = (await userRef.get()).exists;
    if (userExists) {
      summary.targetedUserProfiles += 1;
      userTargeted += 1;
      if (apply) {
        // Delete the profile document only; tombstone and subscriptions
        // subcollections are preserved intentionally.
        await userRef.delete();
        summary.deletedDocuments += 1;
      }
    }

    const subscriptions = await countCollectionTree(
      db.collection(`users/${uid}/subscriptions`),
    );
    summary.preservedSubscriptions += subscriptions;

    // A restored tombstone must remain the last fence even in a dry-run.
    if (apply) {
      const tombstone = await db.doc(tombstonePath).get();
      if (!tombstone.exists) {
        throw new Error("Deletion tombstone disappeared during reapplication.");
      }
    }
    if (userTargeted > 0) summary.usersScrubbed += 1;
  }

  for (const [collectionName, documents] of Object.entries(topLevelDocs)) {
    for (const document of documents) {
      const uid = document.get("uid");
      if (!tombstones.some((tombstone) => tombstone.uid === uid)) continue;
      if (collectionName === "scheduledNotifications") summary.targetedQueueJobs += 1;
      else if (collectionName === "notificationTokens") summary.targetedNotificationTokens += 1;
      else summary.targetedNotificationInstallations += 1;
      if (apply) {
        await db.recursiveDelete(document.ref);
        summary.deletedDocuments += 1;
      }
    }
  }

  return summary;
}

/** Deletes every document and subcollection in an emulator project namespace. */
export async function wipeEmulatorProject(db) {
  for (let pass = 0; pass < 5; pass++) {
    const collections = await db.listCollections();
    if (collections.length === 0) return;
    for (const collection of collections) {
      await db.recursiveDelete(collection);
    }
  }
}

function arg(name) {
  const index = process.argv.indexOf(`--${name}`);
  return index === -1 ? undefined : process.argv[index + 1];
}

async function runCli() {
  const command = process.argv[2];
  const project = arg("project");
  if (!["backup", "restore", "reapply-deletions"].includes(command ?? "")) {
    console.error("Usage: firestore_backup_restore.mjs <backup|restore|reapply-deletions> --project demo-... [--out file|--in file] [--apply]");
    process.exit(2);
  }
  try {
    assertEmulatorProject(project);
  } catch (error) {
    console.error(error.message);
    process.exit(2);
  }
  const app = initializeApp({ projectId: project }, `backup-cli-${process.pid}`);
  const db = getFirestore(app);
  try {
    if (command === "backup") {
      const out = arg("out");
      if (!out) {
        console.error("Missing --out <backup.json>");
        process.exit(2);
      }
      const backup = await backupFirestore(db);
      writeFileSync(out, JSON.stringify(backup));
      console.log(JSON.stringify({
        command,
        project,
        exportedAt: backup.exportedAt,
        ...summarizeBackup(backup),
      }, null, 2));
    } else if (command === "restore") {
      const input = arg("in");
      if (!input) {
        console.error("Missing --in <backup.json>");
        process.exit(2);
      }
      const backup = JSON.parse(readFileSync(input, "utf8"));
      const restored = await restoreFirestore(db, backup);
      console.log(JSON.stringify({ command, project, ...restored }, null, 2));
    } else {
      const result = await reapplyDeletions(db, { apply: process.argv.includes("--apply") });
      console.log(JSON.stringify({ command, project, ...result }, null, 2));
    }
  } finally {
    await app.delete();
  }
}

if (process.argv[1] && import.meta.url === pathToFileURL(resolve(process.argv[1])).href) {
  await runCli();
}
