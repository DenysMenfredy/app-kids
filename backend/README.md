# Letrando Backend — Firebase

Implements `Letrando_Firebase_System_Design_Specification.pdf`: Firebase-first
MVP backend for the Letrando literacy app (Flutter client in `../lele`).

## Layout

```
backend/
├── firebase.json              # Firestore/Storage/Functions/Hosting/emulator config
├── .firebaserc                # letrando-dev-app / letrando-staging-app / letrando-production aliases
├── firestore.rules            # client trust boundary (§12–§14)
├── firestore.indexes.json
├── storage.rules              # binary content assets only (§6)
├── functions/                 # Cloud Functions — TypeScript, Node 22, v2 API
│   └── src/
│       ├── config.ts          # Secret Manager + per-env params
│       ├── lib/               # firestore paths, guards, idempotency, logging
│       ├── domain/            # pure logic: plans, subscription, entitlement,
│       │                      # reminders, assessment, gamification
│       │                      # (fully unit-tested)
│       ├── auth/              # onUserCreated bootstrap
│       ├── payments/          # provider abstraction, Stripe checkout/portal,
│       │                      # webhook (signature + idempotency)
│       ├── subscriptions/     # syncEntitlement trigger (single writer)
│       ├── notifications/     # registerDevice, ensureDailyMission, reminder queue, FCM fan-out
│       ├── profiles/          # server-issued child profile IDs
│       ├── consent/           # server-owned parent consent (ADR 0020)
│       ├── account/           # deletion request + durable worker (ADR 0022/0023)
│       ├── learning/          # sessions, scored attempts, completion,
│       │                      # updateProgress, submitAssessment
│       ├── analytics/         # consent-gated trackServerEvent → structured logs → BigQuery
│       └── admin/             # setUserRole (custom claims), manageContent
├── dev.sh                     # run the whole backend on emulators
├── smoke.sh                   # end-to-end check against those emulators
├── content/bncc_alignment.json # BNCC crosswalk (reference, not seeded)
├── seed/                      # curriculum content, imported into Firestore
│   ├── courses/ modules/      # 1 course, 7 modules
│   ├── lessons/               # 31 four-step lessons + 6 five-step story lessons
│   ├── activities/            # 148 original exercises + 6 comprehension steps
│   ├── stories/               # 6 versioned module-7 page/question bundles
│   └── assessments/           # onboarding placement questionnaire
├── test/rules/                # Security Rules tests (Firestore emulator)
└── docs/adr/                  # architecture decision records
```

## Trust model

The mobile client is untrusted. It may only:

- read/write approved fields of its own profile and existing child profiles,
  and its own notification preferences; read its own sessions and learning
  data (the latter are written by trusted functions, ADR 0006);
- read its own parent-consent record; only `recordParentConsent` writes it
  (ADR 0020);
- read its own account-deletion tombstone; only `requestAccountDeletion`
  writes it (ADR 0022);
- read its own subscriptions/entitlements/notifications/devices;
- read public catalog metadata; read first-module activity/story payloads or
  Premium payloads only while their server entitlement is current.

Everything privileged — checkout creation, webhook processing, entitlement
activation, role assignment, child-profile creation, parent consent, account
deletion, content publishing, device registration, notification fan-out,
assessment scoring and reward granting — happens in Cloud Functions guarded by
auth, applicable role checks and App Check. Child-profile creation and every
child-data write also require the current consent version and fail closed
without it; a pending deletion request blocks them even when consent is current.

## Learning flow (§5, ADR 0003)

```
Flutter → reads assessments/{id}          (labels only; weights ignored)
        → submitAssessment {questionId: optionId}
        → backend scores from the STORED weights → placement band
        → writes child learningLevel/currentCourseId/currentLessonId
          + users/{uid}/assessmentResults/{childId}

Flutter → startLessonSession {lessonId, childId, contentVersion}
        → backend validates current journey + published activity manifest
        → submitActivityAttempt {sessionId, activityId, response, requestId}
        → backend scores against published content; session records evidence
        → completeLesson {lessonId, childId, sessionId}
        → backend requires every exercise/question and derives lesson statistics
        → transaction: already completed? → no reward
        → else applyLessonReward (XP, coins, local-calendar streak)
        → users/{uid}/gamification/{childId}   (client-read-only)
        → and, when this was the lesson the child was on,
          currentLessonId moves to the next one in the course
```

Child profile creation uses `createChildProfile {requestId, profile}`. The
callable authenticates and validates the parent request, applies App Check,
allocates the document ID on the server, and makes same-request retries
idempotent. Clients can query their own child list and edit allowlisted fields
on an existing profile; client document creation is denied by Rules (ADR 0008).

XP, coins, score, answer counts and duration are never trusted from client
payloads; the app reads the resulting server documents. Trace evidence is
limited to gesture metadata and does not claim to verify handwriting accuracy.

