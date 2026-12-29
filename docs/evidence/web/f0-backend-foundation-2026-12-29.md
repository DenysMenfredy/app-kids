# Evidência — F0 Backend web/PWA (CORS, Hosting local e CI web)

- Data: 2026-12-29
- Base: `main` em `21cda93` (ADR 0029 / plano web-PWA mesclado em #30)
- Branch: `feat/web-pwa-backend-foundation`
- Escopo: backend/infra local apenas; sem billing, console, segredos, deploy,
  domínio, Stripe/cobrança ou alterações em `lele/lib`.
- Ambiente local: Linux, Node 26.13.1 (CI usa Node 22 via `.nvmrc`), Java 25,
  Flutter 3.47.4, projeto descartável `demo-letrando` (emulador).

## 1. CORS allowlist das callables

Implementação: `callableOptions()` em `backend/functions/src/lib/guards.ts` e
parâmetro `WEB_ALLOWED_ORIGINS` declarado em `backend/functions/src/config.ts`.
Todas as 19 callables (18 arquivos) usam o helper; `enforceAppCheck`,
`requireAuth`/`requireRole` foram preservados. O helper rejeita `*`, origens
malformadas, caminho/credenciais e exige `https` fora do emulador; adiciona
`http://localhost:5000` e `http://127.0.0.1:5000` somente com
`FUNCTIONS_EMULATOR=true`.

Comando (em `backend/functions`):

```sh
npm test
```

Resultado local:

```text
ℹ tests 161
ℹ suites 46
ℹ pass 161
ℹ fail 0
ℹ cancelled 0
ℹ skipped 0
ℹ duration_ms 240.941819
```

Novos testes em `src/lib/guards.test.ts` (10 testes; baseline era 151 testes):
lista exata com normalização/dedup, rejeição de curinga/config inválida,
`https` obrigatório fora do emulador, origens locais só com
`FUNCTIONS_EMULATOR=true`, `callableOptions()` não permite sobrescrever CORS nem
App Check, preflight HTTP com origem permitida recebe
`Access-Control-Allow-Origin` e origem negada não recebe, POST sem App Check
continua `401` (App Check ativo), preflight local permitido apenas no emulador,
e varredura garante que toda callable usa `callableOptions()` e exige
`requireAuth`/`requireRole`.

`npm run inventory:mvp` também passou: 19 callables, 2 jobs agendados por
ambiente, 2 triggers Firestore e 1 trigger Auth (inalterados).

Emulador de Functions (`--only functions --project demo-letrando`) carregou
todas as definições sem prompt de parâmetro (`Loaded functions definitions from
source...` / `All emulators ready!`) usando `WEB_ALLOWED_ORIGINS` fake de
`.env.demo-letrando`.

## 2. Security Rules

Comando (em `backend/test/rules`):

```sh
npm test
```

Resultado local:

```text
ℹ tests 51
ℹ suites 17
ℹ pass 51
ℹ fail 0
ℹ duration_ms 5265.197698
✔  Script exited successfully (code 0)
```

Nenhuma Rule foi alterada.

## 3. Build web e checagens estáticas (job `Flutter web`)

Comando local (em `lele`, Flutter 3.47.4):

```sh
flutter pub get
flutter build web --profile --no-wasm-dry-run \
  --dart-define=USE_FIREBASE=true --dart-define=USE_EMULATOR=true
```

Resultado: `✓ Built build/web` (20,6s). O build é artefato local ignorado pelo
git; esta evidência não fixa o shell template do `main` como entrega PWA
(o shell/manifest/SW customizado é do Mobile).

Checagem estática (comando do CI, executado a partir de `lele`):

```sh
node ../backend/scripts/verify_web_build.mjs build/web
```

Resultado local (`ok: true`):

```json
{
  "ok": true,
  "essential": {
    "index.html": 1496,
    "flutter_bootstrap.js": 13091,
    "main.dart.js": 12061846,
    "favicon.png": 7507
  },
  "manifest": {
    "href": "manifest.json",
    "name": "lele",
    "display": "standalone",
    "icons": 4
  },
  "serviceWorker": {
    "file": "flutter_service_worker.js",
    "bytes": 784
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
    "cacheImmutableAssets": true
  }
}
```

O script valida arquivos essenciais, referência ao manifest/bootstrap no
`index.html`, JSON e ícones do manifest (incluindo tamanho real dos PNGs 192/512
e maskable), existência de service worker, bloco `hosting`/rewrite SPA,
headers de segurança/CSP e cache. Aceita `manifest.json`/`manifest.webmanifest`
e `sw.js`/`flutter_service_worker.js`/`service_worker.js` para integrar com o
shell customizado do Mobile sem conflito.

## 4. Preview local do Firebase Hosting (emulador, sem deploy)

`backend/firebase.json` aponta `hosting.public` para `../lele/build/web`, com
rewrite SPA para `/index.html`, headers de cache/segurança e CSP inicial
compatível com Firebase JS SDK/reCAPTCHA (sem `unsafe-eval`, sem curinga em
`script-src`, `frame-ancestors 'none'`, `object-src 'none'`).

Comando (em `backend`, sem credenciais; projeto descartável):

```sh
./test/rules/node_modules/.bin/firebase emulators:start \
  --only hosting --project demo-letrando
```

Servidor: `http://127.0.0.1:5000`. Verificação com `curl` (29/12/2026):

| Rota | Status/tipo | Cache-Control | Headers de segurança |
| --- | --- | --- | --- |
| `/` | 200 text/html | `no-cache, no-store, must-revalidate` | CSP + HSTS + nosniff + Referrer + Permissions + XFO + COOP |
| `/index.html` | 200 text/html | `no-cache, no-store, must-revalidate` | idem |
| `/rota/spa/exemplo` | 200 text/html (rewrite SPA) | `no-cache, no-store, must-revalidate` | idem |
| `/manifest.json` | 200 application/json | `no-cache, no-store, must-revalidate` | idem |
| `/flutter_service_worker.js` | 200 application/javascript | `no-cache, no-store, must-revalidate` | idem |
| `/version.json` | 200 application/json | `no-cache, no-store, must-revalidate` | idem |
| `/flutter_bootstrap.js` | 200 application/javascript | `no-cache, no-store, must-revalidate` | idem |
| `/main.dart.js` | 200 application/javascript | `no-cache, no-store, must-revalidate` | idem |
| `/assets/FontManifest.json` | 200 application/json | `public, max-age=31536000, immutable` | idem |
| `/canvaskit/canvaskit.js` | 200 application/javascript | `public, max-age=31536000, immutable` | idem |
| `/icons/Icon-192.png` | 200 image/png | `public, max-age=31536000, immutable` | idem |

Também conferido que `/` e `/index.html` devolvem o mesmo corpo (`cmp` OK) e
que `/rota/spa/exemplo` devolve o `index.html` de teste (título `lele` do build
demo/emulador). O emulador foi encerrado após a verificação.

## 5. Runbook e limite desta evidência

- `backend/docs/web-hosting-runbook.md` documenta preview local, CORS por
  ambiente e o plano de deploy F1 **pausado** (nenhuma alteração foi feita em
  `deploy-backend.yml`, que segue sem alvo `hosting`).
- `backend/docs/deploy-dev-runbook.md` documenta `WEB_ALLOWED_ORIGINS` sem
  valores secretos.
- Não executado (fora do escopo F0): deploy, console, billing/Blaze, domínio,
  Web Apps/App Check reCAPTCHA real, Stripe, fluxo E2E completo em Chrome,
  publicação PWA. Sem PII, UIDs, tokens ou valores secretos nesta evidência.
- Nota de integração Mobile: a CSP inicial não permite scripts inline; o shell
  customizado deve manter scripts externos (ou a CSP deve ser revisada junto).
  O CI aceita manifest/SW nos nomes citados acima.
