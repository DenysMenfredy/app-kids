# ADR 0031 — A parent can delete one child and keep the account

Date: 2026-12-29 · Status: accepted; retention terms (D07) still open

## Context

Deleting data was all or nothing: the only path in the app closed the whole
account (ADR 0022/0023). A family with two children, or one that wants to start
over, had to write to support. Rules forbid client deletion on purpose, because
removing only the profile would leave the answers and progress behind.

## Decision

1. `deleteChildProfile` is an App Check-protected callable. It takes only
   `childId`; the parent is always the authenticated UID.
2. It needs an authentication from the last five minutes, checked on the server,
   like account deletion. The adult question (ADR 0030) runs on the device and is
   not proof of who is asking.
3. It does not need current consent: refusing new terms must not block deletion.
   It refuses while the account itself is being deleted.
4. One transaction deletes the profile and records a job in the server-only
   `childDeletionJobs`. Writers of child data require the profile when they
   commit, so nothing new can appear afterwards. `submitAssessment` wrote with a
   merge that could recreate the profile; it now updates and fails instead.
5. The same call then removes bookmarks, missions, summaries, sessions,
   attempts, progress, rewards, placement and creation requests of that child,
   and deletes the job. If it fails, the 15-minute deletion sweep retries with
   the backoff of ADR 0023. No record of a finished deletion is kept.
6. If the child was migrated from `primary` (ADR 0024), both copies and the
   mapping go together. The app hides the legacy copy, so it would otherwise
   reappear.

## Consequences

- Backend first, then the app: an older backend has no such callable.
- Subscription, consent, the parent's account and siblings are untouched.
- Technical logs already written may hold the account's internal code until they
  expire; they never held the child's (ADR 0028).
- A device that is offline keeps its cached name until it next opens the
  parents' area with a connection.
