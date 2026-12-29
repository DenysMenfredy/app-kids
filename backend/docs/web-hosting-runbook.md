# Runbook — Web/PWA Hosting (F0 local, F1 pronto e pausado)

Este runbook cobre a fundação local de Hospedagem web/PWA do Letrando (F0) e
deixa o roteiro de deploy pronto para F1, **pausado**. Nada aqui deve ser
executado contra projetos reais, console, billing, domínio ou produção sem
autorização explícita do founder (ADR 0029 e `docs/planning/plano-web-pwa.md`).

## Estado F0 (local)

- `backend/firebase.json` ganhou o bloco `hosting`:
  - `public`: `../lele/build/web` (build do app Flutter em `lele/`);
  - rewrite SPA de todas as rotas para `/index.html`;
  - `Cache-Control: no-cache, no-store, must-revalidate` global (`**`) e
    explícito para HTML/SPA, `index.html`, `manifest.json`/`manifest.webmanifest`,
    `sw.js`/`flutter_service_worker.js`, `version.json`,
    `flutter_bootstrap.js` e `main.dart.js`;
  - `/assets/**`, `/canvaskit/**` e `/icons/**` não têm hash no nome do
    arquivo; por isso também usam `no-cache`/revalidação, sem `immutable` nem
    `max-age` longo, para não deixar visitantes presos a arquivos obsoletos
    após um deploy. O cache offline explícito fica a cargo do service worker
    versionado (`sw.js`);
  - headers de segurança: CSP inicial compatível com Firebase JS SDK
    (`www.gstatic.com`), reCAPTCHA/App Check (`www.google.com`,
    `www.recaptcha.net`), Google Identity e endpoints Firebase
    (`*.googleapis.com`, `*.cloudfunctions.net`, `*.run.app`); `frame-ancestors
    'none'`, `object-src 'none'`, `base-uri 'self'`, sem `'unsafe-eval'` nem
    `'unsafe-inline'` em `script-src`; HSTS, `X-Content-Type-Options`,
    `Referrer-Policy`, `Permissions-Policy`, `X-Frame-Options` e
    `Cross-Origin-Opener-Policy`.
  - CanvasKit usa WebAssembly, então `script-src` permite
    `'wasm-unsafe-eval'` (sem liberar `'unsafe-eval'`); as fontes de fallback do
    Flutter buscam `https://fonts.gstatic.com` via fetch, por isso a origem está
    em `connect-src` além de `font-src`.
  - O SDK web do FlutterFire injeta scripts inline de bootstrap para carregar
    cada módulo Firebase (`firebase_core`, `firestore`, `functions`,
    `app_check`, `auth`, `messaging`) a partir de `www.gstatic.com`. Para manter
    `'unsafe-inline'` fora da CSP, `script-src` traz os hashes SHA-256 exatos
    desses scripts (Firebase JS SDK 12.19.0). Ao atualizar a versão do Firebase
    JS SDK/FlutterFire ou adicionar um serviço Firebase web, atualize esses
    hashes; o smoke em Chrome do CI falha até a CSP ser ajustada.
  - A CSP inclui loopback (`http://localhost:*`, `http://127.0.0.1:*`) em
    `connect-src` apenas para o preview local com emuladores; revisar a CSP
    por ambiente em F1 antes de publicar.
- Emulador de Hosting configurado na porta `5000` (`emulators.hosting`).
- Nenhum site, domínio, Web App, chave ou configuração foi criado no console;
  nenhum deploy foi executado.
- O workflow `deploy-backend.yml` **não foi alterado** nesta fase: ele continua
  sem alvo `hosting` e sem disparo automático.

## F1 backend (29/12/2026) — workflow de Hosting pausado

- Novo workflow `.github/workflows/deploy-hosting.yml`, apenas
  `workflow_dispatch` (nunca push), inputs `dev`/`staging`/`production`, GitHub
  Environment com revisores, `concurrency` sem cancelar deploy em voo,
  permissões `contents: read` e `id-token: write` (OIDC/WIF, sem chave JSON).
