# Deploy the backend to letrando-dev-app

This is the runbook for the first real backend deploy (G1) and the repeatable
dev path afterwards. It covers Cloud Functions, Firestore rules and indexes,
Storage rules, the curriculum seed, App Check and the synthetic-account smoke
check. Production is out of scope: it is never seeded by this workflow and its
payment credentials/data must not be used during development.

> Atualização 19/12/2026: os projetos ativos na conta corporativa são
> `letrando-dev-app`, `letrando-staging-app` e `letrando-production`. Os
> antigos `letrando-dev`/`letrando-staging` (conta pessoal) ficaram históricos.
> Os comandos abaixo já usam os IDs novos; billing/Blaze ainda não foi vinculado
> nesta data. Bootstrap completo: `Shared/plans/cto-cloud-bootstrap-runbook-2026-12-19.md`.
> Revisão T20 (19/12/2026): o workflow valida o inventário de funções antes do
> deploy; são **2 jobs agendados por ambiente** (`sendDailyReminders` e
> `processAccountDeletions`), e o inventário offline (`npm run inventory:mvp`)
> falha se essa contagem mudar. Backup, restore isolado, alertas e o que ainda
> depende de credenciais estão em `backup-restore-alerts-runbook.md`. Nenhum
> deploy, billing ou console foi executado por essa revisão.

The deploy workflow is manual (`workflow_dispatch`), uses GitHub Environments
for approval, and authenticates to GCP with Workload Identity Federation. No
service-account JSON key is stored in GitHub or in the repository.

## What the workflow does

1. Builds and tests `backend/functions`, runs the offline functions/jobs
   inventory (asserts 2 scheduled jobs per environment), then runs the Security
   Rules tests.
2. Fails early if the selected GitHub Environment has no
   `GCP_WORKLOAD_IDENTITY_PROVIDER` or `GCP_DEPLOY_SERVICE_ACCOUNT`.
3. Deploys `firestore:rules`, `firestore:indexes`, `storage` and `functions`
   to the selected project (`letrando-dev-app`, `letrando-staging-app` or
   `letrando-production`).
4. Seeds `backend/seed/` for dev and staging. The seed uses stable document
   IDs and merge/overwrite writes, so re-running it converges to the same
   content; production is rejected by the script and skipped by the workflow.
5. Runs `npm run smoke:dev` after the dev deploy and uploads its JSON evidence
   as the `dev-smoke-evidence` artifact.

## One-time owner setup

The order matters: billing and the project services are prerequisites for
Functions v2 and Cloud Build, and the GitHub Environment cannot usefully exist
before the Workload Identity provider does.

### 1. Billing, project services and data stores

Cloud Functions v2, Cloud Build, Artifact Registry and Cloud Run require the
Blaze plan. Firestore/Storage need their APIs enabled and their default
resources created before the first rules deploy.

```sh
# Owner account with Billing Account Administrator on the target account.
gcloud billing projects link letrando-dev-app --billing-account=<BILLING_ACCOUNT_ID>
```

Then, in the Firebase console for `letrando-dev-app`:

- **Firestore Database** → Create database → Native mode →
  `southamerica-east1`.
- **Storage** → Get started → default bucket
  `letrando-dev-app.firebasestorage.app`.
- Confirm **Cloud Functions**, **Cloud Build**, **Artifact Registry**,
  **Cloud Run** and **Firestore** APIs are enabled (the first deploy enables
  some of them, but a billing-disabled project fails before that).

### 2. Workload Identity Federation for GitHub Actions

Run once with an owner account. Replace the project number only if the
project changes (the repo records `221951847612` for `letrando-dev-app`).

