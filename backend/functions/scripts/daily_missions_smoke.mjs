/**
 * Emulator-only regression for T18 daily missions and the indexed reminder
 * queue (ADR 0027). Real Auth/Firestore/Functions emulators; FCM transport is
 * simulated inside this process. Uses synthetic accounts only and removes
 * every fixture on exit.
 */
import assert from "node:assert/strict";
import { randomBytes } from "node:crypto";
import { createRequire } from "node:module";

import { initializeApp } from "firebase-admin/app";
import { getAuth } from "firebase-admin/auth";
import { getFirestore, Timestamp } from "firebase-admin/firestore";
import { getMessaging } from "firebase-admin/messaging";

for (const key of [
  "FIRESTORE_EMULATOR_HOST",
  "FIREBASE_AUTH_EMULATOR_HOST",
]) {
  assert.match(process.env[key] ?? "", /^(127\.0\.0\.1|localhost):\d+$/);
}
assert.equal(process.env.GCLOUD_PROJECT ?? "demo-letrando", "demo-letrando");

const app = initializeApp({ projectId: "demo-letrando" });
const db = getFirestore();
const auth = getAuth();
const messaging = getMessaging();
const originalSend = messaging.sendEachForMulticast;
const messages = [];
let mode = "ok";
messaging.sendEachForMulticast = async (message) => {
  messages.push(message);
  if (mode === "throw") throw new Error("Simulated FCM outage");
  const responses = message.tokens.map(() => ({ success: true }));
  return { responses, successCount: responses.length, failureCount: 0 };
};

const require = createRequire(import.meta.url);
const { runDailyReminderSweep } = require("../lib/notifications/send_daily_reminders.js");
const {
  completeDailyMissionIfExists,
  ensureDailyMissionForChild,
  rescheduleDailyReminderQueue,
} = require("../lib/notifications/daily_missions.js");
const { tokenHash } = require("../lib/notifications/device_registration.js");

const functionsHost = process.env.SMOKE_FUNCTIONS_HOST ?? "127.0.0.1:5001";
assert.match(functionsHost, /^(127\.0\.0\.1|localhost):\d+$/);
const run = randomBytes(8).toString("hex");
const NOW = new Date("2027-01-15T21:00:00Z"); // 18:00 in America/Sao_Paulo
const LOCAL_DATE = "2027-01-15";
const FREE_MODULE = "module_free_t18";
const PREMIUM_MODULE = "module_premium_t18";
const FREE_LESSON = "lesson_free_t18";
const PREMIUM_LESSON = "lesson_premium_t18";
const COURSE = "course_t18";

const users = [];
const tokens = new Set();
const deviceIds = new Set();
const queueIds = new Set();
let checks = 0;

async function check(name, fn) {
  await fn();
  checks += 1;
  console.log(`PASS ${name}`);
}

async function call(name, owner, data) {
  return fetch(
    `http://${functionsHost}/demo-letrando/southamerica-east1/${name}`,
    {
      method: "POST",
      headers: {
        "Content-Type": "application/json",
        ...(owner ? { Authorization: `Bearer ${owner.token}` } : {}),
      },
      body: JSON.stringify({ data }),
    },
  ).then((response) => response.json());
}

async function createParent(label) {
  const password = randomBytes(24).toString("base64url");
  const user = await auth.createUser({
    email: `t18-${label}-${randomBytes(6).toString("hex")}@example.test`,
    password,
    emailVerified: true,
  });
  users.push(user.uid);
  let bootstrapped = false;
  for (let attempt = 0; attempt < 100; attempt++) {
    if ((await db.doc(`users/${user.uid}`).get()).get("onboardingState")) {
      bootstrapped = true;
      break;
    }
    await new Promise((resolve) => setTimeout(resolve, 100));
  }
  assert.ok(bootstrapped, "Auth bootstrap not ready");
  const signIn = await fetch(
    `http://${process.env.FIREBASE_AUTH_EMULATOR_HOST}/identitytoolkit.googleapis.com/v1/accounts:signInWithPassword?key=demo-api-key`,
    {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ email: user.email, password, returnSecureToken: true }),
    },
  ).then((response) => response.json());
  assert.ok(signIn.idToken);
  return { uid: user.uid, token: signIn.idToken, email: user.email };
}