## Content model (§5)

The curriculum is data, not code. `seed/` holds it as the documents Firestore
stores, and `npm run seed` imports them:

Module metadata remains readable, but activity answer keys and story payloads
are protected by Security Rules and by the session callables: module 1 is free;
later modules require the current `full_curriculum` entitlement. A stale
`active` flag without a valid period is insufficient. Book pages and protected
media still need a real backend catalog/Storage contract before publication.

```
seed/{courses,modules,lessons,activities,stories,assessments}/
      │  npm run seed
      ▼
Firestore
```

The current content is the BNCC-aligned bundle
(`jornada_alfabetizacao_bncc_seed.zip`): 1 course, 7 modules, 37 lessons,
148 original activities plus six executable comprehension steps and six stories,
progressing vowels and tracing → visual
recognition → phonological awareness → grapheme-phoneme and blending →
words and digraphs → short phrases → stories and comprehension. Distractors
teach rather than pad: module 4's listening exercises are near-minimal pairs
(FOCA / FADA / FACA), and module 3's share an initial sound.

`content/bncc_alignment.json` maps modules to BNCC goals. It is a
pedagogical crosswalk for the team, deliberately **not** seeded and not a
claim of curricular compliance — the BNCC separates Educação Infantil
objectives by age band from Ensino Fundamental skills, and this product
spans 3–7, so difficulty has to follow the child's assessment rather than a
grade.

Content is hand-maintained: edit the files under `seed/` (or replace them
from a new bundle) and re-run the import. Every `npm test` validates them
(`src/content/seed_content.test.ts` checks ids, cross-references, lesson
ordering, per-activity payloads, that all four activities of a lesson teach
the same letter, and that no matching exercise pairs I with L):

```
courses/{courseId}          → moduleIds, locale, published
modules/{moduleId}          → courseId, number, title, lessonTheme,
                              firstLessonId, lessonCount
lessons/{lessonId}          → moduleId, number, order, title, theme,
                              estimatedMinutes, activityIds
activities/{activityId}     → lessonId, type, order, difficulty, instruction
stories/{storyId}           → lessonId, schemaVersion, contentVersion,
                              title, pages[], questions[]
```

Lessons play `tap`, `match`, `trace`, `listen`, with a final `story` step in
lessons 032–037. Each carries only what its exercise needs:

| type | payload |
| --- | --- |
| `tap` | `target`, `options[]` (one `correct`), `speech` |
| `match` | `pairs[]` of upper/lower, `lowercaseOrder` for the right column |
| `trace` | `letter` |
| `listen` | `answer`, `options[]` (one `correct`), `speech` |
| `story` | `storyId` → versioned pages, illustrations and comprehension questions |

`speech` is the pt-BR text the app reads aloud, including how each letter is
*said* ("bê", "éle-agá"); recorded audio replaces it once assets exist. Two
content rules are enforced by tests: exactly one correct option per
exercise, and never uppercase `I` alongside `L` — the same glyph in most
fonts, so the child couldn't tell them apart.

Module lesson ranges match the assessment's placement bands and the app's
`curriculum`, asserted by tests on both sides.

The story reader supports navigation, pt-BR narration and question feedback.
Every question is scored server-side and required before rewards. New sessions
pin content fingerprints; edited payloads cannot change an in-flight score.
Protected payload loading and progress require a connection, while a run may
display the pages it already loaded. Publication validates the whole lesson
bundle and advances its revision. See ADR 0014 for D04–D06 and rollout gates.

## Lesson recovery

Lesson starts use a persisted request key so a lost response reuses the same
server session. On app reopen, the lesson intro offers continuation or restart.
`recoverLessonSession` rechecks current ownership/content/access and returns
the confirmed exercise cursor and matching/story items. It excludes time spent
away from the app. Unacknowledged answers remain in a bounded UID/child-local
retry queue; completion waits for their acknowledgement and exposes a save
retry instead of an unconfirmed reward. Logout clears that owner's queue.
The recovery window is 24 hours; unfinished drawing/page UI is replayed from
the current exercise. See ADR 0015 and `test:learning:smoke`/`test:stories:smoke`.

## Payments flow (§8)

**Current plan v2:** new subscriptions use only Google Play/App Store, with
server-side verification. Acquisition is disabled while native F3 is unfinished.
`createCheckoutSession` now rejects every new request, even a previously
approved web app. The diagram below describes preserved legacy reconciliation,
not a supported new acquisition path. Keep existing customer contracts,
webhook signature/idempotency checks, portal and entitlement synchronization
until a remote customer inventory and native staging tests authorize retirement.
See ADR 0017. No remote endpoint or real contract was changed in this local pass.