```sh
PROJECT=letrando-dev-app
PROJECT_NUMBER=221951847612
REPO=DenysMenfredy/app-kids
SA=deploy-backend-dev@${PROJECT}.iam.gserviceaccount.com

gcloud iam workload-identity-pools create github \
  --project="$PROJECT" --location=global --display-name="GitHub Actions"

gcloud iam workload-identity-pools providers create-oidc github \
  --project="$PROJECT" --location=global --workload-identity-pool=github \
  --display-name="$REPO" \
  --attribute-mapping="google.subject=assertion.sub,attribute.repository=assertion.repository" \
  --attribute-condition="assertion.repository=='$REPO'" \
  --issuer-uri="https://token.actions.githubusercontent.com"

gcloud iam service-accounts create deploy-backend-dev \
  --project="$PROJECT" --display-name="Backend deploy (dev)"

# Broad for a dev deploy identity; tighten after the first green run.
for role in \
  roles/firebase.admin \
  roles/cloudfunctions.admin \
  roles/run.admin \
  roles/artifactregistry.writer \
  roles/cloudbuild.builds.editor \
  roles/storage.admin \
  roles/datastore.user \
  roles/iam.serviceAccountUser \
  roles/serviceusage.serviceUsageConsumer \
  roles/firebaseappcheck.admin
do
  gcloud projects add-iam-policy-binding "$PROJECT" \
    --member="serviceAccount:$SA" --role="$role" --quiet
done

gcloud iam service-accounts add-iam-policy-binding "$SA" \
  --project="$PROJECT" --role="roles/iam.workloadIdentityUser" \
  --member="principalSet://iam.googleapis.com/projects/${PROJECT_NUMBER}/locations/global/workloadIdentityPools/github/attribute.repository/${REPO}"
```

The provider resource to store in GitHub is:

```
projects/221951847612/locations/global/workloadIdentityPools/github/providers/github
```

The first Functions deploy also needs three bindings for Google-managed
accounts. The deploy account cannot grant them (it has no permission to change
the project IAM policy, on purpose), so the owner does it once:

```sh
gcloud beta services identity create --service=pubsub.googleapis.com --project="$PROJECT"
gcloud projects add-iam-policy-binding "$PROJECT" --condition=None \
  --member="serviceAccount:service-${PROJECT_NUMBER}@gcp-sa-pubsub.iam.gserviceaccount.com" \
  --role=roles/iam.serviceAccountTokenCreator
for role in roles/run.invoker roles/eventarc.eventReceiver; do
  gcloud projects add-iam-policy-binding "$PROJECT" --condition=None \
    --member="serviceAccount:${PROJECT_NUMBER}-compute@developer.gserviceaccount.com" \
    --role="$role"
done
```

`stripeWebhook` and the checkout callables bind two secrets, which must exist
in Secret Manager before the deploy. While payments are disabled in dev they
hold fake values. The webhook secret must be **random**, never a guessable
placeholder: whoever knows it can forge a signed payment event.

```sh
printf 'sk_test_placeholder_payments_disabled' | \
  gcloud secrets create STRIPE_SECRET_KEY --project="$PROJECT" --data-file=-
printf 'whsec_%s' "$(openssl rand -hex 32)" | \
  gcloud secrets create STRIPE_WEBHOOK_SECRET --project="$PROJECT" --data-file=-
```

For the first deploy, pre-create the Docker repository used by Cloud Functions
builds so the 1st gen function does not race the auto-created repository, and
create/allow the Eventarc service agent before deploying Eventarc triggers:

```sh
gcloud artifacts repositories create gcf-artifacts \
  --project="$PROJECT" --location=southamerica-east1 \
  --repository-format=docker --description="Cloud Functions artifacts"
gcloud beta services identity create --service=eventarc.googleapis.com --project="$PROJECT"
```

Cloud Run's default **Total CPU allocation** quota is 20 vCPU per project per
region. The backend has 25 second-generation functions and `index.ts` sets
`cpu: 0.5` for each (12.5 vCPU total); do not raise it back to 1 vCPU without a
quota increase or removing functions, otherwise the first deploy fails with
`Quota exceeded for total allowable CPU per project per region`.

