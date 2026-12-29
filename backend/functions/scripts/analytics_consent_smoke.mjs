/**
 * Emulator-only regression for T19 server analytics consent (ADR 0028).
 * Uses Firestore emulator + synthetic parent records only; captures the
 * structured logger in-process so no real event is emitted.
 */
import assert from "node:assert/strict";
import { createRequire } from "node:module";

import { initializeApp } from "firebase-admin/app";
import { getFirestore, Timestamp } from "firebase-admin/firestore";

assert.match(
  process.env.FIRESTORE_EMULATOR_HOST ?? "",
  /^(127\.0\.0\.1|localhost):\d+$/,
);
assert.equal(process.env.GCLOUD_PROJECT ?? "demo-letrando", "demo-letrando");

const app = initializeApp({ projectId: "demo-letrando" });
const db = getFirestore();
const require = createRequire(import.meta.url);
const functions = require("firebase-functions/v2");
const captured = [];
const originalInfo = functions.logger.info;
functions.logger.info = (...args) => {
  captured.push(args);
};

const { trackServerEvent } = require("../lib/analytics/track_server_event.js");

const run = Math.random().toString(16).slice(2, 10);
const uid = `synthetic_t19_${run}`;
const CHILD_SECRET = "child-secret-t19";
const CHILD_SECRET_2 = "child-secret-profile-t19";
const CHILD_SECRET_3 = "child-secret-uid-t19";
let checks = 0;

async function check(name, fn) {
  await fn();
  checks += 1;
  console.log(`PASS ${name}`);
}

function consent(usageData, overrides = {}) {
  return {
    schemaVersion: 1,
    textVersion: "d07-placeholder-v1",
    purposes: { notifications: true, marketing: false, analytics: false, usageData },
    origin: "parent_app",
    uid,
    acceptedAt: Timestamp.now(),
    updatedAt: Timestamp.now(),
    ...overrides,
  };
}

try {
  await db.doc(`users/${uid}/consent/current`).delete().catch(() => {});
  await db.doc(`users/${uid}/deletion/current`).delete().catch(() => {});

  await check("missing consent is a no-op with no event log", async () => {
    captured.length = 0;
    assert.equal(await trackServerEvent("lesson_completed", uid, { lessonId: "lesson_001" }), false);
    assert.equal(captured.length, 0);
  });

  await check("consent with usageData false is a no-op", async () => {
    await db.doc(`users/${uid}/consent/current`).set(consent(false));
    captured.length = 0;
    assert.equal(await trackServerEvent("lesson_completed", uid, { lessonId: "lesson_001" }), false);
    assert.equal(captured.length, 0);
  });

  await check("outdated consent version is a no-op even with usageData true", async () => {
    await db.doc(`users/${uid}/consent/current`).set(
      consent(true, { textVersion: "d07-placeholder-0" }),
    );
    captured.length = 0;
    assert.equal(await trackServerEvent("lesson_completed", uid, { lessonId: "lesson_001" }), false);
    assert.equal(captured.length, 0);
  });

  await check("current consent with usageData true emits redacted structured event", async () => {
    await db.doc(`users/${uid}/consent/current`).set(consent(true));
    captured.length = 0;
    const logged = await trackServerEvent("lesson_completed", uid, {
      lessonId: "lesson_001",
      score: 90,
      childId: CHILD_SECRET,
      nested: {
        childProfileId: CHILD_SECRET_2,
        child_uid: CHILD_SECRET_3,
        count: 2,
      },
    });
    assert.equal(logged, true);
    assert.equal(captured.length, 1);
    assert.equal(captured[0][0], "letrando_event");
    const payload = captured[0][1];
    assert.equal(payload.event, "lesson_completed");
    assert.equal(payload.uid, uid);
    assert.equal(payload.params.lessonId, "lesson_001");
    assert.equal(payload.params.score, 90);
    assert.deepEqual(payload.params.nested, { count: 2 });
    assert.ok(!Number.isNaN(Date.parse(payload.at)));
    const serialized = JSON.stringify(payload);
    for (const secret of [CHILD_SECRET, CHILD_SECRET_2, CHILD_SECRET_3]) {
      assert.equal(serialized.includes(secret), false);
    }
  });

  await check("turning usageData off stops subsequent events without touching accepted ones", async () => {
    await db.doc(`users/${uid}/consent/current`).update({
      "purposes.usageData": false,
    });
    captured.length = 0;
    assert.equal(await trackServerEvent("assessment_completed", uid, { score: 1 }), false);
    assert.equal(captured.length, 0);
  });

  await check("any deletion tombstone blocks analytics even with usageData true", async () => {
    await db.doc(`users/${uid}/consent/current`).set(consent(true));
    await db.doc(`users/${uid}/deletion/current`).set({
      schemaVersion: 1,
      flowVersion: "t08b-placeholder-v1",
      status: "requested",
      uid,
      requestedAt: Timestamp.now(),
      updatedAt: Timestamp.now(),
    });
    captured.length = 0;
    assert.equal(await trackServerEvent("lesson_completed", uid, { lessonId: "lesson_001" }), false);
    assert.equal(captured.length, 0);
  });

  await check("crash reports and other purposes without usageData do not allow events", async () => {
    await db.doc(`users/${uid}/deletion/current`).delete();
    await db.doc(`users/${uid}/consent/current`).set(consent(false, {
      purposes: { notifications: true, marketing: true, analytics: true },
    }));
    captured.length = 0;
    assert.equal(await trackServerEvent("lesson_completed", uid, { lessonId: "lesson_001" }), false);
    assert.equal(captured.length, 0);
  });

  console.log(`${checks} server analytics consent regressions passed. No real analytics event emitted.`);
} finally {
  functions.logger.info = originalInfo;
  await db.doc(`users/${uid}/consent/current`).delete().catch(() => {});
  await db.doc(`users/${uid}/deletion/current`).delete().catch(() => {});
  await app.delete();
}