```
Flutter → createCheckoutSession (callable, App Check, plan validation)
        → Stripe Checkout (hosted page; no card data in the app)
        → Stripe webhook → verify signature → webhookEvents idempotency claim
        → users/{uid}/subscriptions/{subId} upsert
        → syncEntitlement trigger → users/{uid}/entitlements/premium
```

Premium is never activated from the checkout redirect. BRL is stored as
integer cents (R$149,90 = 14990).

## Running it locally

```bash
./dev.sh          # build functions + start Auth/Firestore/Functions emulators,
                  # seeding backend/seed/ on first run. UI: localhost:4000
./dev.sh --reseed # start from a clean database
./smoke.sh        # end-to-end check against the running emulators
```

`dev.sh` runs under the throwaway project `demo-letrando`, so no credentials
are involved and nothing can reach a real project. See the root README for
pointing the Flutter app at it.

`smoke.sh` walks the slice the unit suites can't: sign-up → profile bootstrap
→ rejects an unverified email → verifies the emulator-only test account →
idempotent server-issued child creation → rules-enforced profile edit →
server-side assessment scoring → scored activity attempts → concurrent and
replayed lesson completion → denied client XP write. It uses a random password
and removes the temporary smoke-test parent and Firestore subcollections when
it exits.

The parent dashboard's weekly totals come from server-owned daily summaries.
The additional lifecycle/summary integration check uses only the running demo
emulators and removes its temporary users:

```bash
FIRESTORE_EMULATOR_HOST=127.0.0.1:8080 \
FIREBASE_AUTH_EMULATOR_HOST=127.0.0.1:9099 \
npm --prefix functions run test:learning:smoke
```

It covers bounded presence, pause/resume, delayed commands, child ownership,
concurrent completion, replay, and exact summary contributions. ADR 0013
documents the active-time and calendar policy; historical session time is not
backfilled from wall-clock durations.

All six comprehension lessons have a separate demo-only integration check:

```bash
FIRESTORE_EMULATOR_HOST=127.0.0.1:8080 \
FIREBASE_AUTH_EMULATOR_HOST=127.0.0.1:9099 \
npm --prefix functions run test:stories:smoke
```

It covers required questions, trusted wrong-answer scoring, retries, parallel
completion, Premium expiry, parent ownership and edited-content rejection.
Only disposable accounts and namespaced test content are removed on exit.
Existing emulator exports refresh committed lessons/activities/stories/books
on startup; parent, child and earned-progress documents are not reset.

If signup succeeds but saving a child's profile fails, check the Functions
terminal for `Loaded functions definitions from source` and a
`createChildProfile` initialization message. A terminal waiting at
`Prompting for parameters` can have open emulator ports while every callable
still returns 404. The committed `functions/.env.demo-letrando` supplies
fake payment parameters and explicitly disables web checkout so startup
does not wait for that prompt. Restart `./dev.sh` after adding a callable or
changing its configuration; normal shutdown exports the local data.

`No AppCheckProvider installed` in an Android emulator run is a separate SDK
warning: the app intentionally skips App Check in emulator mode, and the
callables skip only attestation enforcement there (ADR 0004). Auth and child
ownership checks still run. A missing-provider warning alone does not mean
that a child-profile request was rejected.

The Rules suite uses `demo-letrando-rules` with separate ports, while
`dev.sh` uses `demo-letrando`. Both the project IDs and ports must differ:
the Firebase CLI stores its emulator hub locator per project, so reusing
the development project can break discovery and data export after tests.

## Commands

