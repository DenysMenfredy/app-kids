# T20 local evidence — backup, isolated restore, alerts and deploy readiness

Date: 2026-12-19. Scope: local scripts/runbook/evidence only, executed against
isolated Firestore emulator namespaces. No cloud backup, restore, scheduler,
alert delivery, billing or console action was executed. No credentials, real
project, real child data/PII or push/billing side effects were used.

## Results

| Check | Result |
| --- | --- |
| `backend/functions`: `npm run build` | passed (TypeScript) |
| `test:backup-restore:drill` | passed on isolated `demo-letrando-t20-source` → `demo-letrando-t20-restore` namespaces |
| `alerts:check` | passed: 8 alerts validated locally (4 critical, 4 warning); cloud delivery not executed |
| `npm run inventory:mvp` | passed: exactly 2 scheduled jobs per environment (`sendDailyReminders`, `processAccountDeletions`) |
| `npm test` | passed (149 tests, 42 suites on this branch, clean `lib` build; T19 adds 2 analytics tests after merge) |
| Rules suite | unchanged by T20; baseline remains green |

## Backup/restore drill output (aggregate, no PII)

- Source documents: **26**; restored documents: **26**; before reapply: 26.
- Reapply deletions: **1 tombstone**, **1 user scrubbed**, **10 documents
  deleted** (user data tree, profile, billing trial, queue job, notification
  token, notification installation), **1 tombstone preserved**, **1 financial
  subscription placeholder preserved**; second apply deleted **0**.
- After reapply: **16 documents remain**; active family data (profile, consent,
  child, progress, daily summary, daily mission, device, notification prefs,
  queue job, subscription, content) preserved; deleted family child/progress/
  mission/device/consent/profile/queue/tokens removed.
- Local timings: backup **182 ms**, restore **33 ms**, reapply **208 ms** (local
  smoke measurements only, not cloud RPO/RTO).

## Commands run

```sh
cd backend/functions
npm run build
npm run alerts:check
npm run inventory:mvp
npm test

# Isolated Firestore emulator on non-canonical port (8080 was occupied);
# temporary emulator config outside git and not committed:
firebase emulators:exec --config <temporary-isolated-config> \
  --only firestore --project demo-letrando-t20-source \
  'cd functions && FIRESTORE_EMULATOR_HOST=127.0.0.1:18080 \
   GCLOUD_PROJECT=demo-letrando npm run test:backup-restore:drill \
   -- --evidence /tmp/opencode/t20-backup-restore-evidence.json'
```

## Deliverables

- `backend/functions/scripts/firestore_backup_restore.mjs` — emulator-only
  logical backup/restore/reapply-deletions CLI with guards (loopback emulator,
  `demo-*` projects, empty restore target, preserved collection groups).
- `backend/functions/scripts/backup_restore_smoke.mjs` — automated drill.
- `backend/ops/alerts/alert-catalog.json` + `scripts/alert_catalog.mjs` — 8
  alerts with signal, condition, owner, action and cloud-setup note.
- `backend/docs/backup-restore-alerts-runbook.md` — backup/restore/alerts
  runbook and deploy readiness review.
- `backend/docs/deploy-dev-runbook.md` — reviewed/updated (inventory gate,
  corporate project IDs, link to ops runbook).
- `.github/workflows/deploy-backend.yml` — adds `npm run inventory:mvp` to the
  pre-deploy Functions test step (asserts 2 scheduled jobs/environment).
- `backend/functions/scripts/mvp_inventory.mjs` — reports functions/jobs
  inventory offline.

## Requires cloud credentials / owner decisions (not executed)

- Backup bucket/IAM/lifecycle and managed backup or export; Storage versioning/
  copy; owner-only Auth export; isolated cloud restore project/drill and real
  RPO/RTO measurement.
- Notification channel, Cloud Monitoring log-based metrics/alert policies,
  App Check/budget alerts and delivery proof in staging; alert delivery was
  not tested here.
- D07 retention/legal placeholder (`<D07_RETENTION_DAYS>`, financial
  placeholder) and cost confirmation; adding a backup scheduler job would
  change the 2 scheduled jobs per environment assumption and needs CTO/founder
  cost decision.
- Billing G3/PR19 remains not started pending founder scope decision.
