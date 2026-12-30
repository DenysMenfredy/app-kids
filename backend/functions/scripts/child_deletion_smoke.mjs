/**
 * Emulator-only check for deleting one child (ADR 0031): the real callable
 * removes everything about that child and nothing about a sibling, another
 * family or the account; the sweep finishes an interrupted job.
 */
import assert from "node:assert/strict";
import { randomBytes } from "node:crypto";

import { initializeApp } from "firebase-admin/app";
import { getAuth } from "firebase-admin/auth";
import { getFirestore, Timestamp } from "firebase-admin/firestore";

import { runChildDeletionSweep } from "../lib/account/delete_child_profile.js";

for (const key of ["FIRESTORE_EMULATOR_HOST", "FIREBASE_AUTH_EMULATOR_HOST"]) {
  assert.match(process.env[key] ?? "", /^(localhost|127\.0\.0\.1):\d+$/, `${key} must be local`);
}
const project = "demo-letrando";
const functionRoot =
  `http://${process.env.SMOKE_FUNCTIONS_HOST ?? "localhost:5001"}/${project}/southamerica-east1`;
initializeApp({ projectId: project });
const auth = getAuth();
const db = getFirestore();
const users = [];
// More than one delete page.
const ATTEMPTS = 205;

async function signIn(email, password) {
  const response = await fetch(
    `http://${process.env.FIREBASE_AUTH_EMULATOR_HOST}/identitytoolkit.googleapis.com/v1/accounts:signInWithPassword?key=demo-api-key`,
    {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ email, password, returnSecureToken: true }),
    },
  );
  return (await response.json()).idToken;
}

async function call(token, data) {
  const response = await fetch(`${functionRoot}/deleteChildProfile`, {
    method: "POST",
    headers: {
      "Content-Type": "application/json",
      ...(token ? { Authorization: `Bearer ${token}` } : {}),
    },
    body: JSON.stringify({ data }),
  });
  return response.json();
}

async function createParent(label) {
  const password = randomBytes(24).toString("base64url");
  const user = await auth.createUser({
    email: `${label}-${randomBytes(6).toString("hex")}@example.test`,
    password,
    emailVerified: true,
  });
  users.push(user.uid);
  return { uid: user.uid, token: await signIn(user.email, password) };
}

const childDocs = (uid, id) => [
  `users/${uid}/children/${id}`,
  `users/${uid}/children/${id}/bookmarks/book1`,
  `users/${uid}/children/${id}/dailySummaries/2026-12-29`,
  `users/${uid}/children/${id}/dailyMissions/2026-12-29`,
  `users/${uid}/gamification/${id}`,
  `users/${uid}/assessmentResults/${id}`,
  `users/${uid}/sessions/session_${id}`,
  `users/${uid}/learningProgress/${id}_lesson1`,
  `users/${uid}/childCreationRequests/request_${id}`,
];

async function seedChild(uid, id, attempts = 1) {
  const batch = db.batch();
  for (const path of childDocs(uid, id)) batch.set(db.doc(path), { childId: id, name: "Teste" });
  for (let index = 0; index < attempts; index++) {
    batch.set(db.doc(`users/${uid}/activityAttempts/${id}_${index}`), { childId: id });
  }
  await batch.commit();
}

async function remaining(uid, id) {
  const docs = await db.getAll(...childDocs(uid, id).map((path) => db.doc(path)));
  const attempts = await db.collection(`users/${uid}/activityAttempts`)
    .where("childId", "==", id).get();
  return docs.filter((doc) => doc.exists).length + attempts.size;
}

const FULL = childDocs("u", "c").length + 1;

try {
  const parent = await createParent("child-deletion");
  const other = await createParent("child-deletion-other");
  await seedChild(parent.uid, "gone", ATTEMPTS);
  await seedChild(parent.uid, "sibling");
  await seedChild(other.uid, "gone");

  assert.equal((await call(null, { childId: "gone" })).error?.status, "UNAUTHENTICATED");
  assert.equal(
    (await call(parent.token, { childId: "gone", uid: other.uid })).error?.status,
    "INVALID_ARGUMENT",
  );

  const result = await call(parent.token, { childId: "gone" });
  assert.deepEqual(result.result, { ok: true, status: "completed" }, JSON.stringify(result));
  assert.equal(await remaining(parent.uid, "gone"), 0);
  assert.equal(await remaining(parent.uid, "sibling"), FULL, "a sibling must survive");
  assert.equal(await remaining(other.uid, "gone"), FULL, "another family must survive");
  assert.ok(await auth.getUser(parent.uid));
  assert.equal((await db.collection("childDeletionJobs").where("uid", "==", parent.uid).get()).size, 0);
  // A repeated call after a lost response succeeds without touching anything.
  assert.equal((await call(parent.token, { childId: "gone" })).result?.status, "completed");

  // A migrated child does not come back as its hidden legacy copy.
  await seedChild(parent.uid, "primary");
  await seedChild(parent.uid, "migrated");
  await db.doc(`users/${parent.uid}/migrations/primaryChild`).set({
    legacyId: "primary", newChildId: "migrated", status: "migrated",
  });
  await call(parent.token, { childId: "migrated" });
  assert.equal(await remaining(parent.uid, "primary"), 0);
  assert.equal(await remaining(parent.uid, "migrated"), 0);
  assert.equal((await db.doc(`users/${parent.uid}/migrations/primaryChild`).get()).exists, false);

  // An interrupted job is finished by the sweep once due, and not before.
  await seedChild(parent.uid, "stuck");
  await db.doc(`users/${parent.uid}/children/stuck`).delete();
  const job = db.doc(`childDeletionJobs/${parent.uid}_stuck`);
  await job.set({
    uid: parent.uid, childIds: ["stuck"], attempts: 1,
    nextAttemptAt: Timestamp.fromMillis(Date.now() + 60_000),
  });
  await runChildDeletionSweep();
  assert.ok(await remaining(parent.uid, "stuck") > 0);
  await runChildDeletionSweep(Date.now() + 120_000);
  assert.equal(await remaining(parent.uid, "stuck"), 0);
  assert.equal((await job.get()).exists, false);
  assert.equal(await remaining(parent.uid, "sibling"), FULL);

  // An account being deleted is closed to this operation too.
  await db.doc(`users/${parent.uid}/deletion/current`).set({ status: "requested" });
  assert.equal(
    (await call(parent.token, { childId: "sibling" })).error?.details?.code,
    "account_deletion_pending",
  );
  console.log("child deletion: scope, siblings, other families, retries, legacy copy and sweep passed");
} finally {
  for (const uid of users) {
    await auth.deleteUser(uid).catch(() => undefined);
    await db.recursiveDelete(db.doc(`users/${uid}`));
    const jobs = await db.collection("childDeletionJobs").where("uid", "==", uid).get();
    for (const job of jobs.docs) await job.ref.delete();
  }
}
