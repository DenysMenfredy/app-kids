# T18 backend local evidence — daily missions and indexed reminder queue

Date: 2026-12-19. Scope: local implementation and synthetic emulator checks
only. No cloud deploy, scheduler enablement, billing, console change or real
FCM push was performed. No real family data or PII was used.

## Results

| Check | Result |
| --- | --- |
| `backend/functions`: `npm test` | 149 tests passed (42 suites), including new daily-mission domain and consent-purpose tests |
| `backend/test/rules`: `npm test` | 51 tests passed (17 suites), including daily-mission read-only Rules and server-only queue denial |
| `npm run inventory:mvp` | passed |
| `test:daily-missions:smoke` | 20 regressions passed on isolated Auth/Firestore/Functions emulators, simulated FCM, cleanup on exit |

## Commands run

```sh
cd backend/functions
npm test
npm run inventory:mvp

cd ../test/rules
npm test

# Isolated emulator ports (canonical 8080 was occupied by another process);
# synthetic project demo-letrando, FCM mocked in-process, fixtures removed.
firebase emulators:exec --config <temporary-isolated-config> \
  --only auth,firestore,functions --project demo-letrando \
  'cd functions && FIRESTORE_EMULATOR_HOST=127.0.0.1:18080 \
   FIREBASE_AUTH_EMULATOR_HOST=127.0.0.1:19099 \
   GCLOUD_PROJECT=demo-letrando SMOKE_FUNCTIONS_HOST=127.0.0.1:15001 \
   npm run test:daily-missions:smoke'
```

## Covered by the smoke

- `ensureDailyMission`: unauthenticated rejected, missing/outdated consent
  rejected, free published lesson creates a pending mission, blocked Premium
  lesson creates no mission/reminder, active `full_curriculum` entitlement
  permits the Premium lesson.
- No mission → no reminder; missing mission job suppressed; completed mission
  and completed daily summary suppress; revoked lesson access suppresses.
- Pending eligible missions → one consolidated generic parent reminder per
  day; second sweep and concurrent sweeps do not duplicate; payload contains
  neither child name nor child ID.
- Disabled preference, consent without `notifications` purpose, outdated
  consent and pending account deletion suppress without sending.
- Quiet hours (21:00–06:59 local) suppress; preference change reschedules
  before the old due time; transient FCM failure backs off (5 min) and succeeds
  within the window; three failed attempts expire without further sends.

## Remaining external gates

- No mobile PR13 integration yet (`ensureDailyMission` call, reminder
  preference/consent `notifications: true`, deep link on authenticated
  redirect).
- No real FCM delivery, App Check/Play Integrity, scheduler deploy or
  staging/physical-device validation.
- D07 retention/legal text remains open; terminal queue rows are minimal and
  contain no child data.

No temporary emulator config, credential, token or PII is committed.
