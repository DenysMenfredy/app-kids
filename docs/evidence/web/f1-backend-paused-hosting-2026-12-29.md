# Evidência — F1 backend web/PWA (Hosting pausado, cache e config pública)

- Data: 2026-12-29
- Base: `origin/main` em `381f833` (PR #65)
- Branch: `feat/web-f1-backend-paused`
- Escopo: backend/infra local apenas. Sem console, Web Apps, App Check,
  Auth domains, hosting deploy, billing ou alteração de produção. Nenhum
  workflow foi executado; sem PII, tokens ou segredos.

## 1. Workflow de deploy de Hosting pausado

Arquivo novo: `.github/workflows/deploy-hosting.yml`.

- Gatilho apenas `workflow_dispatch` (sem `push`), input choice
  `environment: [dev, staging, production]`.
- `concurrency` `deploy-hosting-${{ inputs.environment }}` com
  `cancel-in-progress: false`; permissões `contents: read` e `id-token: write`;
  job em GitHub Environment (`environment: ${{ inputs.environment }}`) com
  OIDC/WIF (`google-github-actions/auth@v3`).
- Primeiro passo: gate explícito
  `if [ "$HOSTING_DEPLOY_ENABLED" != "true" ]` usando
  `vars.HOSTING_DEPLOY_ENABLED` do Environment. Falha com mensagem clara
  antes de checkout, credenciais, build ou deploy. A variável não foi criada
  em nenhum Environment; só deve ser criada após autorização do founder.
- Valida `GCP_WORKLOAD_IDENTITY_PROVIDER` e `GCP_DEPLOY_SERVICE_ACCOUNT`.
- Flutter fixado em `3.47.4`; valida a config pública com
  `dart tool/verify_firebase_config.dart --config=config/firebase.<env>.json
  --platform=web --environment=<env>` (`--release` em staging/production);
  build `flutter build web` com `--profile` em dev e `--release` em
  staging/production, `--no-web-resources-cdn --no-wasm-dry-run
  --dart-define-from-file=config/firebase.<env>.json`; executa
  `web_build_version.mjs`, `verify_web_build.mjs` e `audit_web_shell.dart`.
- Deploy somente `hosting` com `npx --yes firebase-tools@13.35.1 deploy
  --only hosting --project "$FIREBASE_PROJECT" --non-interactive`.
- `deploy-backend.yml` não foi alterado (`git diff origin/main -- .github/workflows/deploy-backend.yml` vazio).
- Validação local: `npx --yes js-yaml .github/workflows/deploy-hosting.yml` e
  `npx --yes js-yaml .github/workflows/ci.yml` retornaram `YAML OK (js-yaml)`.

## 2. Cache, CSP e preview do Hosting

`backend/firebase.json`:

- `Cache-Control: no-cache, no-store, must-revalidate` global (`**`) e
  explícito para `index.html`, `manifest.json`/`manifest.webmanifest`,
  `sw.js`/`flutter_service_worker.js`, `version.json`,
  `flutter_bootstrap.js` e `main.dart.js` (este adicionado à lista).
- Removido o bloco `public, max-age=31536000, immutable` de
  `/@(assets|canvaskit|icons)/**`; esses caminhos não têm hash no nome e agora
  revalidam com `no-cache` (o service worker versionado cuida do offline).
- CSP e demais headers de segurança permaneceram inalterados (hashes
  FlutterFire, `'wasm-unsafe-eval'`, `fonts.gstatic.com`, sem
  `'unsafe-inline'`/`'unsafe-eval'`/curinga em `script-src`).

`backend/scripts/verify_web_build.mjs` atualizado para exigir `no-cache` em
todos os arquivos acima e para falhar se houver `immutable` ou `max-age`
positivo em qualquer `Cache-Control` (arquivos sem hash). Saída do verify
local (`ok: true`):

```json
{
  "ok": true,
  "essential": {
    "index.html": 1554,
    "flutter_bootstrap.js": 13173,
    "main.dart.js": 12109191,
    "favicon.png": 7507
  },
  "manifest": {
    "href": "manifest.json",
    "name": "Lelê — Aprender a ler brincando",
    "display": "standalone",
    "icons": 4
  },
  "serviceWorker": {
    "file": "sw.js",
    "bytes": 7004,
    "version": "lele-web-7b7663012b54a12e"
  },
  "hosting": {
    "rewrites": 1,
    "securityHeaders": [
      "Content-Security-Policy",
      "Strict-Transport-Security",
      "X-Content-Type-Options",
      "Referrer-Policy",
      "Permissions-Policy",
      "X-Frame-Options"
    ],
    "cacheNoCache": true,
    "cacheImmutableAssets": false,
    "cacheUnversionedNoCache": true
  }
}
```

Build web local reproduzível (Flutter 3.47.4):

```sh
flutter build web --profile --no-web-resources-cdn --no-wasm-dry-run \
  --dart-define=USE_FIREBASE=true --dart-define=USE_EMULATOR=true
node ../backend/scripts/web_build_version.mjs build/web
node ../backend/scripts/verify_web_build.mjs build/web
dart tool/audit_web_shell.dart --source=web --build=build/web
```

Resultado: `✓ Built build/web`; `SW_VERSION=lele-web-7b7663012b54a12e`;
verify `ok: true`; `Web shell audit OK: manifest, index, service worker and
offline fallback (source + build/web)`.

Preview do Hosting emulator (projeto descartável `demo-letrando`, porta local
5007 porque a 5000 estava ocupada por outro processo; config temporária
removida depois). Headers observados via `curl -D -` em todos os caminhos
abaixo: `Cache-Control: no-cache, no-store, must-revalidate` (sem
`immutable`/`max-age` longo). Status 200:

| Rota | Content-Type |
| --- | --- |
| `/`, `/index.html`, `/rota/spa/exemplo` | `text/html; charset=utf-8` |
| `/manifest.json`, `/version.json`, `/assets/FontManifest.json` | `application/json; charset=utf-8` |
| `/sw.js`, `/flutter_bootstrap.js`, `/main.dart.js`, `/canvaskit/canvaskit.js` | `application/javascript; charset=utf-8` |
| `/icons/Icon-192.png` | `image/png` |

Smoke em Chrome headless contra o preview:

```json
{
  "ok": true,
  "url": "http://127.0.0.1:5007/",
  "title": "Lelê",
  "canvases": [[1280, 757]],
  "screenshot": "/tmp/opencode/letrando-web-f1-smoke.png",
  "screenshotBytes": 34139,
  "cspViolations": 0,
  "exceptions": 0,
  "consoleErrors": 0,
  "logErrors": 0
}
```

## 3. Configs públicas web fail-closed

Os três configs versionados continuam Android-only e foram rejeitados pelo
validador para web (saída esperada, exit 1):

```sh
dart tool/verify_firebase_config.dart --config=config/firebase.dev.json --platform=web --environment=dev
dart tool/verify_firebase_config.dart --config=config/firebase.staging.json --platform=web --environment=staging --release
dart tool/verify_firebase_config.dart --config=config/firebase.production.json --platform=web --environment=production --release
# Firebase build: FIREBASE_WEB_APP_ID ausente ou incompatível com plataforma/projeto.
```

Ferramenta nova `lele/tool/merge_web_firebase_config.mjs`:

- aceita somente JSON público com `FIREBASE_WEB_APP_ID`,
  `FIREBASE_WEB_API_KEY`, `FIREBASE_AUTH_DOMAIN`,
  `APP_CHECK_RECAPTCHA_SITE_KEY` e opcional `GOOGLE_WEB_CLIENT_ID`;
- valida ambiente/projeto/project number, formatos, domínio padrão
  `*.firebaseapp.com`, sender do App ID/OAuth, rejeita campos desconhecidos,
  chave privada/segredo, placeholder e divergência de `GOOGLE_WEB_CLIENT_ID`;
- dry-run por padrão; `--apply` grava atomicamente preservando todos os campos
  Android; `--replace-web` só substitui campos web existentes de forma
  deliberada; `--verify` roda o validador Dart antes de gravar; nunca imprime
  valores;
- `lele/tool/merge_web_firebase_config.test.mjs`: **7/7** passando, incluindo
  dry-run/apply/CLI idempotente, rejeição de segredos/placeholders e checagem
  de que os 3 configs reais seguem sem campos web;
- teste manual com config temporária staging + `--apply --verify`:
  `Firebase config validada: staging / web.` e campos web/Android preservados;
  nenhum config real foi alterado.
- Comando de validação do schema: `node --test tool/merge_web_firebase_config.test.mjs`.

## 4. CORS/allowlist

Nenhuma alteração em `backend/functions` foi necessária. `npm ci && npm test`
em `backend/functions`: **162/162** testes passando, incluindo
`parseWebAllowedOrigins` (origens exatas, sem curinga, https fora do emulador,
origem local só em emulador) e preflight HTTP com origem permitida (204 +
`Access-Control-Allow-Origin`) e negada (sem header), além de POST sem App
Check continuar 401. Documentação atualizada em
`backend/docs/web-hosting-runbook.md` e `backend/docs/deploy-dev-runbook.md`
com os valores públicos por ambiente: dev/staging configurados em
`FUNCTIONS_ENV`; produção pendente (`FUNCTIONS_ENV` ausente, aguardando
domínio/origens aprovados).

## 5. Testes adicionais e CI

- `node --test backend/scripts/web_build_version.test.mjs`: **3/3** passando.
- CI web (`.github/workflows/ci.yml`): passa a rodar também
  `node --test tool/merge_web_firebase_config.test.mjs` no job `Flutter web`.
- Documentação atualizada: `backend/docs/web-hosting-runbook.md` (workflow
  pausado, gate, cache novo, config merge, CORS por ambiente, rollback e
  pendências de autorização), `backend/docs/deploy-dev-runbook.md` e
  `lele/config/README.md`.

## 6. Pendências (fora deste escopo, dependem de autorização)

- Criar `HOSTING_DEPLOY_ENABLED=true` nos GitHub Environments somente após
  autorização explícita do founder; hoje inexistente.
- Autorizar console: registrar Web Apps nos 3 projetos, configurar App Check
  web/reCAPTCHA, Auth domains e Google Sign-In web; exportar JSONs públicos e
  aplicar com a ferramenta.
- Produção: `FUNCTIONS_ENV`/`WEB_ALLOWED_ORIGINS` pendentes; domínio/D07/
  Jurídico/ECA Digital pendentes.
- Validar build real com configs web reais, deploy manual de Hosting e
  smoke/alertas em staging; nada disso foi executado.

Nenhum deploy, workflow_dispatch, console, billing ou segredo foi tocado.
