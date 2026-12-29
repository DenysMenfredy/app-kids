# Runbook — Web/PWA Hosting (F0 local, F1 paused)

Este runbook cobre a fundação local de Hospedagem web/PWA do Letrando (F0) e
deixa o roteiro de deploy pronto para F1, **pausado**. Nada aqui deve ser
executado contra projetos reais, console, billing, domínio ou produção sem
autorização explícita do founder (ADR 0029 e `docs/planning/plano-web-pwa.md`).

## Estado F0 (local)

- `backend/firebase.json` ganhou o bloco `hosting`:
  - `public`: `../lele/build/web` (build do app Flutter em `lele/`);
  - rewrite SPA de todas as rotas para `/index.html`;
  - `Cache-Control: no-cache, no-store, must-revalidate` para HTML, rotas do
    SPA, `index.html`, manifest, service worker (`sw.js` e
    `flutter_service_worker.js`), `version.json` e `flutter_bootstrap.js`;
  - cache longo (`public, max-age=31536000, immutable`) para `/assets/**`,
    `/canvaskit/**` e `/icons/**`;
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
   headers de segurança; `/assets/**`, `/canvaskit/**` e `/icons/**` devolvem
   `Cache-Control: public, max-age=31536000, immutable`.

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

Para um ambiente real (F1), cada projeto Firebase precisa da sua própria
allowlist de origens públicas em `WEB_ALLOWED_ORIGINS` (por exemplo
`https://letrando-dev-app.web.app,https://letrando-dev-app.firebaseapp.com`),
sem valores secretos e sem reutilizar origens de outro ambiente. O deploy
continua pausado.

## Plano de deploy F1 (pausado — não executar agora)

Pré-requisitos antes de qualquer deploy de Hosting:

1. Founder autorizar billing/Blaze (Functions), console e deploy; D07/Jurídico
   e domínio definidos conforme o plano web/PWA.
2. Registrar os Web Apps nos projetos Firebase e obter as configurações
   públicas web (`FIREBASE_WEB_APP_ID`, `FIREBASE_WEB_API_KEY`,
   `FIREBASE_AUTH_DOMAIN`, `APP_CHECK_RECAPTCHA_SITE_KEY`) nos arquivos
   públicos de ambiente do app; segredos nunca entram no repositório.
3. Configurar `WEB_ALLOWED_ORIGINS` por ambiente com as origens públicas de
   Hosting aprovadas (sem curinga).
4. Confirmar os headers/CSP, o smoke em Chrome headless e o preview local
   verdes em `docs/evidence/web/` (incluindo a compatibilidade dos hashes de
   bootstrap do FlutterFire com a versão do Firebase JS SDK do build).

Passos previstos para F1 (quando liberados pelo founder):

```sh
# 1) Build web real do ambiente (sem emulador; config pública web completa)
cd lele
flutter build web --release --no-web-resources-cdn \
  --dart-define-from-file=config/firebase.<env>.json

# 2) Versão do service worker pelo conteúdo do build + verificação estática
cd ..
node backend/scripts/web_build_version.mjs lele/build/web
node backend/scripts/verify_web_build.mjs lele/build/web

# 3) Deploy somente de Hosting (manual, com credencial/WIF do ambiente)
cd backend
firebase deploy --only hosting --project letrando-<env> --non-interactive
```

Alteração prevista para o workflow `deploy-backend.yml` em F1 (não aplicar
agora): adicionar um job/etapa de build web com Flutter fixado em 3.47.4,
rodar
`web_build_version.mjs` e `verify_web_build.mjs`, e incluir `hosting` no alvo do `firebase deploy`
(`--only firestore:rules,firestore:indexes,storage,functions,hosting`),
mantendo disparo apenas manual (`workflow_dispatch`) e aprovação pelo GitHub
Environment. Nenhum push dispara deploy e nenhum site/domínio é configurado
por esse workflow.

Rollback previsto: redeploy do commit verde anterior com o mesmo comando ou
`firebase hosting:rollback --project <projeto>` (confirmar o histórico de
releases antes). Não apagar dados/Rules como rollback.

## Evidência local

A evidência desta fundação (testes de CORS, Rules, build web, checagens
estáticas, preview do emulador de Hosting e smoke em Chrome headless) fica em
`docs/evidence/web/f0-backend-foundation-2026-12-29.md`, sem PII nem
segredos. Nenhum deploy, billing, console ou site foi tocado.
