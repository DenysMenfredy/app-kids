/**
 * Local validator/planner for the ops alert catalog. No network calls and no
 * credentials: confirms every alert has a signal, condition, owner, runbook
 * action and cloud-setup note, and prints the names that require cloud setup.
 */
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { fileURLToPath } from "node:url";

const catalogUrl = new URL("../../ops/alerts/alert-catalog.json", import.meta.url);
const catalog = JSON.parse(readFileSync(catalogUrl, "utf8"));

assert.equal(catalog.schemaVersion, 1);
assert.equal(Array.isArray(catalog.alerts), true);
assert.ok(catalog.alerts.length >= 6);

const required = ["id", "name", "severity", "signal", "condition", "owner", "runbookAction", "cloudSetup"];
const severities = new Set(["critical", "warning", "info"]);
const seen = new Set();
for (const alert of catalog.alerts) {
  for (const field of required) {
    assert.equal(typeof alert[field], "string", `${alert.id ?? "unknown"} missing ${field}`);
    assert.ok(alert[field].trim().length > 0, `${alert.id ?? "unknown"} has empty ${field}`);
  }
  assert.equal(severities.has(alert.severity), true, `${alert.id} has unknown severity`);
  assert.equal(seen.has(alert.id), false, `duplicate alert id: ${alert.id}`);
  seen.add(alert.id);
}

// Functions v2 log under cloud_run_revision; filtering only cloud_function
// would silently miss every function except the v1 auth trigger.
const functionErrors = catalog.alerts.find((alert) => alert.id === "cloud_functions_errors");
assert.ok(functionErrors, "cloud_functions_errors alert is required");
for (const resourceType of ["cloud_run_revision", "cloud_function"]) {
  assert.ok(
    functionErrors.signal.includes(`resource.type="${resourceType}"`),
    `cloud_functions_errors must cover resource.type="${resourceType}"`,
  );
}

const plan = {
  status: "validated-locally",
  file: fileURLToPath(catalogUrl),
  alertCount: catalog.alerts.length,
  critical: catalog.alerts.filter((alert) => alert.severity === "critical").map((alert) => alert.id),
  warning: catalog.alerts.filter((alert) => alert.severity === "warning").map((alert) => alert.id),
  owners: [...new Set(catalog.alerts.map((alert) => alert.owner))].sort(),
  cloudDelivery: "not-executed-requires-owner-credentials-and-notification-channel",
  alertsNeedingCloudSetup: catalog.alerts.map((alert) => alert.id),
  note: catalog.environmentNote,
};

if (process.argv.includes("--json")) {
  console.log(JSON.stringify(plan, null, 2));
} else {
  console.log(`alert catalog: ${plan.alertCount} alerts validated locally (${plan.critical.length} critical, ${plan.warning.length} warning).`);
  console.log("cloud delivery not executed: requires owner credentials/notification channel; see backend/docs/backup-restore-alerts-runbook.md");
}