- **Gate explícito:** o primeiro passo falha com mensagem clara se
  `vars.HOSTING_DEPLOY_ENABLED != 'true'` no GitHub Environment selecionado.
  A variável **não existe ainda** e só pode ser criada após autorização
  explícita do founder. Sem ela o job não chega a checkout, credenciais,
  build nem deploy.
- O workflow valida `GCP_WORKLOAD_IDENTITY_PROVIDER` e
  `GCP_DEPLOY_SERVICE_ACCOUNT` antes do checkout, roda
  `flutter pub get`, valida a config pública com
  `dart tool/verify_firebase_config.dart --config=config/firebase.<env>.json
  --platform=web --environment=<env>` (`--release` para staging/production),
  constrói com Flutter 3.47.4 (`--profile` em dev; `--release` em
  staging/production; `--no-web-resources-cdn --no-wasm-dry-run
  --dart-define-from-file=config/firebase.<env>.json`), executa
  `web_build_version.mjs`, `verify_web_build.mjs` e `audit_web_shell.dart`, e
  só então autentica via WIF e faz `firebase deploy --only hosting --project
  <projeto> --non-interactive` com `firebase-tools@13.35.1` pinado como no CI.
- O deploy usa o service account do Environment; ele precisa de permissão de
  Hosting (por exemplo o papel já previsto de deploy/Firebase Admin) antes de
  qualquer execução real. Nada foi executado nesta entrega.
- `deploy-backend.yml` permanece independente e sem `hosting`.

## Configs públicas web por ambiente (ferramenta local)

Os três `lele/config/firebase.{dev,staging,production}.json` continuam
Android-only e rejeitados pelo validador para `--platform=web` até o console
registrar os Web Apps (trabalho ainda não autorizado). Para preparar a
configuração quando isso for autorizado:

```sh
# a partir de lele/; JSON público com FIREBASE_WEB_APP_ID,
# FIREBASE_WEB_API_KEY, FIREBASE_AUTH_DOMAIN,
# APP_CHECK_RECAPTCHA_SITE_KEY (e opcional GOOGLE_WEB_CLIENT_ID)
node tool/merge_web_firebase_config.mjs \
  --environment=staging --input=/path/to/web-public.json --verify
node tool/merge_web_firebase_config.mjs \
  --environment=staging --input=/path/to/web-public.json --apply --verify
```

A ferramenta valida ambiente/projeto/project number, formato dos campos,
rejeita placeholder, chave privada/segredo e campos desconhecidos, preserva
todos os campos Android existentes, é dry-run por padrão e não imprime
valores. `--replace-web` só troca campos web já existentes de forma
deliberada; `GOOGLE_WEB_CLIENT_ID` divergente nunca é sobrescrito. Os testes
em `lele/tool/merge_web_firebase_config.test.mjs` também garantem que os três
configs versionados sigam sem campos web.

### Preview local (sem cloud)

1. Gere o build web de demonstração/emulador (use o Flutter 3.47.4 do repo):

   ```sh
   cd lele
   flutter build web --profile --no-wasm-dry-run \
     --dart-define=USE_FIREBASE=true --dart-define=USE_EMULATOR=true
   # Obrigatório após todo build: versiona o service worker pelo conteúdo.
   # Sem isso, quem já usa a PWA continua na versão antiga.
   node ../backend/scripts/web_build_version.mjs build/web
   ```

2. Suba o emulador de Hosting no projeto descartável `demo-letrando`:

   ```sh
   cd ../backend
   ./test/rules/node_modules/.bin/firebase emulators:start \
     --only hosting --project demo-letrando
   # alternativa: npx --yes firebase-tools@13 emulators:start --only hosting --project demo-letrando
   ```

