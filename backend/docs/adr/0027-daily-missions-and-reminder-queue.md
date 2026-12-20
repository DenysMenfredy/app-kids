# ADR 0027 — Daily missions and indexed reminder queue (T18 backend)

Date: 2026-12-19 · Status: accepted for local implementation; cloud/deploy gates open

## Context

The legacy `sendDailyReminders` function ran an hourly collection-group scan
over every parent's notification preferences. It was not tied to a real
learning mission, did not revalidate lesson access or completion at send time,
had no per-parent/day queue or bounded retry/expiry, ignored quiet hours, and
would become an unbounded full-user scan as the product grew. T18 requires a
child daily mission, an indexed due-work queue, and revalidation immediately
before an external send.

D07 (legal copy and retention) is still open. This ADR defines the mechanism
and server policy; it does not invent a legal retention period.

## Decision

### Daily mission

- One server-owned document per child and local calendar day:
  `users/{uid}/children/{childId}/dailyMissions/{localDate}`. Fields:
  `schemaVersion: 1`, `localDate`, `childId`, `lessonId`, `timezone`, `status`
  (`pending` / `in_progress` / `completed`), and server timestamps. A mission
  is created only for the child's current lesson when the lesson and module
  are published and `lesson_access.ts` allows access for the current
  entitlement (module 1 free; later modules require a current
  `full_curriculum` entitlement). No eligible lesson means no mission.
- `ensureDailyMission` is an authenticated, App Check, parent-consent-gated
  callable. It returns (and creates if needed) today's mission for one owned
  child, or `mission: null` when there is no eligible lesson. The app reads
  missions under its own children (read-only Rules).
- `startLessonSession` marks today's matching mission `in_progress` when the
  child starts the current lesson. `completeLesson` marks today's mission
  `completed` when a first-time completion is awarded; the reminder worker
  also rechecks the day's `dailySummaries/{localDate}.lessonsCompleted`, so a
  failed pointer update cannot produce a reminder after study.

### Indexed reminder queue

- `scheduledNotifications/{daily_reminder_<uid>_<localDate>}` is the single
  parent/type/day job (consolidating all pending children into one generic
  parent reminder). Fields: schema version, type, uid, localDate, timezone,
  preferredTime, `dueAt`, `windowEndsAt`, `expiresAt`, `nextAttemptAt`,
  `status` (`pending` / `retry` / `processing` / `accepted` / `suppressed` /
  `expired`), `attempts`, claim/lease fields, reason/error code, and server
  timestamps. It contains no child name, token or message body.
- The Firestore composite index on
  `scheduledNotifications(type, status, nextAttemptAt)` serves the sweep
  query: due jobs only, ordered by `nextAttemptAt`, paginated 50 at a time
  (bounded pages per run). The sweep never scans parents or children
  globally; only a claimed due job reads that parent's children and missions.
- `sendDailyReminders` now runs every 5 minutes in `southamerica-east1`
  instead of the hourly scan. The export name is kept, so each environment
  keeps exactly two scheduled jobs: `sendDailyReminders` and
  `processAccountDeletions`. `ensureDailyMission` is a callable and
  `onNotificationPreferencesUpdated` is a Firestore trigger.
- A Firestore trigger on
  `users/{uid}/notificationPreferences/default` recomputes today's queue job
  when the parent changes `preferredTime` or `timezone`. The worker also
  rechecks the current schedule at claim time and reschedules instead of
  sending early. Stale preference snapshots cannot overwrite a newer schedule
  because the queue carries the preferences `updatedAt` marker.
- Quiet hours are a server policy: no reminder is sent between **21:00 and
  06:59** in the parent's local timezone. The preferred-time window (60
  minutes) is clipped to quiet hours on the same local day. A window that
  starts inside quiet hours is deferred to 07:00 only when its tail still
  fits; a preference entirely inside quiet hours produces no reminder that
  day. Parent timezones follow the existing validated timezone handling.
- Claim/lease: a worker claims a due job in a transaction with a random claim
  token and a 2-minute lease. Duplicate sweeps and crashed invocations are
  safe: one claim wins and the notification sender's existing lease/dedupe
  (`users/{uid}/notifications/daily_reminder_<localDate>`) prevents a second
  external send. FCM acceptance is not proof of device delivery.

### Revalidation and delivery outcome

Immediately before sending, the worker rechecks:

1. parent account exists and has no deletion tombstone blocking operations;
2. current parent consent is valid and explicitly allows the
   `notifications` purpose, and `notificationPreferences.dailyReminder` is
   enabled;
3. the queue job's `localDate` matches the parent's current local date and
   the current time is inside the eligible window (quiet hours respected);
4. at least one child has an active (`pending`/`in_progress`) mission for that
   date, has not completed a lesson today, and still has a published,
   entitlement-accessible lesson.

Failure of a condition suppresses the job with a reason code and sends
nothing. The payload is a fixed generic parent message, never a child name,
child ID, lesson title or token. Logs carry only outcome counters, attempts,
reason/error codes and parent UID where existing logs already use it; child
identifiers are stripped by the log sanitizer.

Transient failures (including FCM errors and no-device retries) use bounded
exponential backoff: max 3 attempts, 5 / 10 / 20 minute intervals, always
capped by the window end. Exhausted attempts or a closed window move the job
to `expired`; stale dates, disabled preferences/consent, deletion and no
eligible mission move it to `suppressed` or `expired` with a reason.

### Rules and compatibility

- Firestore Rules allow an owner to read their own children's daily missions
  and deny every client write. `scheduledNotifications` is server-only and
  denied to clients.
- The existing notification document key `daily_reminder_<localDate>` is
  preserved, so a legacy accepted notification is not sent twice.
- The legacy hourly `sendDailyReminders` scan is removed from the codebase; no
  migration of old preferences is required because preferences, devices and
  the notification dedupe document are reused.

## Consequences and remaining gates

- **Mobile (PR13):** the app should call `ensureDailyMission` on dashboard
  load, keep reading `dailyReminder` / `preferredTime` / `timezone`
  preferences, and record the parent consent with
  `purposes.notifications = true` when the parent opts into reminders. Until
  that app change lands, existing records with `notifications: false` fail
  closed and receive no reminders.
- **D07:** retention of terminal queue rows and consent text remain a
  placeholder pending legal review; terminal rows are minimal and contain no
  child data. Add TTL/cleanup together with the reviewed retention matrix.
- **Cloud:** no deploy, scheduler enablement, real FCM push or physical device
  test is claimed here. Real App Check/Play Integrity and notification
  delivery validation remain deployment/staging gates.
- **Scope:** achievement and weekly-report notification producers are still
  not implemented; this ADR only replaces the daily reminder path.

## Local evidence

- Domain tests: timezone conversion, quiet-hours clipping, preferred window,
  queue claim/lease policy, bounded attempts and dedupe keys.
- Functions suite exercises the server modules; Rules suite covers read-only
  mission access and server-only queue documents.
- `test:daily-missions:smoke` (isolated Auth/Firestore/Functions emulators,
  simulated FCM, synthetic accounts, cleanup on exit): auth/consent gate,
  free vs blocked Premium mission, no mission/no reminder, missing mission,
  completed mission/summary, consolidated parent send, concurrent sweeps,
  preference/consent/deletion/access suppression, quiet hours, preference
  reschedule, transient retry and attempt exhaustion.
