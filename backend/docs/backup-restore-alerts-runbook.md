# Backup, isolated restore, alerts and deploy readiness runbook (T20)

Date: 2026-12-19. Status: local scripts/runbook/evidence prepared; **no cloud
backup, restore, scheduler, alert delivery, billing or console action was
executed**. Cloud execution requires owner credentials and explicit CTO/CEO
authorization. Environments: `letrando-dev-app`, `letrando-staging-app`,
`letrando-production` (account corporate). The bootstrap plan is in
`Shared/plans/cto-cloud-bootstrap-runbook-2026-12-19.md`; billing/Blaze is still
pending founder confirmation.

## 1. What exists and what needs cloud credentials

| Asset | Backup / recovery approach | Local status | Still needs cloud/owner |
| --- | --- | --- | --- |
| Firestore | Managed Firestore backup/export to a dedicated Cloud Storage bucket in `southamerica-east1`; schema/seed code in Git | Logical JSON backup/restore + isolated drill rehearsed on emulator (see §2) | Bucket/IAM, managed backup or export job, retention/lifecycle decision, restore into isolated project |
| Storage | Object versioning/copy of the default bucket; Storage Rules in Git | Storage Rules local; not part of the Firestore JSON drill | Bucket versioning, copy/retention policy, credentials |
| Auth | Owner-only `firebase auth:export` with hash parameters into an encrypted backup location; never commit exports | Not run locally | Owner credentials, encrypted storage, restore procedure and test accounts |
| Code, rules, indexes, seed | Git history + `deploy-backend.yml`; production content via `manageContent` | Covered by tests/CI | Deploy credentials/WIF/Environment setup |
| Secrets/config | GitHub Environments + Secret Manager; README/runbooks list required keys (never values) | Documented only | Owner sets values outside the repo |
| 2 scheduled jobs/env | Cloud Scheduler jobs created by Functions deploy: `sendDailyReminders` and `processAccountDeletions`; inventory asserted offline | `npm run inventory:mvp` reports 2 scheduled jobs | First deploy; verify scheduler jobs in cloud |
| Alerts | Catalog in `backend/ops/alerts/alert-catalog.json`; cloud alert policies/monitoring/budget | Catalog validated offline (`npm run alerts:check`) | Notification channel, Cloud Monitoring policies, owner credentials; delivery proof in staging |

Proposed MVP recovery targets: **RPO ≤ 24 hours, RTO ≤ 8 hours** (from the T20
plan). These are proposals, not measured cloud guarantees; confirm cost and
retention with the founder and D07 before enabling. The local emulator drill
timings in §2 are only local smoke measurements, not cloud RPO/RTO.

## 2. Local backup/restore rehearsal (executed, no credentials)

Scripts (emulator-only; refuse non-loopback `FIRESTORE_EMULATOR_HOST`,
non-`demo-*` project names, and non-empty restore targets):

- `backend/functions/scripts/firestore_backup_restore.mjs`:
  - `backup --project demo-... --out <file.json>` logical JSON export of all
    documents plus preserved collection groups (`deletion`, `subscriptions`);
  - `restore --project demo-... --in <file.json>` restore into an empty
    isolated namespace;
  - `reapply-deletions --project demo-... [--apply]` dry-run/apply of deletion
    tombstones: removes explicit user-data collections, profile, billing trial,
    notification queue/tokens/installations; preserves tombstones and
    `subscriptions` placeholder. Idempotent.
- `backend/functions/scripts/backup_restore_smoke.mjs`: seeds two synthetic
  families (active + deleted/tombstoned), backs up, restores into a separate
  isolated `demo-*` project namespace, reapplies deletions and writes aggregate
  JSON evidence without PII. It asserts active data survived, deleted child
  data/queue/devices/tokens are gone, tombstone + financial placeholder remain,
  and reapply is idempotent.

Run locally (isolated ports recommended when the canonical 8080 is occupied;
temporary emulator config stays outside git):

```sh
cd backend/functions
npm run build
npm run test:backup-restore:drill -- --evidence /tmp/opencode/t20-backup-restore-evidence.json
npm run alerts:check

# Standalone CLI example against a running Firestore emulator:
FIRESTORE_EMULATOR_HOST=127.0.0.1:8080 npm run ... # or:
node scripts/firestore_backup_restore.mjs backup \
  --project demo-letrando --out /tmp/opencode/backup.json
node scripts/firestore_backup_restore.mjs restore \
  --project demo-letrando-restore --in /tmp/opencode/backup.json
node scripts/firestore_backup_restore.mjs reapply-deletions \
  --project demo-letrando-restore --apply
```