function currentConsent(uid, notifications = true, analytics = false) {
  return {
    schemaVersion: 1,
    textVersion: "d07-placeholder-v1",
    purposes: { notifications, marketing: false, analytics },
    origin: "parent_app",
    uid,
    acceptedAt: Timestamp.now(),
    updatedAt: Timestamp.now(),
  };
}

async function setPreferences(uid, {
  dailyReminder = true,
  preferredTime = "18:00",
  timezone = "America/Sao_Paulo",
} = {}) {
  await db.doc(`users/${uid}/notificationPreferences/default`).set({
    dailyReminder,
    achievement: true,
    weeklyReport: true,
    subscription: false,
    marketing: false,
    preferredTime,
    timezone,
    updatedAt: Timestamp.now(),
  });
}

async function addChild(uid, childId, lessonId = FREE_LESSON) {
  await db.doc(`users/${uid}/children/${childId}`).set({
    name: "Synthetic",
    age: 5,
    avatarId: "orange",
    learningLevel: "pre_reader",
    currentCourseId: COURSE,
    currentLessonId: lessonId,
    createdAt: Timestamp.now(),
    updatedAt: Timestamp.now(),
  });
}

async function addDevice(uid, label) {
  const deviceId = randomBytes(16).toString("hex");
  const fcmToken = `synthetic_t18_${run}_${label}`;
  deviceIds.add(deviceId);
  tokens.add(fcmToken);
  await db.doc(`users/${uid}/devices/${deviceId}`).set({
    platform: "android",
    fcmToken,
    tokenHash: tokenHash(fcmToken),
    permission: "authorized",
    notificationsEnabled: true,
    lastSeenAt: Timestamp.now(),
  });
  await db.doc(`notificationTokens/${tokenHash(fcmToken)}`).set({ uid, deviceId });
  return fcmToken;
}

function trackQueue(uid, localDate) {
  queueIds.add(`daily_reminder_${uid}_${localDate}`);
}

async function createWorkerParent(label, options = {}) {
  const parent = await createParent(label);
  await db.doc(`users/${parent.uid}`).set({ timezone: "America/Sao_Paulo" }, { merge: true });
  await setPreferences(parent.uid, options.preferences ?? {});
  await db.doc(`users/${parent.uid}/consent/current`).set(
    options.consent ?? currentConsent(parent.uid),
  );
  const childId = options.childId ?? `child_${label}`;
  await addChild(parent.uid, childId, options.lessonId ?? FREE_LESSON);
  if (options.withDevice !== false) {
    parent.fcmToken = await addDevice(parent.uid, label);
  }
  trackQueue(parent.uid, LOCAL_DATE);
  return { ...parent, childId };
}

async function createMission(parent, childId, now = NOW) {
  const mission = await ensureDailyMissionForChild(parent.uid, childId, now);
  trackQueue(parent.uid, now.toISOString().slice(0, 10));
  return mission;
}

async function queueStatus(uid, localDate = LOCAL_DATE) {
  return db.doc(`scheduledNotifications/daily_reminder_${uid}_${localDate}`).get();
}

