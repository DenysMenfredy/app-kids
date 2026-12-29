# ADR 0030 — Parental gate in front of the parent area

Date: 2026-12-29 · Status: accepted for local implementation

## Context

The child home had a menu button that opened the parent dashboard in one tap,
and from there account settings, child profiles and the paywall. A locked
lesson or book also led a child straight to the paywall. The MVP plan requires
a parental gate before purchases and forbids an inaccessible reading task as
the only control.

## Decision

1. The router redirects every parent route (`/dashboard`, `/notifications`,
   `/settings`, `/paywall`, `/profile-setup`, `/assessment`) to
   `/parental-gate` while the area is locked. Buttons do not carry the check,
   so notification taps and web addresses are covered too.
2. The challenge is a multiplication with factors from 6 to 9. A wrong answer
   brings a new question; three wrong answers block guessing for 30 seconds.
   The question has a spoken form for screen readers.
3. The area starts locked on every cold start and locks again whenever a child
   route opens. Being signed out on `/login` or `/register` unlocks it, because
   the next step there is the account's credentials.
4. The state is in memory only. Nothing about it is stored, logged or sent.
5. **This is not authorization.** Entitlements, roles, child-data scope and
   account deletion stay decided by the backend and Security Rules, which do
   not know the gate exists. Account deletion still requires recent
   reauthentication.

## Consequences and limits

- A parent answers one question each time the app is reopened. "Ir para o modo
  criança" is offered on the same screen, so a child reopening the app is not
  stuck.
- The area stays open while the parent does not enter child mode, including
  after the app returns from the background without being killed.
- The consent screen (ADR 0020) is shown above the router and is not gated.
- A child who knows multiplication tables, or has a calculator, can pass. A
  parent PIN would be stronger but needs a recovery flow; revisit it before
  enabling purchases, together with store policy review.

## Local evidence

`lele/test/parental_gate_test.dart` covers the challenge, cooldown, redirects,
destination validation and the flows from child home and books. The screen is
also in the responsive and contrast suites.