Executed evidence (2026-12-19): 26 source documents → 26 restored → 10 deleted
by tombstone reapplication (1 tombstone, 1 user scrubbed, 1 subscription
preserved, 1 queue job/token/installation scrubbed) → 16 documents remain;
second apply deleted 0; local timings 161 ms backup / 18 ms restore / 174 ms
reapply. Evidence file: `docs/evidence/g2/t20-backup-restore-alerts-local-2026-12-19.md`.

## 3. Cloud backup setup (owner/CTO; not executed)

Do not run until billing/Blaze and the bucket/retention decision are approved.
Never put credentials, service-account JSON, tokens or real child data in the
repo/chat.

1. Create a dedicated backup bucket in `southamerica-east1` with uniform
   bucket-level access, restricted IAM and lifecycle/retention
   `<D07_RETENTION_DAYS>` (explicit placeholder; D07 is open). Record the
   approved period in the decision log.
2. Choose managed Firestore backups or a scheduled export to that bucket.
   **Note:** a separate Cloud Scheduler job for backups would add a third
   scheduler job per environment beyond the 2 already documented/estimated;
   confirm cost/quota with the CTO/founder. Prefer managed Firestore backups or
   an approved mechanism that preserves the 2-job inventory assumption, and
   update the inventory/cost decision if that changes.
3. Enable Storage object versioning or a scheduled copy for binary assets;
   document which buckets/prefixes are covered and which are derived content.
4. Export Auth only from an owner session with hash parameters into an
   encrypted restricted location; never write the export into Git or a public
   bucket. Test restoring into the isolated drill project only.
5. Configure alert delivery (see §5); record backup export timestamp and status
   in monitoring. Run a cloud restore drill after the first production backup
   exists and measure real RPO/RTO.

## 4. Isolated restore runbook (cloud; requires credentials/approval)

Use only on an incident/restore drill authorized by the CTO/CEO. The target is
a fresh isolated project, never the live production project on the first pass.

1. **Freeze side effects:** do not deploy Functions/schedulers into the restore
   target; do not configure real FCM/APNs keys, Play billing, Stripe keys or
   webhooks there. In any live environment during an incident, pause schedulers
   and external sends/payments as approved. The target must not contact real
   families.
2. **Create isolated target:** fresh project (for example
   `letrando-restore-drill-YYYYMMDD`) with Firestore Native in
   `southamerica-east1` and a bucket matching the backup location; use
   synthetic/test access only.
3. **Restore Firestore:** import the selected managed backup/export into the
   isolated project (use the backup timestamp as the RPO candidate). Do not
   import into an existing non-empty project.
4. **Restore complementary assets:** Storage objects from the matching backup
   copy; Auth hashed export only if needed for the drill, owner-only and
   encrypted; deploy only the matching commit's rules/indexes (or test with
   emulators); publish content via `manageContent` for production-like data.
5. **Reapply deletions (mandatory fence):** list `users/*/deletion/current`
   tombstones from the restored data and remove child/user data, profiles,
   devices, notification queues/tokens/installations as in
   `reapplyDeletions`. Preserve the tombstone and financial subscription
   placeholder pending D07. Verify no late callback/queue can recreate or
   notify deleted accounts.
6. **Quiesce notifications/billing in the drill:** with no Functions deployed
   and no FCM/payment credentials the project cannot send; if Functions must be
   deployed for validation, keep schedulers paused, scrub device tokens/queues
   first and keep external payment webhooks unconfigured.
7. **Validate:** compare document counts/samples per collection, references
   (children/lessons/content), rules behavior, auth/login for synthetic
   accounts, and billing reconciliation using synthetic data. Reapply deletion
   tombstones a second time to prove idempotence. Record RPO (backup age) and
   RTO (start-to-validated), exclusions and any gaps in JSON evidence with no
   PII.
8. **Destroy or archive the drill:** delete the isolated project/resources after
   approval or lock them down. Promoting restored data to production requires a
   separate CTO/CEO decision, an isolated validation result and a rollback plan
   (Firestore import overwrites documents; it is not a delete-all rollback).

## 5. Alerts (catalog + local validation; cloud delivery pending)