3. Confira rewrite SPA, cache e headers:

   ```sh
   curl -sS -D - -o /dev/null http://127.0.0.1:5000/
   curl -sS -D - -o /dev/null http://127.0.0.1:5000/qualquer/rota
   curl -sS -D - -o /dev/null http://127.0.0.1:5000/manifest.json
   curl -sS -D - -o /dev/null http://127.0.0.1:5000/flutter_service_worker.js
   curl -sS -D - -o /dev/null http://127.0.0.1:5000/assets/FontManifest.json
   ```

   Esperado: `/` e rotas do SPA devolvem `200 text/html` (conteúdo do
   `index.html`) com `Cache-Control: no-cache, no-store, must-revalidate` e os
   headers de segurança; `/assets/**`, `/canvaskit/**` e `/icons/**` também
   devolvem `Cache-Control: no-cache, no-store, must-revalidate` (sem
   `immutable`/`max-age` longo).

4. Checagens estáticas do build/manifest/SW/headers (usadas no CI):

   ```sh
   # da raiz do repositório
   node backend/scripts/verify_web_build.mjs lele/build/web
   ```

   O script aceita manifest `manifest.json` ou `manifest.webmanifest` e
   service worker `sw.js`, `flutter_service_worker.js` ou `service_worker.js`,
   para não conflitar com a entrega de shell/PWA do Mobile. Ele exige
   `'wasm-unsafe-eval'` e `https://fonts.gstatic.com` em `connect-src`, e proíbe
   `'unsafe-eval'`, `'unsafe-inline'` e curinga em `script-src`.

5. Smoke em Chrome headless contra o preview (o mesmo usado no job `Flutter web`
   do CI). Requer Chrome/Chromium e Node 22+; valida que o CanvasKit/Flutter
   realmente inicializam (canvas renderizado e screenshot não branco), sem
   violações de CSP nem erros de console/exceções:

   ```sh
   # com o Hosting emulator já rodando em outro terminal
   node backend/scripts/smoke_web_preview.mjs \
     http://127.0.0.1:5000/ /tmp/letrando-web-smoke.png
   ```

   Ou de forma autocontida (sobe o emulador, roda o smoke e encerra):

   ```sh
   npx --yes firebase-tools@13.35.1 emulators:exec \
     --config backend/firebase.json --only hosting --project demo-letrando \
     "node backend/scripts/smoke_web_preview.mjs http://127.0.0.1:5000/ /tmp/letrando-web-smoke.png"
   ```

   Esperado: JSON com `ok: true`, `title: "Lelê"`, canvas com largura/altura
   positivas, screenshot acima de 10 KB e contadores de CSP/exceções/erros em
   zero. Um erro de CSP (por exemplo `WebAssembly.compileStreaming` ou
   `fonts.gstatic.com`) aparece no console e derruba o smoke com screenshot
   branco.

### CORS das callables no preview local

As callables usam `callableOptions()` (`functions/src/lib/guards.ts`) com a
allowlist lida de `WEB_ALLOWED_ORIGINS` (sem curinga; `https` obrigatório fora
do emulador). Quando `FUNCTIONS_EMULATOR=true`, as origens
`http://localhost:5000` e `http://127.0.0.1:5000` são adicionadas
automaticamente. O arquivo local `functions/.env.demo-letrando` já contém
valores falsos, incluindo:

```text
WEB_ALLOWED_ORIGINS=http://localhost:5000,http://127.0.0.1:5000
```

Origens públicas por ambiente (valor público em `FUNCTIONS_ENV` do GitHub
Environment):

| Ambiente | `WEB_ALLOWED_ORIGINS` | Estado em 29/12/2026 |
| --- | --- | --- |
| dev | `https://letrando-dev-app.web.app,https://letrando-dev-app.firebaseapp.com` | configurado no GitHub Environment `dev` |
| staging | `https://letrando-staging-app.web.app,https://letrando-staging-app.firebaseapp.com` | configurado no GitHub Environment `staging` |
| production | pendente (definir junto com o domínio aprovado) | `FUNCTIONS_ENV` ainda ausente; não reutilizar origens de dev/staging |

