# F0 Mobile — Fundação web + PWA (local, 2026-12-29)

Status: **implementado e validado localmente; sem cloud, deploy, console,
billing ou segredos.** PR aberta a partir de `main` (`21cda93`, PR #30).
Escopo Mobile do F0; hospedagem/headers/CORS/CI web ficam com o Backend e o
fluxo E2E autenticado com emuladores fica para F1.

## Ambiente e commits

| Item | Valor |
| --- | --- |
| Base | `main` em `21cda93` (ADR 0029 e plano web/PWA) |
| Branch | `feat/web-pwa-foundation` |
| Commits de código | `9c5d2c0` (shell PWA/SW) e `695977d` (guardrails, teclado, config web) |
| Flutter | 3.47.4 stable (JavaScript/CanvasKit, sem wasm dry-run) |
| Navegador do smoke | Chrome 159.0.8154.112 headless, viewports 390x844 e 1280x800 |
| Build | `--profile --no-web-resources-cdn --no-wasm-dry-run --dart-define=USE_FIREBASE=true --dart-define=USE_EMULATOR=true` |
| Dados | Sem contas reais, PII, chaves ou credenciais; apenas localhost estático e dados sintéticos de teste |

## O que mudou

- **Shell PWA (`lele/web/`)**: `index.html` em pt-BR com título/descrição da
  marca, `theme-color`, banner de atualização e meta tags iOS; `manifest.json`
  com `lang=pt-BR`, `name`/`short_name` Lelê, descrição pt-BR, cores
  `#FF7A45`/`#FDF6EC`, `display=standalone`, `orientation=any`,
  `start_url=/`, `scope=/` e ícones 192/512 e maskable 192/512 conferidos por
  dimensão real do PNG; `offline.html` como fallback pt-BR; `pwa.css`.
- **Service worker próprio e versionado (`lele/web/sw.js`)**:
  `SW_VERSION=lele-web-2026-12-29.1`; precache do app shell (índice, bootstrap,
  `main.dart.js`, manifest, ícones, offline) e assets locais (fontes, imagens,
  CanvasKit local); navegação network-first com timeout de 4 s e fallback para
  o índice/offline; estáticos cache-first; `SKIP_WAITING` via mensagem; limpeza
  de caches antigos no `activate`; só intercepta GET same-origin e nunca
  `/__/*`, Auth, Firestore, Functions ou SDKs em origens Google.
- **Bootstrap sem worker do Flutter**: `web/flutter_bootstrap.js` chama
  `_flutter.loader.load()` sem `serviceWorkerSettings`, porque o
  `flutter_service_worker.js` do Flutter 3.47 se auto-desregistra e substituiria
  o `sw.js`. `pwa.js` registra o `sw.js`, detecta nova versão, mostra o banner
  "Atualizar agora" e recarrega após `controllerChanged`/`SKIP_WAITING`.
- **Auditoria automatizada**: `lele/tool/audit_web_shell.dart` valida manifest,
  dimensões dos PNGs, `index.html`, bootstrap, `sw.js`, `pwa.js`, `offline.html`
  e o build gerado (`--build=build/web`); `test/web_pwa_test.dart` cobre os
  mesmos contratos e rejeita manifest de template, worker sem versão e bootstrap
  com `serviceWorkerSettings`.
- **Guardrails web**:
  - Crashlytics suportado somente com `useFirebase && !isWeb`; sink/gate não
    rodam no web e a seção "Privacidade e diagnóstico" fica oculta.
  - Google Sign-In oculto no web por padrão (login e cadastro, com divisória
    condicional); reabilitável só com `--dart-define=WEB_GOOGLE_SIGN_IN_ENABLED=true`
    após configurar OAuth/domínios no console.
  - Paywall web sem checkout: informa que assinatura é gerenciada no app
    Android pela Google Play e mantém o botão desabilitado.
  - Avisos web: explica que push no navegador não existe nesta versão e oculta
    ativação/demo local.
  - Configurações da conta no web: texto e link vão para assinaturas da Google
    Play (nunca App Store para navegador, mesmo em macOS/iOS); diálogo de
    exclusão usa o mesmo texto web.
  - Travamento de retrato removido no web (`portraitLockEnabled(isWeb: kIsWeb)`).
- **Teclado/foco/hover básico**: novo `LelePressable` com foco por Tab,
  ativação por Enter/Espaço, anel de foco, cursor pointer e ação semântica de
  toque; aplicado em `LeleButton`, `LeleCard`, `LeleIconButton`, botão Google,
  cartões de atividade (tap/match/listen/trace), link de voltar do paywall,
  banner de recompensa, cartões do child home, chips de perfil e links de auth.
- **Config web fail-closed**: validador exige `FIREBASE_WEB_APP_ID`,
  `FIREBASE_WEB_API_KEY`, `FIREBASE_AUTH_DOMAIN` do projeto e
  `APP_CHECK_RECAPTCHA_SITE_KEY` pública com formato mínimo, rejeitando
  `REPLACE`/`PLACEHOLDER`; `firebase.example.json` ganhou os quatro campos;
  `config/README.md` documenta o build web e a flag Google. Nenhum config real
  (`firebase.dev/staging/production.json`) foi alterado; nenhum valor real foi
  inventado.

## Verificação automatizada

`flutter analyze` (raiz `lele/`):

```text
Analyzing lele...
No issues found! (ran in 1.0s)
```

`flutter test` (raiz `lele/`):

```text
00:16 +483: All tests passed!
```

Cobertura nova: `test/web_pwa_test.dart` (8), `test/web_guardrails_test.dart`
(11), `test/keyboard_accessibility_test.dart` (4), casos web em
`test/firebase_build_config_test.dart` (+4), caso web em
`test/notification_flow_test.dart` (+1). Total subiu de 455 para 483 testes.

Auditoria do shell no código e no build limpo:

```sh
dart tool/audit_web_shell.dart --source=web --build=build/web
# Web shell audit OK: manifest, index, service worker and offline fallback (source + build/web).
```

Build limpo reproduzível (removendo `build/web` antes):

```sh
flutter build web --profile --no-web-resources-cdn --no-wasm-dry-run \
  --dart-define=USE_FIREBASE=true --dart-define=USE_EMULATOR=true
# Compiling lib/main.dart for the Web... 23.3s
# ✓ Built build/web
# ELAPSED=24.17s
```

Config web fail-closed pela CLI (configs reais Android-only continuam
rejeitadas como web; demo/emulador web passa sem cloud):

```text
$ dart tool/verify_firebase_config.dart --config=config/firebase.dev.json --platform=web --environment=dev
Firebase build: FIREBASE_WEB_APP_ID ausente ou incompatível com plataforma/projeto.   (exit 1)
$ dart tool/verify_firebase_config.dart --config=config/firebase.example.json --platform=web --environment=staging
Firebase build: FIREBASE_MESSAGING_SENDER_ID ausente ou inválido.                     (exit 1)
$ dart tool/verify_firebase_config.dart --defines="<USE_FIREBASE=true,USE_EMULATOR=true>" --platform=web
Firebase config validada: demo emulator / web.                                        (exit 0)
```

## Smoke local em Chrome (headless, localhost, sem PII)

Servidor estático local com fallback SPA para `build/web` em `127.0.0.1:8099`
(shell) e cópia em `127.0.0.1:8100` para simular deploy/atualização. Chrome CDP
foi usado apenas em localhost.

| Checagem | Resultado | Evidência |
| --- | --- | --- |
| Carga online do build profile/emulador | PASS: Flutter renderiza a tela inicial; sem exceções/erros no console | `smoke-profile-emulator-390x844.png`, `smoke-profile-emulator-1280x800.png` |
| Manifest no Chrome | PASS: `errors: []`, `lang=pt-BR`, `display=standalone`, `orientation=any`, 4 ícones | `Page.getAppManifest` |
| Service worker | PASS: `sw.js` ativo no escopo `/`, 40 entradas no cache versionado (índice, main.dart.js, offline, CanvasKit) | status online |
| Offline | PASS: com rede desligada via CDP e reload, o shell servido pelo SW abre o Flutter sem erros | `Page.reload` offline |
| Atualização | PASS: bump simulado do SW para `lele-web-2026-12-29.2` deixou worker em waiting, exibiu o banner, o clique em "Atualizar agora" ativou a v2, recarregou o app e removeu o cache v1 | status before/update/after |

Resumo do smoke online/offline (JSON do CDP):

```json
{
  "online": {
    "controller": true,
    "scope": "http://127.0.0.1:8099/",
    "activeScript": "http://127.0.0.1:8099/sw.js",
    "cacheKeys": ["lele-web-shell-lele-web-2026-12-29.1"],
    "shellEntries": 40,
    "hasIndex": true,
    "hasMain": true,
    "hasOffline": true,
    "hasCanvasKit": true,
    "lang": "pt-BR",
    "updateBannerHidden": true,
    "hasFlutterView": true
  },
  "offline": {
    "title": "Lelê",
    "lang": "pt-BR",
    "hasFlutterView": true,
    "htmlHasFlutter": true
  },
  "errors": []
}
```

Resumo do fluxo de atualização (JSON do CDP):

```json
{
  "update": { "waiting": true, "bannerHidden": false },
  "bannerVisible": true,
  "after": {
    "cacheKeys": [
      "lele-web-runtime-lele-web-2026-12-29.2",
      "lele-web-shell-lele-web-2026-12-29.2"
    ],
    "oldCacheGone": true,
    "updateBannerHidden": true,
    "hasFlutterView": true,
    "shellEntries": 40
  }
}
```

## Fora deste PR / pendências F1

- Registrar Web Apps/chaves/App Check no console e configurar Hosting (rewrites,
  CSP, cache de `sw.js`/HTML, headers) — owner/Backend.
- Fluxo autenticado E2E com Firebase Emulator Suite (login emulador →
  consentimento → criança → lição) em Chrome, além do smoke de shell acima.
- Layout desktop/hover completo, semântica/leitor de tela, `textScaler`,
  TTS/áudio web, URLs limpas/deep link, `ActionCodeSettings` e limpeza de
  sessão/cache do navegador em logout/troca/exclusão.
- Sem deploy, sem alteração em `backend/firebase.json` ou `.github/workflows`.
