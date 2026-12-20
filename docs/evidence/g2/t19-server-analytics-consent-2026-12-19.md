# T19 server local evidence — analytics consent gate

Date: 2026-12-19. Scope: local server implementation and synthetic emulator
checks only. No cloud deploy, BigQuery sink, billing/console change, mobile
SDK change or real family data was used.

## Results

| Check | Result |
| --- | --- |
| `backend/functions`: `npm test` | 151 tests passed (43 suites), including new analytics gate and consent-purpose tests |
| `test:analytics-consent:smoke` | 7 regressions passed against isolated Firestore emulator, logger captured in-process; no real analytics event emitted |
| `backend/test/rules` | no Rules changes in this PR; baseline suite remains unchanged |

## Commands run

```sh
cd backend/functions
npm test

# Isolated Firestore emulator (canonical 8080 occupied); synthetic project:
firebase emulators:exec --config <temporary-isolated-config> \
  --only firestore --project demo-letrando \
  'cd functions && FIRESTORE_EMULATOR_HOST=127.0.0.1:18080 \
   GCLOUD_PROJECT=demo-letrando npm run test:analytics-consent:smoke'
```

## Covered by the smoke

- Missing consent, `analytics: false`, outdated consent version and other
  purposes enabled without analytics → no-op, no `letrando_event` log.
- Current consent with `analytics: true` → one structured event; nested
  `childId`, `childProfileId` and `child_uid` values removed recursively while
  metrics (lessonId, score, count) remain.
- Turning analytics off stops subsequent events.
- Any deletion tombstone blocks analytics even with current `analytics: true`.

No secrets, tokens, PII or temporary emulator config are committed.
