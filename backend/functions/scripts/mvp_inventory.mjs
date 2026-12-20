/** F0 repository inventory; optional emulator count is read-only and contains no PII. */
import assert from "node:assert/strict";
import { existsSync, readdirSync, readFileSync, statSync } from "node:fs";
import { join } from "node:path";
import { fileURLToPath } from "node:url";

const root = new URL("../../../", import.meta.url);
const read = (path) => readFileSync(new URL(path, root), "utf8");
const json = (path) => JSON.parse(read(path));

function sourceFiles(dir) {
  const files = [];
  for (const entry of readdirSync(dir).sort()) {
    const full = join(dir, entry);
    if (statSync(full).isDirectory()) files.push(...sourceFiles(full));
    else if (entry.endsWith(".ts") && !entry.endsWith(".test.ts")) files.push(full);
  }
  return files;
}

function functionInventory() {
  const srcDir = fileURLToPath(new URL("backend/functions/src/", root));
  const buckets = {
    scheduledJobs: new Set(),
    callables: new Set(),
    firestoreTriggers: new Set(),
    authTriggers: new Set(),
  };
  const patterns = [
    ["scheduledJobs", /export const (\w+)\s*=\s*onSchedule\s*\(/g],
    ["callables", /export const (\w+)\s*=\s*onCall\s*\(/g],
    ["firestoreTriggers", /export const (\w+)\s*=\s*onDocument(?:Written|Created|Updated|Deleted)\s*\(/g],
    ["authTriggers", /export const (\w+)\s*=\s*functionsV1/g],
  ];
  for (const file of sourceFiles(srcDir)) {
    const content = readFileSync(file, "utf8");
    for (const [bucket, pattern] of patterns) {
      for (const match of content.matchAll(pattern)) {
        buckets[bucket].add(match[1]);
      }
    }
  }
  for (const bucket of Object.values(buckets)) {
    if (bucket.size === 0) throw new Error("Functions inventory scan found no entries.");
  }
  const scheduled = [...buckets.scheduledJobs].sort();
  assert.equal(
    scheduled.length,
    2,
    `Expected exactly 2 scheduled functions per environment, found: ${scheduled.join(", ")}`,
  );
  return {
    scheduledJobsPerEnvironment: scheduled.length,
    scheduledJobs: scheduled,
    callables: [...buckets.callables].sort(),
    firestoreTriggers: [...buckets.firestoreTriggers].sort(),
    authTriggers: [...buckets.authTriggers].sort(),
    rule: "2 scheduled jobs per environment; update inventory/ADR/cost decision before adding one.",
    derivedFrom: "backend/functions/src exports (offline, no cloud credentials)",
  };
}
const modules = json("backend/seed/modules/modules.json");
const lessons = json("backend/seed/lessons/lessons.json");
const activities = json("backend/seed/activities/activities.json");
const stories = json("backend/seed/stories/stories.json");
const books = json("backend/seed/books/books.json");
const bookContents = json("backend/seed/bookContents/bookContents.json");
assert.equal(modules.length, 7); assert.equal(lessons.length, 37);
assert.equal(stories.length, 6); assert.equal(books.length, 6);
assert.equal(bookContents.length, 6);
assert.equal(new Set(lessons.map((lesson) => lesson.id)).size, lessons.length);
const report = {
  scope: "repository plus optional local demo emulator, not remote project/console evidence",
  firebaseProjects: json("backend/.firebaserc").projects,
  region: "southamerica-east1", nativeId: "br.com.lele.lele",
  nativeConfigPresent: {
    android: existsSync(new URL("lele/android/app/google-services.json", root)),
    ios: existsSync(new URL("lele/ios/Runner/GoogleService-Info.plist", root)),
  },
  manifest: { modules: modules.length, lessons: lessons.length,
    coreActivities: activities.length, comprehensionStories: stories.length, books: books.length,
    bookPayloads: bookContents.length },
  billing: { channel: "native_stores_only", trialPromise: false,
    periods: ["monthly", "quarterly", "annual"],
    approvedStoreProductIds: [], remoteCustomerInventory: "not inspected; legacy reconciliation preserved" },
  functionsInventory: functionInventory(),
  legacyData: { remotePrimaryCount: "not inspected; staging migration not authorized by local evidence" },
};
if (process.argv.includes("--emulator")) {
  assert.match(process.env.FIRESTORE_EMULATOR_HOST ?? "", /^(127\.0\.0\.1|localhost):\d+$/);
  const { initializeApp } = await import("firebase-admin/app");
  const { getFirestore } = await import("firebase-admin/firestore");
  const app = initializeApp({ projectId: "demo-letrando" });
  try {
    // Empty projection: no child name, avatar, birth data or progress is fetched.
    const children = await getFirestore().collectionGroup("children").select().get();
    report.legacyData.localDemoChildren = children.size;
    report.legacyData.localDemoPrimary = children.docs.filter((doc) => doc.id === "primary").length;
  } finally { await app.delete(); }
}
console.log(JSON.stringify(report, null, 2));