### 3. GitHub Environment

The three Environments exist (created 2026-12-29), each with the repository
owner as required reviewer. The owner may approve their own run, because there
is no second GitHub identity yet.

| Environment | Can deploy from | Admin bypass of the approval |
| --- | --- | --- |
| `dev` | any branch | allowed |
| `staging` | `main` | blocked |
| `production` | `main` and `v*` tags | blocked |

`dev` and `staging` were configured on 2026-12-29; `production` holds no
variables or secrets yet. The ones of `dev` (use the matching project IDs,
URLs, origins and `price_<env>_disabled` values for `staging`):

```sh
gh variable set GCP_WORKLOAD_IDENTITY_PROVIDER --env dev \
  --body "projects/221951847612/locations/global/workloadIdentityPools/github/providers/github"
gh variable set GCP_DEPLOY_SERVICE_ACCOUNT --env dev \
  --body "deploy-backend-dev@letrando-dev-app.iam.gserviceaccount.com"

# Non-secret Functions params (functions/src/config.ts). The workflow writes them
# to functions/.env.<project-id> and refuses Stripe secrets here.
gh variable set FUNCTIONS_ENV --env dev --body 'STRIPE_PRICE_FOUNDER_MONTHLY=price_dev_disabled
STRIPE_PRICE_FOUNDER_QUARTERLY=price_dev_disabled
STRIPE_PRICE_FOUNDER_ANNUAL=price_dev_disabled
CHECKOUT_RETURN_URL=https://letrando-dev-app.web.app/checkout
STRIPE_WEB_CHECKOUT_APP_ID=disabled
WEB_ALLOWED_ORIGINS=https://letrando-dev-app.web.app,https://letrando-dev-app.firebaseapp.com'

# Paste the debug token from step 4; never commit it.
gh secret set DEV_APP_CHECK_DEBUG_TOKEN --env dev
```

The approval is a human decision on every run. The workflow does not
auto-approve, merge or promote to production.

### 4. App Check for the dev app

App Check is enforced by every deployed callable (`enforceAppCheck`). A
missing or invalid token returns `401 UNAUTHENTICATED`, which can look like an
Auth problem. The Android dev app is
`1:221951847612:android:8f09e1997731c23be174b9`. The iOS app remains registered
in Firebase but is deferred by ADR 0019; do not configure App Attest for the MVP.

1. **Register providers** in **App Check → Apps**:
   - Android `Lele Dev Android`: Play Integrity.
2. **Register a debug token** for the Android app. Run a debug build with the
   dev config and read the token from logcat:
   ```sh
   flutter run --dart-define=USE_FIREBASE=true --dart-define=APP_ENV=dev
   adb logcat | grep -i "App Check"
   ```
   The line contains `FirebaseAppCheck debug token: <uuid>`. Register that UUID
   under **App Check → Apps → Lele Dev Android → Manage debug tokens**. The
   same value goes into the `DEV_APP_CHECK_DEBUG_TOKEN` GitHub secret.
   Debug tokens are for debug builds only; never ship one in a release.
3. **Verify the console state** with the owner account:
   ```sh
   ACCESS_TOKEN="$(gcloud auth print-access-token)"
   curl -sS -H "Authorization: Bearer $ACCESS_TOKEN" \
     "https://firebaseappcheck.googleapis.com/v1/projects/letrando-dev-app/apps/1:221951847612:android:8f09e1997731c23be174b9/appCheckConfig"
   ```
   A configured provider returns its config; a 404 means no provider is
   registered yet. Play Integrity also needs the Android app linked in Play
   Console (internal testing track is enough for the first check).
4. **Release attestation is separate**: a green dev deploy with a debug token
   does not prove Play Integrity on a release build. Install a release build on
   a physical device and confirm token exchange in App Check metrics before
   marking the Android MVP acceptance criterion complete. iOS stays deferred by
   ADR 0019.