Catalog: `backend/ops/alerts/alert-catalog.json` (8 alerts: 4 critical, 4
warning). Validate offline with `cd backend/functions && npm run alerts:check`
(or `--json` for the plan). The validator does not call Google APIs and does
not claim delivery.

| Alert | Signal / threshold | Owner | First action |
| --- | --- | --- | --- |
| `cloud_functions_errors` | Cloud Logging severity>=ERROR on `cloud_run_revision` (Functions v2) or `cloud_function` (v1 `onUserCreated`), >=1 / 5m | Backend/CTO | Inspect function/logs, correlate deploy, rollback if needed |
| `scheduler_jobs_failed` | Cloud Scheduler status!=OK or invocation failure, >=1 / 15m | Backend | Check the 2 jobs/env (`sendDailyReminders`, `processAccountDeletions`), queue/logs, rerun after fix |
| `reminder_worker_failures` | `daily_reminder_job_crashed`, `send_failed` or `expired` spikes | Backend | Check consent/prefs/FCM/App Check, retry/expiry bounds, no out-of-window sends |
| `deletion_worker_failures` | `account_deletion_failed`, `child_deletion_failed` or `job_crashed`, >=1 / 15m | Backend | Inspect tombstone (no PII), Auth/Storage/Firestore, retry/backoff; never reopen account |
| `app_check_failures` | App Check 401/denied spike, >=5 / 10m or 3x baseline | Backend/Mobile | Check app registration, debug token only in dev, Play Integrity/SHA-256; do not disable enforcement |
| `firestore_storage_errors` | Unexpected 5xx/DEADLINE_EXCEEDED/PERMISSION_DENIED, >=5 / 10m | Backend | Check rules/indexes deploy, quotas, regional status; rollback if correlated |
| `backup_failed` | Backup/export failed or missing 24h daily backup | Backend/CTO | Check bucket/IAM/retention, run manual export, preserve last good backup |
| `billing_budget` | Budget 50/80/100% of approved cap | Founder/CTO | Review cost by project/service; alerts do not stop spend automatically; billing only after founder confirmation |

Cloud setup requiring owner credentials (not executed here): create a
notification channel (e.g. email/chat) and Cloud Monitoring log-based metrics /
alert policies for the rows above; verify scheduler job names in
`gcloud scheduler jobs list` for each project; create App Check/Cloud
Monitoring alerts; configure Billing budget + alerts in the billing console
with the founder. Prove at least one alert delivery in staging before launch;
that proof remains a gate.

## 6. Deploy readiness review (2026-12-19)

Reviewed `deploy-dev-runbook.md` and `deploy-backend.yml`:

- Project IDs are the corporate ones (`letrando-dev-app`,
  `letrando-staging-app`, `letrando-production`); production is never seeded.
- Workflow is manual (`workflow_dispatch`), WIF keyless, GitHub Environment
  approval, tests Functions + Rules before deploy, seeds dev/staging, uploads
  dev smoke evidence. The pre-deploy Functions step now also runs
  `npm run inventory:mvp`, which asserts **2 scheduled jobs per environment**
  (`sendDailyReminders`, `processAccountDeletions`). Current inventory also
  lists the T18 callable `ensureDailyMission` and trigger
  `onNotificationPreferencesUpdated`; no third scheduled job was added.
- T18 queue index `scheduledNotifications(type, status, nextAttemptAt)` and T18
  Rules are part of the deploy surfaces; T19 server is code-only (no new
  scheduled job); T20 adds no cloud resources.
- Owner setup remains blocked as in the deploy runbook: Blaze billing, APIs
  and Firestore/Storage resources, WIF provider/service account/IAM, GitHub
  Environment `dev` variables + required reviewers, App Check provider/debug
  token (for dev smoke), and physical/release App Check validation. No deploy
  is claimed; see the bootstrap runbook for the current console sequence.
- Rollback remains redeploy of the last green commit; never delete Firestore
  collections as rollback.

## 7. Open decisions / blockers

- **Owner/CTO credentials + console:** backup bucket/export, monitoring alert
  policies/channel, alert delivery proof, and isolated cloud restore drill.
- **D07/Founder:** retention period, legal copy, backup lifecycle, RPO/RTO
  cost confirmation. Placeholders (`<D07_RETENTION_DAYS>`,
  `d07-financial-placeholder-v1`) are explicit and must not be silently
  replaced with invented values.
- **Cost/g3:** backup scheduler job would change the 2-job assumption; decide
  before adding. Billing G3/PR19 remains not started pending scope decision.