```bash
cd functions
npm install
npm test                # TypeScript build + domain and seed-integrity tests

# Seed educational content (course, modules, lessons, activities, assessment)
FIRESTORE_EMULATOR_HOST=localhost:8080 npm run seed -- --project letrando-dev-app
GOOGLE_APPLICATION_CREDENTIALS=sa.json npm run seed -- --project letrando-dev-app

# Security Rules tests — 49 tests against the Firestore emulator.
# firebase-tools is a local devDependency; the emulator needs Java 25+.
cd ../test/rules
npm install
npm test                # firebase emulators:exec → node --test (49 tests)

# Real-environment smoke (after a dev/staging deploy): creates a synthetic
# parent, exercises App Check + createChildProfile, and always cleans up.
APP_CHECK_DEBUG_TOKEN=... npm run smoke:dev -- --project letrando-dev-app

# Daily missions + indexed reminder queue (Auth + Firestore + Functions emulators):
# FIRESTORE_EMULATOR_HOST=127.0.0.1:8080 FIREBASE_AUTH_EMULATOR_HOST=127.0.0.1:9099 \
#   SMOKE_FUNCTIONS_HOST=127.0.0.1:5001 npm run test:daily-missions:smoke

# T20 local backup/restore isolated drill + alert catalog validation:
# cd backend/functions && npm run build
# FIRESTORE_EMULATOR_HOST=127.0.0.1:8080 npm run test:backup-restore:drill
# npm run alerts:check
# Runbook: docs/backup-restore-alerts-runbook.md

# Durable deletion worker smoke (Auth + Firestore + Storage emulators):
# STORAGE_BUCKET=demo-letrando.appspot.com \
#   STORAGE_EMULATOR_HOST=http://127.0.0.1:9190 npm run test:deletion:smoke

# Server analytics consent gate (Firestore emulator only):
# FIRESTORE_EMULATOR_HOST=127.0.0.1:8080 npm run test:analytics-consent:smoke

# F2 isolation between two synthetic families (Auth + Firestore + Functions + seed):
# SMOKE_FUNCTIONS_HOST=127.0.0.1:5001 npm run test:isolation:smoke

# Legacy `primary` child migration rehearsal (Firestore emulator only; dry-run
# unless --apply, rollback with --rollback):
npm run migrate:primary -- --project demo-letrando
npm run migrate:primary -- --project demo-letrando --apply
npm run migrate:primary -- --project demo-letrando --rollback
npm run test:primary-migration:smoke

# Module-1 repair for children above module 1 without entitlement (Firestore
# emulator only; dry-run unless --apply, rollback with --rollback):
npm run repair:module-one -- --project demo-letrando
npm run repair:module-one -- --project demo-letrando --apply
npm run repair:module-one -- --project demo-letrando --rollback
npm run test:module-one-repair:smoke

# G1 free-tier placement cap (Auth + Firestore + Functions + seed):
# SMOKE_FUNCTIONS_HOST=127.0.0.1:5001 npm run test:assessment-placement:smoke

# Deploy: prefer the manual "Deploy backend" GitHub workflow. It tests, deploys,
# seeds dev/staging and runs the dev smoke; see docs/deploy-dev-runbook.md.
firebase deploy --project dev        # letrando-dev-app
firebase deploy --project staging
firebase deploy --project production
```

## Environment setup (per Firebase project)

This list contains historical legacy Stripe/analytics operations. Do not enable
new external acquisition or analytics collection from it: plan v2 requires
native store APIs/callbacks, and D07/child-distribution consent eligibility is
still open. First follow `../lele/config/README.md` for public build configuration
and ADR 0017 for the current gates; do not place server credentials in the app.

1. Create the three Firebase projects from `.firebaserc`.
2. Secrets (Secret Manager):
   `firebase functions:secrets:set STRIPE_SECRET_KEY --project <env>` and
   `STRIPE_WEBHOOK_SECRET`.
3. Params (`.env.<project>` files or deploy prompts):
   `STRIPE_PRICE_FOUNDER_MONTHLY|QUARTERLY|ANNUAL`, `CHECKOUT_RETURN_URL`,
   `WEB_ALLOWED_ORIGINS` (comma-separated exact web origins, no wildcard;
   https outside the emulator; public config, never a secret). Local web/PWA
   Hosting preview and the paused F1 deploy plan are in
   `docs/web-hosting-runbook.md`.
4. Point the Stripe webhook endpoint at the deployed `stripeWebhook` URL and
   subscribe to: `checkout.session.completed`, `customer.subscription.*`,
   `invoice.paid`, `invoice.payment_failed`.
5. Enable App Check (Play Integrity / App Attest) and enforce it for
   Firestore, Functions and Storage.
6. BigQuery: create a Cloud Logging sink filtered on
   `jsonPayload.message="letrando_event"` (server events) and enable the
   Firebase Analytics BigQuery export (client events).
7. Seed the curriculum and assessment (`npm run seed` above). Without the
   assessment, `submitAssessment` returns "Avaliação indisponível" and the
   app shows its offline fallback placement.

Never use production payment credentials or production data during
development (spec §21).

## Not yet wired (deliberate MVP cuts)

- **Release blocker:** the App Check client integration is present, but its
  Play Integrity/App Attest and web registrations plus physical-device tests
  are still outstanding. Enforcement remains on outside the emulator
  (ADR 0004).
- Apple/Google native billing providers (interface ready in
  `payments/provider.ts`; see ADR 0002).
- Only the module *ranges* are still mirrored in app code (`curriculum` in
  the Flutter app); lessons and activities themselves are fetched. The app
  keeps one bundled sample lesson for offline/demo play, checked against
  this seed by a test so the two can't drift.
- Multi-child summary/aggregation for the parent dashboard (the app can now
  select a child; XP, coins, streak and journey remain scoped per child).
- Profile deletion and the production `primary` cutover/cleanup; local migration rehearsal is in ADR 0024.
- Account deletion worker: implemented locally (ADR 0023); the scheduled
  deploy, D07 retention and restore reapplication remain open.
- Achievement and weekly-report notification jobs (sender infra is in place).
- The legal review flagged in §19: this spec is engineering, not legal advice.
