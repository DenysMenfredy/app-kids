# ADR 0028 — Server analytics respects the parent `analytics` purpose (T19 server)

Date: 2026-12-19 · Status: accepted for local implementation; D07/export gates open

## Context

ADR 0020 records the parent consent document with explicit purposes
(`notifications`, `marketing`, `analytics`) and left the existing
`trackServerEvent` path ungated: it wrote `letrando_event` structured logs
without consulting `purposes.analytics`. T19 requires analytics and crash
reporting to respect consent, avoid child PII in logs/analytics and avoid
double counting between client and server. D07 (reviewed copy, retention and
export policy) remains open with the placeholder version
`d07-placeholder-v1`.

## Decision

1. `trackServerEvent(event, uid, params)` becomes asynchronous and returns a
   boolean indicating whether an event was emitted. Before logging it reads
   `users/{uid}/consent/current` and `users/{uid}/deletion/current` and calls
   `serverEventAllowed`: the consent record must be current under the same
   allowlist/shape checks as ADR 0020 and have `purposes.analytics === true`;
   any existing account-deletion tombstone blocks emission. Missing, outdated,
   malformed or purpose-disabled consent is a no-op: no `letrando_event` log
   and no analytics payload. Firestore read failures fail closed.
2. The existing structured log shape stays stable (`letrando_event` with
   `event`, parent `uid`, redacted `params`, ISO timestamp). Child identifiers
   (`childId`, `childUid`, `childProfileId` and separator variants) are removed
   recursively by `redactChildIdentifiers`, including nested objects/arrays.
   Child names, emails, free answers, tokens or audio are never part of server
   event params.
3. Callers `completeLesson` (`lesson_completed`) and `submitAssessment`
   (`assessment_completed`) await the gate after their server-confirmed write.
   A consent/analytics read failure cannot fail the learning operation; it
   simply emits nothing. Server events remain the source of truth for
   server-confirmed outcomes (completion, assessment, subscription lifecycle);
   the Mobile client contract (confirmed with Mobile) is Crashlytics off by
   default, enabled only when the same consent predicate (current
   `schemaVersion=1`, matching `uid`, allowlisted `textVersion`, `acceptedAt`
   present, `purposes.analytics=true`) and a signed-in session hold, and sends
   no UID, name, email, child IDs, custom keys or duplicate product events.
   `recordParentConsent` is unchanged: the app resends the full purposes map
   and origin, preserving other purposes when toggling analytics.
4. Consent remains server-owned at `users/{uid}/consent/current`; Rules already
   deny client writes. No new field or collection is introduced. No event is
   emitted for users who only accepted the base child-data terms when
   `analytics` is false (the current app default until the client opts in).
5. Operational logs (`log`/`logError`) are written without this opt-in, so they
   never carry learning results: score, streak, duration, placement module or
   free-tier cap. `redactOperationalLog` drops those keys together with the
   child identifiers (amended 2026-12-29; `lesson_completed` and
   `assessment_completed` used to log them next to the parent UID).

## Consequences and remaining gates

- **D07:** reviewed consent text/version, retention/export policy and BigQuery
  sink/IAM controls remain open; no production analytics export is enabled by
  this ADR. The gate is testable with the placeholder version and will fail
  closed after a future version bump until re-consent.
- **Mobile:** client Crashlytics/event collection and Data Safety wording are
  tracked separately (Mobile PR #23); this server change does not enable any
  client SDK or analytics collection.
- **No cloud:** no deploy, sink creation, BigQuery dataset or console change
  was performed or claimed.

## Local evidence

- `domain/analytics.test.ts` covers current consent/analytics true, false,
  missing, outdated and tombstone blocking; `domain/consent.test.ts` covers
  purpose allowlisting.
- `test:analytics-consent:smoke` (Firestore emulator, synthetic parent,
  logger captured in-process): missing consent, analytics false, outdated
  version, analytics true emission with recursive child-ID redaction, toggling
  off, deletion tombstone and other-purpose-only cases (7 regressions, no real
  event emitted).
- Functions suite `npm test` passes 151 tests on this branch.

## Amendment — usage data is its own purpose (2026-12-29)

The app's only switch said "Enviar relatórios de erro", but it set `analytics`,
which also released server usage events (score, duration, streak). Parents were
not told that, so one choice cannot stand for both:

- `analytics` keeps what the switch described: crash reports from the device.
- The new purpose `usageData` gates `trackServerEvent`. Wherever the sections
  above say `purposes.analytics` for server events, read `purposes.usageData`.
- Both start false and have separate switches with the full list of what is
  sent. The web shows only usage data, because it has no Crashlytics.
- Records and clients without `usageData` stay valid and read as false. Nobody
  who had turned on crash reports is opted into usage events.
- Release order: backend first. An older backend rejects the new key, and an
  app from before this change asks for the terms again when it reads a record
  that has it.