Os testes locais de `guards.test.ts` cobrem origem permitida/negada, preflight
OPTIONS, POST sem App Check e origem local de Hosting apenas no emulador. O
deploy continua pausado.

## Plano de deploy F1 (pausado — não executar agora)

O workflow `.github/workflows/deploy-hosting.yml` já existe, mas permanece
desligado pelo gate `HOSTING_DEPLOY_ENABLED`. O que ainda falta **autorizar**
(console/owner/founder) antes de qualquer execução:

1. Autorização específica para console: registrar os Web Apps nos projetos
   Firebase (`letrando-dev-app`, `letrando-staging-app`, `letrando-production`),
   configurar App Check web (reCAPTCHA) e Auth domains/Google Sign-In web.
   Exportar apenas o JSON público web por ambiente e aplicar com
   `lele/tool/merge_web_firebase_config.mjs --apply --verify`; sem valores
   falsos, privados ou placeholders.
2. `HOSTING_DEPLOY_ENABLED=true` no GitHub Environment correspondente
   (criada somente após autorização explícita do founder), além de revisores e
   permissão de Hosting no service account de deploy. A variável não existe
   hoje.
3. Produção: `FUNCTIONS_ENV`/`WEB_ALLOWED_ORIGINS` ainda ausentes; definir o
   domínio e as origens públicos aprovados junto com D07/Jurídico.
4. Confirmar headers/CSP, smoke em Chrome headless e preview local verdes em
   `docs/evidence/web/` (incluindo os hashes de bootstrap do FlutterFire com a
   versão do Firebase JS SDK do build).

Depois de autorizado, o disparo é manual e único por ambiente:

```sh
gh workflow run deploy-hosting.yml -f environment=dev
# staging/production seguem o mesmo workflow, com aprovação do GitHub
# Environment e HOSTING_DEPLOY_ENABLED=true; nunca push.
```

O próprio workflow executa validação de config, build web (profile em dev;
release em staging/production), carimbo do service worker, verificação
estática, auditoria do shell PWA e deploy somente de Hosting com
`firebase-tools@13.35.1` pinado. `deploy-backend.yml` continua separado e sem
`hosting`. Nenhum push dispara deploy e nenhum site/domínio é configurado por
esse workflow.

Rollback: redeploy do último commit verde pelo mesmo workflow ou
`npx --yes firebase-tools@13.35.1 hosting:rollback --project <projeto>`
(confirmar o histórico de releases antes). Não apagar dados/Rules como
rollback.

## Páginas públicas (Termos, Privacidade e exclusão de conta)

- Endereços: `/termos/`, `/privacidade/` e `/excluir-conta/`. São páginas
  estáticas, sem script; o service worker não as guarda como tela do app.
- Fonte única: `lele/assets/legal/*.md`. O app mostra os mesmos textos. Depois
  de editar, rode em `lele/`: `dart tool/build_legal_pages.dart`. Os testes
  falham se as páginas ficarem desatualizadas.
- Enquanto `legalTextsApproved` for `false`, tudo aparece como rascunho e os
  workflows de produção (Hosting e Android) param. Para publicar: preencher
  todos os campos em [colchetes], obter a aprovação jurídica, mudar para `true`
  e atualizar a versão do consentimento no app e no backend.

## Evidência local

- F0: `docs/evidence/web/f0-backend-foundation-2026-12-29.md` (CORS, Rules,
  build web, checagens estáticas, preview do Hosting e smoke em Chrome).
- F1 backend pausado: `docs/evidence/web/f1-backend-paused-hosting-2026-12-29.md`
  (workflow pausado, política de cache, ferramenta de config pública e
  validações locais).

Nenhum deploy, billing, console ou site foi tocado; sem PII ou segredos.