try {
  // Synthetic curriculum: module 1 is free; module 2 requires entitlement.
  await db.doc(`modules/${FREE_MODULE}`).set({
    number: 1,
    published: true,
    firstLessonId: FREE_LESSON,
  });
  await db.doc(`modules/${PREMIUM_MODULE}`).set({
    number: 2,
    published: true,
    firstLessonId: PREMIUM_LESSON,
  });
  await db.doc(`lessons/${FREE_LESSON}`).set({
    courseId: COURSE,
    moduleId: FREE_MODULE,
    number: 1,
    order: 1,
    published: true,
  });
  await db.doc(`lessons/${PREMIUM_LESSON}`).set({
    courseId: COURSE,
    moduleId: PREMIUM_MODULE,
    number: 2,
    order: 2,
    published: true,
  });

  // ---------- callable contract: auth, consent, published + accessible only ----------
  const callableParent = await createParent("callable");
  await addChild(callableParent.uid, "child_callable", FREE_LESSON);
  await check("ensureDailyMission requires authentication", async () => {
    assert.equal((await call("ensureDailyMission", null, { childId: "child_callable" })).error?.status, "UNAUTHENTICATED");
  });
  await check("ensureDailyMission requires current parent consent", async () => {
    const response = await call("ensureDailyMission", callableParent, { childId: "child_callable" });
    assert.equal(response.error?.status, "FAILED_PRECONDITION");
    assert.equal(response.error?.details?.code, "consent_required");
  });
  await check("ensureDailyMission creates a pending mission for a free lesson", async () => {
    const consent = await call("recordParentConsent", callableParent, {
      textVersion: "d07-placeholder-v1",
      purposes: { notifications: true, marketing: false, analytics: false },
      origin: "parent_app",
    });
    assert.equal(consent.result?.ok, true);
    const response = await call("ensureDailyMission", callableParent, { childId: "child_callable" });
    const mission = response.result?.mission;
    assert.ok(mission, JSON.stringify(response));
    assert.equal(mission.lessonId, FREE_LESSON);
    assert.equal(mission.status, "pending");
    assert.equal(mission.timezone, "America/Sao_Paulo");
    assert.match(mission.localDate, /^\d{4}-\d{2}-\d{2}$/);
    const saved = await db.doc(`users/${callableParent.uid}/children/child_callable/dailyMissions/${mission.localDate}`).get();
    assert.equal(saved.exists, true);
    trackQueue(callableParent.uid, mission.localDate);
  });
  await check("blocked premium lesson creates no mission or reminder", async () => {
    const parent = await createParent("blocked");
    await db.doc(`users/${parent.uid}/consent/current`).set(currentConsent(parent.uid));
    await addChild(parent.uid, "child_premium", PREMIUM_LESSON);
    const response = await call("ensureDailyMission", parent, { childId: "child_premium" });
    assert.equal(response.result?.mission, null);
    trackQueue(parent.uid, LOCAL_DATE);
    const children = await db.doc(`users/${parent.uid}/children/child_premium`).get();
    assert.equal(children.exists, true);
    const missions = await db.collection(`users/${parent.uid}/children/child_premium/dailyMissions`).get();
    assert.equal(missions.size, 0);
    const queue = await db.collection("scheduledNotifications").where("uid", "==", parent.uid).get();
    assert.equal(queue.size, 0);
  });
  await check("active premium entitlement permits the premium lesson mission", async () => {
    const parent = await createParent("premium");
    await db.doc(`users/${parent.uid}/consent/current`).set(currentConsent(parent.uid));
    await db.doc(`users/${parent.uid}/entitlements/premium`).set({
      active: true,
      features: ["full_curriculum"],
      validFrom: Timestamp.fromDate(new Date("2026-01-01T00:00:00Z")),
      validUntil: Timestamp.fromDate(new Date("2028-01-01T00:00:00Z")),
    });
    await addChild(parent.uid, "child_premium_ok", PREMIUM_LESSON);
    const response = await call("ensureDailyMission", parent, { childId: "child_premium_ok" });
    assert.equal(response.result?.mission?.lessonId, PREMIUM_LESSON);
    trackQueue(parent.uid, response.result.mission.localDate);
  });

  // ---------- "no mission -> no reminder" ----------
  await check("no mission produces no reminder and no queue scan hit", async () => {
    messages.length = 0;
    const parent = await createWorkerParent("nomission");
    assert.ok(parent.fcmToken);
    const result = await runDailyReminderSweep(NOW);
    assert.equal(result.accepted, 0);
    assert.equal(messages.length, 0);
  });
  await check("queue job whose mission disappeared is suppressed", async () => {
    messages.length = 0;
    const parent = await createWorkerParent("missingmission");
    const queueId = `daily_reminder_${parent.uid}_${LOCAL_DATE}`;
    await db.doc(`scheduledNotifications/${queueId}`).set({
      schemaVersion: 1,
      type: "daily_reminder",
      uid: parent.uid,
      localDate: LOCAL_DATE,
      timezone: "America/Sao_Paulo",
      preferredTime: "18:00",
      status: "pending",
      attempts: 0,
      dueAt: Timestamp.fromDate(NOW),
      windowEndsAt: Timestamp.fromDate(new Date("2027-01-15T22:00:00Z")),
      expiresAt: Timestamp.fromDate(new Date("2027-01-15T22:00:00Z")),
      nextAttemptAt: Timestamp.fromDate(NOW),
    });
    const result = await runDailyReminderSweep(NOW);
    assert.equal(result.accepted, 0);
    assert.equal(messages.length, 0);
    const saved = await queueStatus(parent.uid);
    assert.equal(saved.get("status"), "suppressed");
    assert.equal(saved.get("reason"), "no_eligible_missions");
  });

  // ---------- "completed mission -> no reminder" ----------
  await check("completed mission is not reminded", async () => {
    messages.length = 0;
    const parent = await createWorkerParent("completedmission");
    const mission = await createMission(parent, parent.childId);
    assert.equal(mission.status, "pending");
    await completeDailyMissionIfExists(parent.uid, parent.childId, LOCAL_DATE);
    const queue = await queueStatus(parent.uid);
    assert.equal(queue.get("status"), "pending");
    const result = await runDailyReminderSweep(NOW);
    assert.equal(result.accepted, 0);
    assert.equal(messages.length, 0);
    const saved = await queueStatus(parent.uid);
    assert.equal(saved.get("status"), "suppressed");
    assert.equal(saved.get("reason"), "no_eligible_missions");
  });
  await check("a completed lesson summary today suppresses the reminder", async () => {
    messages.length = 0;
    const parent = await createWorkerParent("completedsummary");
    await createMission(parent, parent.childId);
    await db.doc(`users/${parent.uid}/children/${parent.childId}/dailySummaries/${LOCAL_DATE}`).set({
      schemaVersion: 1,
      localDate: LOCAL_DATE,
      lessonsCompleted: 1,
    });
    const result = await runDailyReminderSweep(NOW);
    assert.equal(result.accepted, 0);
    assert.equal(messages.length, 0);
    assert.equal((await queueStatus(parent.uid)).get("status"), "suppressed");
  });

  // ---------- pending eligible -> one consolidated reminder, deduped ----------
  await check("pending eligible missions send one generic parent reminder and dedupe", async () => {
    messages.length = 0;
    const parent = await createWorkerParent("eligible");
    await addChild(parent.uid, "child_eligible_2", FREE_LESSON);
    await createMission(parent, parent.childId);
    await createMission(parent, "child_eligible_2");
    const queue = await queueStatus(parent.uid);
    assert.equal(queue.exists, true);
    assert.equal(queue.get("status"), "pending");
    assert.equal(queue.get("dueAt").toDate().toISOString(), "2027-01-15T21:00:00.000Z");
    const result = await runDailyReminderSweep(NOW);
    assert.equal(result.accepted, 1);
    assert.equal(messages.length, 1);
    assert.deepEqual(messages[0].tokens, [parent.fcmToken]);
    assert.equal(messages[0].notification.title, "Letrando");
    assert.match(messages[0].notification.body, /aventura de hoje/);
    assert.equal(JSON.stringify(messages[0]).includes("child_"), false);
    assert.equal(JSON.stringify(messages[0]).includes("Synthetic"), false);
    const saved = await queueStatus(parent.uid);
    assert.equal(saved.get("status"), "accepted");
    assert.equal(saved.get("attempts"), 1);
    const notification = await db.doc(`users/${parent.uid}/notifications/daily_reminder_${LOCAL_DATE}`).get();
    assert.equal(notification.get("status"), "accepted");
    await runDailyReminderSweep(NOW);
    assert.equal(messages.length, 1, "second sweep must not resend");
  });
  await check("concurrent sweeps send only one reminder per parent/day", async () => {
    messages.length = 0;
    const parent = await createWorkerParent("concurrent");
    await createMission(parent, parent.childId);
    const results = await Promise.all([
      runDailyReminderSweep(NOW),
      runDailyReminderSweep(NOW),
    ]);
    assert.equal(results.reduce((sum, item) => sum + item.accepted, 0), 1);
    assert.equal(messages.length, 1);
    assert.equal((await queueStatus(parent.uid)).get("status"), "accepted");
  });

  // ---------- consent, preference, deletion and access revalidation ----------
  await check("disabled reminder preference suppresses send", async () => {
    messages.length = 0;
    const parent = await createWorkerParent("prefoff");
    await createMission(parent, parent.childId);
    await setPreferences(parent.uid, { dailyReminder: false });
    const result = await runDailyReminderSweep(NOW);
    assert.equal(result.accepted, 0);
    assert.equal(messages.length, 0);
    const saved = await queueStatus(parent.uid);
    assert.equal(saved.get("status"), "suppressed");
    assert.equal(saved.get("reason"), "preference_disabled");
  });
  await check("consent without notifications purpose suppresses send", async () => {
    messages.length = 0;
    const parent = await createWorkerParent("nopurpose", {
      consent: currentConsent("placeholder", false),
    });
    await db.doc(`users/${parent.uid}/consent/current`).set({
      ...currentConsent(parent.uid, false),
    });
    await createMission(parent, parent.childId);
    const result = await runDailyReminderSweep(NOW);
    assert.equal(result.accepted, 0);
    assert.equal(messages.length, 0);
    assert.equal((await queueStatus(parent.uid)).get("reason"), "notifications_purpose_disabled");
  });
  await check("pending account deletion suppresses send", async () => {
    messages.length = 0;
    const parent = await createWorkerParent("deletion");
    await createMission(parent, parent.childId);
    await db.doc(`users/${parent.uid}/deletion/current`).set({
      schemaVersion: 1,
      status: "requested",
      uid: parent.uid,
      requestedAt: Timestamp.now(),
    });
    const result = await runDailyReminderSweep(NOW);
    assert.equal(result.accepted, 0);
    assert.equal(messages.length, 0);
    assert.equal((await queueStatus(parent.uid)).get("reason"), "account_deletion");
  });
  await check("outdated consent suppresses send", async () => {
    messages.length = 0;
    const parent = await createWorkerParent("outdated");
    await createMission(parent, parent.childId);
    await db.doc(`users/${parent.uid}/consent/current`).update({ textVersion: "old-version" });
    const result = await runDailyReminderSweep(NOW);
    assert.equal(result.accepted, 0);
    assert.equal(messages.length, 0);
    assert.equal((await queueStatus(parent.uid)).get("reason"), "consent_required");
  });
  await check("revoked lesson access suppresses the reminder", async () => {
    messages.length = 0;
    const parent = await createWorkerParent("access", {
      lessonId: PREMIUM_LESSON,
    });
    await db.doc(`users/${parent.uid}/entitlements/premium`).set({
      active: true,
      features: ["full_curriculum"],
      validFrom: Timestamp.fromDate(new Date("2026-01-01T00:00:00Z")),
      validUntil: Timestamp.fromDate(new Date("2028-01-01T00:00:00Z")),
    });
    await createMission(parent, parent.childId);
    await db.doc(`users/${parent.uid}/entitlements/premium`).update({ active: false });
    const result = await runDailyReminderSweep(NOW);
    assert.equal(result.accepted, 0);
    assert.equal(messages.length, 0);
    assert.equal((await queueStatus(parent.uid)).get("reason"), "no_eligible_missions");
  });

  // ---------- quiet hours, rescheduling and retry/backoff ----------
  await check("quiet hours suppress a queued job without sending", async () => {
    messages.length = 0;
    const parent = await createWorkerParent("quiet", {
      preferences: { preferredTime: "22:00" },
    });
    await createMission(parent, parent.childId);
    const queueId = `daily_reminder_${parent.uid}_${LOCAL_DATE}`;
    await db.doc(`scheduledNotifications/${queueId}`).set({
      schemaVersion: 1,
      type: "daily_reminder",
      uid: parent.uid,
      localDate: LOCAL_DATE,
      timezone: "America/Sao_Paulo",
      preferredTime: "22:00",
      status: "pending",
      attempts: 0,
      dueAt: Timestamp.fromDate(new Date("2027-01-16T01:00:00Z")),
      windowEndsAt: Timestamp.fromDate(new Date("2027-01-16T02:00:00Z")),
      expiresAt: Timestamp.fromDate(new Date("2027-01-16T02:00:00Z")),
      nextAttemptAt: Timestamp.fromDate(new Date("2027-01-16T01:00:00Z")),
    });
    const quietNow = new Date("2027-01-16T01:30:00Z"); // 22:30 local
    const result = await runDailyReminderSweep(quietNow);
    assert.equal(result.accepted, 0);
    assert.equal(messages.length, 0);
    const saved = await queueStatus(parent.uid);
    assert.equal(saved.get("status"), "suppressed");
    assert.equal(saved.get("reason"), "quiet_window");
  });
  await check("preference change reschedules the queue before it sends early", async () => {
    messages.length = 0;
    const parent = await createWorkerParent("reschedule");
    await createMission(parent, parent.childId);
    const before = await queueStatus(parent.uid);
    assert.equal(before.get("dueAt").toDate().toISOString(), "2027-01-15T21:00:00.000Z");
    await setPreferences(parent.uid, { preferredTime: "19:00" });
    await rescheduleDailyReminderQueue(parent.uid, NOW);
    const after = await queueStatus(parent.uid);
    assert.equal(after.get("dueAt").toDate().toISOString(), "2027-01-15T22:00:00.000Z");
    assert.equal(after.get("nextAttemptAt").toDate().toISOString(), "2027-01-15T22:00:00.000Z");
    assert.equal(after.get("status"), "pending");
    const early = await runDailyReminderSweep(NOW);
    assert.equal(early.accepted, 0);
    assert.equal(messages.length, 0);
    const later = await runDailyReminderSweep(new Date("2027-01-15T22:00:00Z"));
    assert.equal(later.accepted, 1);
    assert.equal(messages.length, 1);
  });
  await check("transient FCM failure backs off and then succeeds within the window", async () => {
    messages.length = 0;
    const parent = await createWorkerParent("retry");
    await createMission(parent, parent.childId);
    mode = "throw";
    const first = await runDailyReminderSweep(NOW);
    assert.equal(first.retried, 1);
    const retry = await queueStatus(parent.uid);
    assert.equal(retry.get("status"), "retry");
    assert.equal(retry.get("attempts"), 1);
    assert.equal(retry.get("nextAttemptAt").toDate().toISOString(), "2027-01-15T21:05:00.000Z");
    mode = "ok";
    const tooEarly = await runDailyReminderSweep(new Date("2027-01-15T21:04:00Z"));
    assert.equal(tooEarly.accepted, 0);
    assert.equal(messages.length, 1);
    const second = await runDailyReminderSweep(new Date("2027-01-15T21:05:00Z"));
    assert.equal(second.accepted, 1);
    const accepted = await queueStatus(parent.uid);
    assert.equal(accepted.get("status"), "accepted");
    assert.equal(accepted.get("attempts"), 2);
    assert.equal(messages.length, 2);
  });
  await check("bounded retries expire after three failed attempts", async () => {
    messages.length = 0;
    const parent = await createWorkerParent("exhausted");
    await createMission(parent, parent.childId);
    mode = "throw";
    await runDailyReminderSweep(NOW); // attempt 1 -> retry at 18:05
    await runDailyReminderSweep(new Date("2027-01-15T21:05:00Z")); // attempt 2 -> retry at 18:15
    await runDailyReminderSweep(new Date("2027-01-15T21:15:00Z")); // attempt 3 -> expired
    const expired = await queueStatus(parent.uid);
    assert.equal(expired.get("status"), "expired");
    assert.equal(expired.get("reason"), "retry_exhausted");
    assert.equal(expired.get("attempts"), 3);
    const count = messages.length;
    await runDailyReminderSweep(new Date("2027-01-15T21:16:00Z"));
    assert.equal(messages.length, count, "expired job must not send again");
    mode = "ok";
  });

  console.log(
    `${checks} daily mission/reminder regressions passed. FCM was simulated; no real remote push sent.`,
  );
} finally {
  messaging.sendEachForMulticast = originalSend;
  for (const uid of users) {
    await db.recursiveDelete(db.doc(`users/${uid}`));
    try {
      await auth.deleteUser(uid);
    } catch (error) {
      if (error.code !== "auth/user-not-found") throw error;
    }
  }
  for (const queueId of queueIds) {
    await db.doc(`scheduledNotifications/${queueId}`).delete().catch(() => {});
  }
  for (const deviceId of deviceIds) {
    await db.doc(`notificationInstallations/${deviceId}`).delete().catch(() => {});
  }
  for (const token of tokens) {
    await db.doc(`notificationTokens/${tokenHash(token)}`).delete().catch(() => {});
  }
  for (const path of [
    `modules/${FREE_MODULE}`,
    `modules/${PREMIUM_MODULE}`,
    `lessons/${FREE_LESSON}`,
    `lessons/${PREMIUM_LESSON}`,
  ]) {
    await db.doc(path).delete().catch(() => {});
  }
  await app.delete();
}
