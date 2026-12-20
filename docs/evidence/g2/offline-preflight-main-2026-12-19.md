# Final offline preflight on main — 2026-12-19

Scope: offline preflight after the T18/T19/T20 merges, executed on `main` at
`b5f4ab9` (PR #26) with `5fe51ee` (PR #27, T18 app), `2dd8397` (PR #25, T19
server), `85fafec` (PR #24, T18 backend) and `d76cbbb` (PR #23, T19 client).
The accompanying status update changes docs/evidence only. No functional code
was changed, and no cloud, deploy, billing, console, credential, real data or
PII was used or touched.

| Check | Result |
| --- | --- |
| `npm ci` in `backend/functions` | exit 0 (Node v22.19.0, npm 11.7.0) |
| Functions `npm test` on a clean `lib` build | **151 tests, 43 suites, 0 failed** |
| `npm run inventory:mvp` | exit 0; **exactly 2 scheduled jobs per environment**: `processAccountDeletions` and `sendDailyReminders`; T18 callable `ensureDailyMission` present; 19 callables, 2 Firestore triggers and 1 Auth trigger derived offline |
| `npm run alerts:check` | exit 0; **8 alerts validated locally (4 critical, 4 warning)**; cloud delivery not executed |
| Rules suite against the Firestore emulator | **51 tests, 17 suites, 0 failed** on `demo-letrando-rules` |

The canonical local port 8080 was occupied by an unrelated process, so the
Rules run used a temporary emulator config on loopback `127.0.0.1:18080`
outside git; the config was removed and no emulator process was left running.

## Commands run

```sh
cd backend/functions
export PATH="/home/denys7/.nvm/versions/node/v22.19.0/bin:$PATH"
rm -rf lib
npm ci
npm test
npm run inventory:mvp
npm run alerts:check

# Rules, with a temporary isolated emulator config (not committed):
firebase emulators:exec --config <temporary-config> --only firestore \
  --project demo-letrando-rules \
  'cd test/rules && FIRESTORE_EMULATOR_HOST=127.0.0.1:18080 \
   node --test firestore.rules.test.mjs'
```

## Still open (not executed)

- Cloud backup/restore/bucket/IAM, alert delivery proof in staging, deploy,
  billing/Blaze and console actions require owner credentials/decisions.
- T18/T19 staging and physical-device validation (real FCM/App Check,
  terminated-push deep link, quiet hours end to end, Crashlytics ingestion and
  release symbol upload) remains pending.
- D07 retention/consent wording and the Data Safety draft submission remain
  with Legal/founder/owner; no retention value was invented.