## CORS allowlist for web callables

Every callable uses the shared `callableOptions()` helper from
`functions/src/lib/guards.ts`, which keeps `enforceAppCheck` on and configures
CORS from the `WEB_ALLOWED_ORIGINS` parameter. The value is public
configuration, never a secret: comma-separated exact origins for the selected
Firebase project, for example:

```text
https://letrando-dev-app.web.app,https://letrando-dev-app.firebaseapp.com
```

Set it per environment in the Firebase Functions parameter config (for example
`backend/functions/.env.<project-id>`; files matching `.env.*` stay
gitignored, except the committed fake `.env.demo-letrando`) and in the GitHub
Environment's `FUNCTIONS_ENV` variable. Current public values:

| Environment | `WEB_ALLOWED_ORIGINS` | Status |
| --- | --- | --- |
| dev | `https://letrando-dev-app.web.app,https://letrando-dev-app.firebaseapp.com` | configured in GitHub Environment `dev` |
| staging | `https://letrando-staging-app.web.app,https://letrando-staging-app.firebaseapp.com` | configured in GitHub Environment `staging` |
| production | pending approved public domain/origins | `FUNCTIONS_ENV` not set yet |

Do not reuse a dev/staging origin in production; origins are public
configuration, but keep project-specific env files out of git and never put
secrets in source, chat or PRs. Rules enforced by the helper and tests:

- no wildcard (`*`) entries anywhere;
- exact origins only (scheme, host and optional port), with `https` required
  outside the Functions emulator;
- `http://localhost:5000` and `http://127.0.0.1:5000` are added only when
  `FUNCTIONS_EMULATOR=true` (local Hosting preview);
- empty/unset `WEB_ALLOWED_ORIGINS` denies browser origins but does not affect
  native mobile clients, which do not rely on browser CORS;
- `enforceAppCheck` and `requireAuth`/`requireRole` remain mandatory in every
  callable and cannot be overridden by individual callables.

New environments must carry their own value before web calls are expected to
work. Do not set or deploy this to production in F0; see
`web-hosting-runbook.md` for the paused F1 Hosting plan. This workflow does not
deploy Hosting: `.github/workflows/deploy-hosting.yml` is a separate manual
workflow gated by `HOSTING_DEPLOY_ENABLED=true` per GitHub Environment (not
created yet) and remains paused until founder authorization. Local preview and
validation commands are in that same runbook.

## Running the deploy

```sh
gh workflow run deploy-backend.yml -f environment=dev
gh run list --workflow=deploy-backend.yml --limit 1
gh run watch <RUN_ID>
```

Expected evidence: a green run, the deploy log ending with the Functions,
rules, indexes and Storage deploy summaries, the seed summary, and a
`dev-smoke-evidence` artifact whose `status` is `passed`.

To re-run only the deployed dev smoke without deploying or seeding, dispatch
the manual smoke workflow (same `dev` Environment secret and artifact):

```sh
gh workflow run smoke-dev.yml
gh run list --workflow=smoke-dev.yml --limit 1
gh run watch <RUN_ID>
```

Local fallback (owner Firebase CLI login; do not use production creds):

```sh
cd backend
npx --yes firebase-tools@13 deploy \
  --only firestore:rules,firestore:indexes,storage,functions \
  --project letrando-dev-app --non-interactive

cd functions
npm run build
npm run seed -- --project letrando-dev-app
APP_CHECK_DEBUG_TOKEN=... npm run smoke:dev -- \
  --project letrando-dev-app --evidence /tmp/dev-smoke.json
```

The smoke script creates `smoke+<random>@example.test`, verifies the Auth
bootstrap, exchanges the App Check debug token, verifies that child creation is
blocked before consent, records consent twice (idempotency), creates one child
profile twice with the same `requestId`, checks that a request without App Check
is rejected, and removes the synthetic account and every document under it. It
refuses anything except `letrando-dev-app` and `letrando-staging-app`, and its JSON
evidence contains no email, UID or token.

