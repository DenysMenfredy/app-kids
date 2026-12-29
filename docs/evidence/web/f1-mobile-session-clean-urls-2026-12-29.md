# F1 Mobile — limpeza de sessão web, URLs limpas e escopo grátis/Premium (local, 2026-12-29)

Status: **implementado e validado localmente; sem cloud, deploy, console, billing
ou segredos.** Branch `feat/web-f1-mobile` iniciada em `main` (`381f833`, PR #65)
e rebased em `main` (`c2fb29c`, após PRs #66/#67/#68: onboarding, decisões do
founder e Hosting pausado/config web).

## Ambiente

| Item | Valor |
| --- | --- |
| Flutter | 3.47.4 stable (JavaScript/CanvasKit, sem wasm dry-run) |
| Navegador | Chrome 159.0.8154.112 headless |
| Node da validação estática | v26.13.1 |
| Build web | `flutter build web --profile --no-web-resources-cdn --no-wasm-dry-run --dart-define=USE_FIREBASE=true --dart-define=USE_EMULATOR=true` |
| Servidor do smoke | estático local com fallback SPA em `127.0.0.1:8099` e CSP de `backend/firebase.json`; sem emulador Firebase rodando |
| Dados | nenhuma conta real, PII, chave ou credencial; só localhost e literais sintéticos de teste |

## O que mudou

### 1. Logout web limpa o estado local do UID que está saindo

- `lib/core/storage/account_local_state.dart`: `clearAccountLocalState` foi
  extraído de `account_deletion_service.dart` (que segue exportando a função,
  sem mudar o comportamento da exclusão de conta). Remove só
  `session.<uid>.*`, `lesson.pending.v1.<uid>.*`, `books.<uid>.*` (bookmarks do
  `LocalBookRepository`), `notifications.enabled.<uid>` e as chaves de
  instalação de notificação do aparelho. Não toca em outros UIDs, no modo demo
  nem no cache do shell PWA (CacheStorage/service worker).
- `lib/features/auth/application/auth_controller.dart`: `signOut()` captura o
  UID atual **antes** de `repository.signOut()`; no web (`isWebProvider`), limpa
  o estado local desse UID depois de desanexar avisos/lição e **antes** de
  `_auth.signOut()`. Se a limpeza local falhar, o logout continua e a falha é
  registrada só em modo debug.
- Android/iOS mantêm o cache local de sessão e a fila offline de lições no
  logout (sem mudança de comportamento).
- `mobile_notification_platform.dart`: `token()`/`stopRemote()` viram no-op em
  plataforma não suportada (web), evitando chamadas FCM durante o logout web.
- Testes: `test/web_sign_out_cleanup_test.dart` cobre web (limpa do UID
  saindo sessão, fila de lição, bookmark `books.<uid>.*` e notificações;
  preserva `books.<uid-b>.*`, demo e chaves extras e confirma limpeza antes do
  signOut), mobile (preserva tudo, inclusive bookmarks do UID) e web sem UID
  (não limpa nada). Os testes existentes de exclusão de conta e isolamento de
  troca de conta continuam verdes.

### 2. URLs limpas e deep links no web

- `lib/core/platform/platform_providers.dart`: `configureWebUrlStrategy` chama
  `usePathUrlStrategy()` (de `flutter_web_plugins`, agora dependência direta no
  `pubspec.yaml`/`pubspec.lock`) apenas no web.
- `lib/main.dart`: chama `configureWebUrlStrategy(isWeb: kIsWeb)` antes do
  `runApp`; Android/iOS ficam sem efeito.
- O shell já estava compatível: `<base href="/">` no build, `pwa.js` registra o
  `sw.js` a partir de `document.baseURI` e o service worker responde
  `request.mode === 'navigate'` com network-first e fallback para o
  `index.html` cacheado em qualquer rota limpa. A auditoria de shell foi
  estendida em `test/web_pwa_test.dart` para travar base href, fallback de
  navegação e registro via `document.baseURI`.
- Testes puros adicionados em `test/auth_redirect_test.dart`,
  `test/parental_gate_test.dart` e `test/web_guardrails_test.dart`: rotas
  protegidas redirecionam para `/login` sem `#`, query strings sobrevivem ao
  gate parental e a estratégia de path só é ativada no web.

### 3. Escopo grátis/Premium no web (sem mudar a regra de produto)

- Regra confirmada como a mesma do Android, plataforma-agnóstica:
  - UI: `canOpenModule(moduleNumber, premium, firebaseEnabled)` em
    `lib/features/learning/domain/module_access.dart`, usado em
    `child_home_screen.dart`; `isPremiumProvider` lê o entitlement
    `users/{uid}/entitlements/premium` com `full_curriculum` e janela
    `validFrom`/`validUntil` (`entitlement_provider.dart`), sem condição de web.
  - Backend (somente leitura nesta tarefa): `firestore.rules`
    (`hasFullCurriculumEntitlement`, `canAccessModule`, `canReadLessonPayload`),
    `backend/functions/src/learning/lesson_access.ts` (usado por
    start/complete/update/submit/recover de lição),
    `backend/functions/src/domain/assessment.ts` (`resolveTierPlacement`, cap
    para módulo 1 sem entitlement) e testes de domínio existentes.
- Paywall web: `paywall_screen.dart` agora mostra sempre o aviso de assinatura
  gerenciada no app Android, mantendo a marca "Lelê" no texto, mesmo que um
  catálogo nativo venha a existir; cartões de plano continuam ocultos no web, o
  catálogo (`storeCatalogProvider`) segue vazio e o botão permanece desabilitado
  sem chamada de checkout.
- Testes: `test/web_guardrails_test.dart` ganhou casos para a regra
  grátis/Premium em todos os módulos (incluindo Premium UID-wide), catálogo web
  vazio e paywall web que não exibe plano nem preço mesmo com catálogo
  injetado.

## Verificação

### Análise e testes

```text
$ flutter analyze
No issues found! (ran in 1.2s)

$ flutter test
00:16 +529: All tests passed!
```

### Build, versão do SW, auditoria do shell e verificação estática

```sh
rm -rf build/web
flutter build web --profile --no-web-resources-cdn --no-wasm-dry-run \
  --dart-define=USE_FIREBASE=true --dart-define=USE_EMULATOR=true
# Compiling lib/main.dart for the Web... 23.2s
# ✓ Built build/web
# ELAPSED=24.04s

node --test backend/scripts/web_build_version.test.mjs lele/tool/merge_web_firebase_config.test.mjs
# tests 10, pass 10, fail 0

node backend/scripts/web_build_version.mjs build/web
# SW_VERSION=lele-web-c822cd7cd1ce9765

node backend/scripts/verify_web_build.mjs build/web
# ok: true
# index.html 1569 bytes; bootstrap 13173; main.dart.js 12081612; favicon 7507
# manifest: "Letrando — Aprender a ler brincando", 4 icons, display standalone, start_url /
# serviceWorker: sw.js 7010 bytes, version lele-web-c822cd7cd1ce9765
# hosting: 1 rewrite SPA, 6 headers de segurança, cache no-cache (sem immutable em assets sem hash)

dart tool/audit_web_shell.dart --source=web --build=build/web
# Web shell audit OK: manifest, index, service worker and offline fallback (source + build/web).
```

### Smoke Chrome headless (build profile/emulador, localhost)

Servidor estático local com fallback SPA e CSP do Hosting, sem emuladores
Firebase; a única sessão é anônima (sem conta). Resultado JSON resumido:

```json
{
  "ok": true,
  "cleanUrls": {
    "login": {"url": "http://127.0.0.1:8099/login", "clean": true, "flutterView": true},
    "redirects": {
      "/dashboard": "/login",
      "/lesson/tap": "/login",
      "/verify-email?next=new-child": "/login",
      "/settings/account": "/login"
    },
    "register": {"pathname": "/register", "clean": true, "flutterView": true}
  },
  "offline": {"pathname": "/login", "clean": true, "flutterView": true, "online": false},
  "update": {
    "before": {"waiting": true, "bannerHidden": false},
    "bannerVisible": true,
    "after": {
      "cacheKeys": ["lele-web-shell-lele-web-f1-smoke-next", "lele-web-runtime-lele-web-f1-smoke-next"],
      "oldCacheGone": true,
      "bannerHidden": true,
      "pathname": "/login",
      "hash": ""
    }
  },
  "manifest": {"errors": [], "name": "Letrando — Aprender a ler brincando", "display": "standalone", "icons": 4},
  "sw": {
    "scope": "http://127.0.0.1:8099/",
    "controller": true,
    "shellEntries": 40,
    "hasIndex": true, "hasMain": true, "hasOffline": true, "hasCanvasKit": true
  },
  "errors": [],
  "problems": []
}
```

- Deep link limpo `/lesson/tap` **nunca visitado online** abriu offline pelo
  fallback do service worker e a UI redirecionou para `/login` sem `#`.
- Atualização: bump local de `SW_VERSION` no `sw.js` servido deixou o worker
  em waiting, exibiu o banner, e o clique em "Atualizar agora" ativou o novo
  cache, removeu o antigo e manteve `/login` limpo.
- Sem violações de CSP, exceções ou erros de console/log.
- Print sem PII do login em URL limpa: [f1-mobile-clean-url-login.png](f1-mobile-clean-url-login.png).

### Smoke Chrome headless do gate parental (build local/demo)

Build local (`flutter build web --profile --no-web-resources-cdn --no-wasm-dry-run
--output=/tmp/opencode/f1-demo-web`, compilação de 22.9 s) com servidor estático local:

| URL solicitada | URL final | `from` no gate |
| --- | --- | --- |
| `/dashboard?tab=progress` | `/parental-gate?from=/dashboard?tab=progress` | `/dashboard?tab=progress` |
| `/profile-setup?new=true` | `/parental-gate?from=/profile-setup?new=true` | `/profile-setup?new=true` |
| `/child` | `/child` | — |

Sem `#`, sem erros de console/CSP. Confirma que path e query string chegam
intactos ao gate parental com a estratégia de URL limpa.

## Fora deste PR / pendências

- E2E autenticado com Firebase Emulator Suite (login → consentimento → criança
  → avaliação → lição → recompensa) em navegador.
- `ActionCodeSettings` de verificação/reset e Google Sign-In web dependem de
  domínios/console ainda não autorizados; não foram habilitados.
- TTS/áudio, layout desktop amplo, acessibilidade completa, persistência
  IndexedDB multi-abas (F3), console/Web Apps, Hosting/deploy e validação em
  aparelho físico seguem como itens próprios.
- Nenhum arquivo em `backend/`, `.github/`, `lele/config/`, `lele/tool/`,
  `docs/planning/plano-web-pwa.md` ou
  `lele/test/firebase_build_config_test.dart` foi alterado.