## Backup, restore and alerts before real use

Follow `backup-restore-alerts-runbook.md` (T20). Local emulator rehearsal and
alert-catalog validation are done; cloud backup/export, isolated restore drill,
alert delivery proof, D07 retention and budget alerts still require owner
credentials/decisions and are not claimed by this runbook.

## Evidence to attach to the G1 record

- Workflow run URL and the green check names.
- Seed output (collection/file counts) and the `dev-smoke-evidence` artifact
  with `status: "passed"`.
- App Check console/metrics showing the dev Android app and an accepted debug
  token exchange; no screenshots with personal data.
- Confirmation that no production project, payment credential or real child
  data was used.

## Rollback

Rollback is a redeploy of the last green commit, not a data deletion.

1. Find the last green `main` commit and create a clean worktree from it.
2. Redeploy the affected surface with the same command:
   ```sh
   cd backend
   npx --yes firebase-tools@13 deploy \
     --only firestore:rules,firestore:indexes,storage,functions \
     --project letrando-dev-app --non-interactive
   ```
3. Rules/indexes: restoring the previous `firestore.rules` /
   `firestore.indexes.json` and redeploying reverts the configuration. Removing
   an index does not delete documents, but can break queries until the
   previous index is restored.
4. Functions: Firebase keeps the previous revisions; redeploying the previous
   commit moves traffic back. There is no per-function version selector in
   this workflow, so keep the commit SHA in the G1 record.
5. Seed: it is additive/overwriting, not deleting. Re-run the seed from the
   previous commit to restore content; never delete Firestore collections as a
   rollback.

If a rollback changes auth, payment, entitlement or child-data boundaries,
record it as an ADR in `backend/docs/adr/` before the next deploy.

## Readiness check — 2026-11-27

Observed with an owner Firebase token and the GitHub API before this PR:

| Item | State |
| --- | --- |
| `letrando-dev-app` billing | disabled (`billingEnabled: false`) |
| Firestore API / database | API disabled; no database |
| Cloud Functions API | disabled; no functions |
| Storage buckets | none |
| App Check API | enabled; no provider config, no debug tokens |
| Firebase apps | Android dev app registered; iOS deferred by ADR 0019 |
| GitHub Environments | `dev`, `staging` and `production` created with required reviewer |
| GitHub repo variables/secrets | none (`GCP_*` missing) |

So the first deploy cannot be green yet. The blocking owner action is to enable
Blaze billing and create the Firestore/Storage resources (step 1), then finish
steps 2–4. Until then this PR prepares the automation and the evidence path but
does not claim a deploy.

## Troubleshooting

| Symptom | Cause / action |
| --- | --- |
| `SERVICE_DISABLED` or billing error | Step 1 is incomplete; enable Blaze and the APIs. |
| `google-github-actions/auth` permission/attribute error | WIF provider, repository condition or `workloadIdentityUser` binding is wrong. |
| Callable returns `401 UNAUTHENTICATED` | App Check header missing, debug token not registered for this Android app, or token expired. |
| `createChildProfile` fails with `FAILED_PRECONDITION` | The synthetic user is not email-verified; the script sets it, so check for a stale token. |
| `Quota exceeded for total allowable CPU` | New projects have 20 vCPU per region and creating all functions at once exceeds it. The workflow retries up to 3 times; if it still fails, wait a few minutes and run it again. |
| `Permission denied while using the Eventarc Service Agent` or `gcf-artifacts not found` | First deploy only: Google is still creating the agent/repository. The retry covers it. |
| Seed stops with “Refusing to seed a production project” | Expected; production content goes through `manageContent`. |
| Smoke cleanup error | The script deletes Auth first, then `users/{uid}`; re-run it and inspect the Auth/Firestore records for the synthetic `@example.test` account only. |
