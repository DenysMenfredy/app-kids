# Plano Web + PWA do Letrando

- Dono: CTO
- Data: 29/12/2026 (atualizado após deploy dev/staging e decisões do founder)
- Base: `main` em `381f833` (F0 mesclado e backend dev/staging implantado), Flutter 3.47.4
- Decisão de arquitetura: ADR 0029 (`backend/docs/adr/0029-web-pwa-channel.md`)
- Regra: o caminho Android-first G1–G3 (ADR 0019) e a cobrança store-only do
  app (ADR 0017) seguem valendo; web/PWA tem ondas próprias e não autoriza
  billing, console, segredo, deploy nem publicação pública sem o founder.
- Insumos: avaliação do Mobile Engineer (`ef003557-5649-446d-b29e-8ad918cb4479`)
  e do Backend Engineer (`748fb1a9-f652-4776-96da-190937c1e583`), além de
  verificação local do CTO em 29/12/2026.

## Status em 29/12/2026

- **F0 concluído e mesclado:** PRs #31 (backend: CORS allowlist, Hosting local,
  CSP/headers, CI web e smoke), #32 (Mobile: shell PWA pt-BR, service worker
  versionado, guardrails web, teclado/foco e config fail-closed) e #36 (versão
  do SW pelo conteúdo do build). Evidências em `docs/evidence/web/f0-*.md`.
- **Backend dev/staging implantado:** runs verdes `52586361058` (dev, smoke
  `dev-smoke-evidence` 11/11) e `52588048279` (staging); 24 Functions GEN_2 +
  `onUserCreated` ativos, 24 serviços Cloud Run com 12 vCPU, Rules/Indexes/Storage
  e seed de 218 documentos por ambiente. Produção foi revisada e não alterada.
- **Decisões do founder (29/12/2026):**
  1. MVP web gratuito e restrito ao módulo 1, sem compras no navegador;
     Premium UID-wide continua vindo do Android.
  2. Teto mensal de nuvem de R$ 550/mês confirmado; orçamento criado nesse
     valor.
- **Ainda pendentes de decisão do founder:** domínio próprio; D07/Jurídico/ECA
  Digital; autorização específica para executar o runbook de console (Web
  Apps, App Check, domínios de Auth, Hosting); Google Sign-In no web.
- **F1 em andamento sem console:** Backend (workflow de deploy de Hosting
  pausado com gate explícito, revisão de cache/CSP, caminho de configs públicas
  fail-closed por ambiente e revisão do CORS) e Mobile (limpeza de sessão/cache
  no web em logout/troca/exclusão, URLs limpas/deep links, PWA e testes web).
  Nada de console, deploy de Hosting ou produção até autorização específica.

## 1. Resumo executivo

**Viável e recomendado:** lançar web + PWA a partir do mesmo código Flutter e
do mesmo backend Firebase, como canal de aprendizagem gratuita no MVP. O app
já compila para web em JS (`flutter analyze` 0 issues, 455 testes verdes,
build de 31,6 s no release do Mobile), e boa parte do código já tem desvios
`kIsWeb` (App Check reCAPTCHA, TTS, login Google por popup, notificações
ocultas). O release sem config falha fechado antes do `runApp`
(`FormatException`), então o build demo/emulador funciona, mas o real depende
das configs públicas web.

O que falta é menos reescrita e mais acabamento de produto web: shell PWA real
(o `flutter_service_worker.js` gerado tem 784 bytes e se auto-desregistra; o
service worker embutido do Flutter está deprecado), configs públicas web,
hospedagem/headers, correções de telas e cópia para navegador, teclado/foco e
layout desktop, acessibilidade, limpeza de sessão/cache no navegador
compartilhado, CORS allowlist nas callables, testes em navegadores e o gate
legal/LGPD/ECA Digital.

**Fora do MVP web:** compras no navegador (o checkout Stripe foi aposentado
pelo ADR 0017), push web (FCM web/VAPID), Crashlytics (não existe no web) e
analytics. Premium continua sendo por UID: assinatura comprada no Android
desbloqueia o web; usuário só-web fica no módulo gratuito até decisão futura.
Contas criadas só com Apple não entram no web no MVP (iOS está fora e o botão
Apple fica oculto).

**Primeiro passo (atualizado em 29/12/2026):** F0 já está concluído e o
backend dev/staging foi implantado. F1 avança em código/emulador no que não
depende do console (workflow de Hosting pausado, cache/CSP, configs públicas
fail-closed, CORS por ambiente, limpeza de sessão/cache no navegador, URLs
limpas/deep links, PWA e testes web). O restante de F1 depende de autorização
específica do founder para o runbook de console e para o deploy de Hosting; a
lista exata está na seção 8.

```mermaid
flowchart LR
  subgraph Cliente["lele/ (Flutter 3.47.4)"]
    A["App Android\n(Play Billing, FCM, Crashlytics)"]
    W["Build Web/PWA\n(Chrome, Edge, Safari 16.4+, Firefox)"]
    S["Service Worker\n(shell + assets offline)"]
    T["TTS Web Speech\n(flutter_tts)"]
    W --- S
    W --- T
  end
  subgraph Firebase["Firebase corporativo por ambiente"]
    H["Firebase Hosting\n(HTTPS, CDN, headers)"]
    AU["Auth\n(e-mail/senha; Google opcional)"]
    FS["Firestore + Rules"]
    CF["Cloud Functions\n(App Check, consentimento, progresso)"]
    AC["App Check\nreCAPTCHA v3/Enterprise"]
  end
  W -->|"HTTPS"| H
  W --> AU
  W --> AC
  W --> FS
  W --> CF
  A --> AU
  A --> FS
  A --> CF
```

## 2. O que reutiliza e o que exige solução web

| Área | Reutiliza do Flutter/Firebase | Lacuna ou solução web | Dono |
| --- | --- | --- | --- |
| UI e fluxos | 18 telas, temas, fontes locais, `AdaptivePage`/`AdaptiveWidth`, 455 testes, go_router | Testar larguras desktop (1280/1366/1440/1920), paisagem, teclado, mouse e toque no trace; hoje a coluna para em 560 px no desktop (funcional, cara de mobile), sem hover/cursor; `SystemChrome` trava retrato; rotas em hash e deep link de aula depende da sessão em memória | Mobile |
| Auth parental | Firebase Auth e-mail/senha, verificação de e-mail, reset, reauth, exclusão de conta; backend protegido por `auth_time` de 5 min, revogação de tokens e tombstone | Google popup já existe no código, mas o provedor Google não está ativo nos projetos corporativos e não há fallback para redirect (risco em Safari/ITP); ocultar/desabilitar botão até configurar; Apple já fica fora (conta Apple-only não entra); reset/verificação precisam de `ActionCodeSettings` com URL de continuidade; limpar sessão/cache do navegador em logout/troca/exclusão | Mobile + Backend |
| Consentimento parental | `recordParentConsent` e `consent/current` server-owned; gate de analytics/notificações | Origem aceita hoje só `parent_app`; web pode reutilizar o rótulo ou adotar `parent_web` (exige domínio + ADR 0020 + Rules + testes); texto/versão D07 precisam incluir armazenamento no navegador, reCAPTCHA, logs do Hosting e ausência de Crashlytics; re-consentimento se a versão mudar | CTO + Founder/Jurídico + Mobile |
| App Check | `enforceAppCheck` em todas as callables; cliente já usa reCAPTCHA no web | Registrar Web App e provedor reCAPTCHA (v3 ou Enterprise) nos 3 projetos; chave pública em `APP_CHECK_RECAPTCHA_SITE_KEY`; segredo só no console; documentar no D07. Docs oficiais recomendam Enterprise para novas integrações; no Spark só há alguns scores e cota gratuita de 10 mil avaliações/mês; adblock/redes restritivas podem bloquear reCAPTCHA | Backend + CEO (console) |
| CORS/contrato | Callables v2 com `enforceAppCheck` e `requireAuth`; CORS default `cors: true` (wildcard) não bloqueia o web hoje | Trocar wildcard por allowlist de origens por ambiente (`WEB_ALLOWED_ORIGINS`), mantendo emulador local só em dev e `enforceAppCheck`; testes de origem permitida/negada; validar CORS de callable v2 no domínio web | Backend |
| Voz/TTS | `flutter_tts` já usa Web Speech API, escolhe voz pt-BR, espera lista assíncrona e usa rate 0.85 | `speechSynthesis` depende de gesto do usuário (autoplay bloqueia o primeiro speak), voz depende do navegador/SO e pode faltar pt-BR; hoje só loga quando falta voz, sem fallback visual; testar Chrome/Edge/Safari/Firefox; manter texto visível e mensagem/fallback claro; não introduzir TTS pago sem decisão de custo/LGPD | Mobile |
| Áudio e feedback | `audioplayers_web` funciona; WAVs sintetizados; háptico já é no-op no web | `setAudioContext` é no-op no web e navegadores bloqueiam áudio antes de gesto; testar desbloqueio no primeiro toque, narração e sons de acerto/erro em Safari/iOS e Chrome | Mobile |
| Notificações/push | T18 no servidor (missões diárias, fila, quiet hours) e chamada `ensureDailyMission` no dashboard | `MobileNotificationPlatform` é desligado no web; UI de avisos precisa de texto web; push web fica para F3: FCM web com chave VAPID, `firebase-messaging-sw.js`, backend aceitar `platform: 'web'` e payload webpush (hoje só aceita android/ios); no iOS Safari exige PWA instalada (16.4+) e permissão por gesto | Mobile + Backend |
| Compras/entitlement | Entitlement UID-wide (D08); paywall desabilitado sem preço inventado; `createCheckoutSession` sempre rejeita | Web não tem Play Billing; Stripe legado está aposentado e sem verificação validada; paywall web precisa dizer que assinatura é gerenciada no app Android/loja; cobrança web futura exige novo ADR, provedor, impostos e sandbox | CTO + Founder + Backend + Mobile |
| Crashlytics/analytics | Gate de consentimento T19 no app e servidor | Crashlytics não tem suporte web (`firebase_crashlytics 5.2.7`: Android/iOS/macOS); hoje `crashReportingSupportedProvider` instancia o sink no web e falha engolido; trocar por `useFirebase && !kIsWeb` e ocultar o switch; sem analytics por padrão; telemetria alternativa só depois com consentimento/D07 | Mobile + Backend |
| Offline/service worker | `SharedPreferences` (localStorage), fila local de lições, telas de erro | O service worker gerado pelo Flutter 3.47 só se auto-desregistra; exige SW customizado versionado, cache do shell/assets/CanvasKit, fallback offline e atualização; Firestore web sem persistência por padrão (`cloud_firestore_web 5.7.2`) e leituras `Source.server` (lições, livros, consentimento, avisos) falham após reload offline; IndexedDB só em F3 com multi-abas e limpeza | Mobile + Backend |
| Hospedagem/deploy | Firebase Hosting por projeto, HTTPS e CDN inclusos; deploy workflow já usa WIF | `backend/firebase.json` não tem bloco `hosting`; workflow atual só deploya rules/indexes/storage/functions; adicionar hosting, rewrites SPA, headers de cache/segurança e build web; Hosting e FCM têm cota gratuita no Spark, mas Functions exigem Blaze | Backend |
| Acessibilidade | `Semantics`, `AdaptivePage`, `reduceMotion` respeitado, testes de layout em 12 tamanhos e escala até 2.0 | Semântica só liga no botão "Enable accessibility" do Flutter; texto em canvas não tem seleção/SEO/tradutor/autofill; `textScaler` limitado a 1.25; `LeleButton` e cartões de atividade usam `GestureDetector` sem foco/Tab/Enter; garantir teclado, leitor de tela (NVDA, VoiceOver, TalkBack web), zoom 200% e WCAG 2.1 AA nas áreas de pais | Mobile |

## 3. Arquitetura e hospedagem

- **Cliente:** um projeto `lele/`; build web `flutter build web --release --no-web-resources-cdn --dart-define-from-file=config/firebase.<env>.json` (JS/CanvasKit no MVP). O `--no-web-resources-cdn` evita depender do CanvasKit no gstatic; o Firebase JS SDK ainda é injetado de `gstatic.com/firebasejs` pelo `firebase_core_web`, então o plano é self-hostar os módulos usados ou cacheá-los explicitamente no service worker, com CSP coerente.
- **Wasm:** adiado. O dry run local de 29/12/2026 apontou incompatibilidades em `flutter_tts_web`; além disso, skwasm multi-thread pede COOP/COEP, que exige cuidado para não quebrar popup de login Google.
- **Roteamento e shell:** `go_router` hoje usa URL em hash; o web deve adotar URLs limpas com rewrite SPA para `/index.html` no Hosting, remover `SystemChrome.setPreferredOrientations` no web, corrigir deep link de aula (depende de sessão/selected child em memória) e trocar textos/links de loja e paywall para a realidade web.
- **Backend:** inalterado como fonte de verdade (Auth, Firestore, Rules, Functions em `southamerica-east1`, App Check). Nenhum modelo de dados novo no MVP web; eventual `parent_web` no consentimento fica condicionado ao D07/ADR 0020. CORS das callables v2 migra de wildcard para allowlist `WEB_ALLOWED_ORIGINS` por ambiente, com testes.
- **Hosting:** Firebase Hosting em cada projeto (`letrando-dev-app`, `letrando-staging-app`, `letrando-production`), com:
  - rewrite de todas as rotas para `/index.html` (URLs limpas de SPA);
  - cache imutável para assets com hash e `no-cache` para `index.html`, `manifest.webmanifest`, service worker e `version.json`;
  - headers de segurança: CSP compatível com scripts do Firebase/reCAPTCHA (ou self-host), `Strict-Transport-Security`, `X-Content-Type-Options`, `Referrer-Policy`, `Permissions-Policy`, `frame-ancestors 'none'`;
  - domínio customizado só depois de registrado e autorizado; dev/staging podem usar `*.web.app`/`*.firebaseapp.com`.
- **Configuração pública por ambiente:** adicionar aos `config/firebase.{dev,staging,production}.json` e ao `firebase.example.json` os campos públicos `FIREBASE_WEB_APP_ID`, `FIREBASE_WEB_API_KEY`, `FIREBASE_AUTH_DOMAIN` e `APP_CHECK_RECAPTCHA_SITE_KEY`, mantendo o validador fail-closed. Hoje os três configs são Android-only e o build real web falha com `FIREBASE_WEB_APP_ID ausente` (verificado).
- **CI/CD:** job web no CI para `flutter analyze`, `flutter test`, `flutter build web` (demo/emulador), validação de config/manifest/ícones/SW/headers e teste de fumaça estático; workflow de deploy ganha alvo `hosting` (e build web) somente depois de WIF, Environments e autorização. Nada dispara em push.

## 4. Requisitos PWA do MVP

| Requisito | Estado atual (29/12/2026) | Entrega W1 |
| --- | --- | --- |
| HTTPS | Hosting fornece HTTPS por padrão; nenhum deploy feito | Validar em dev/staging após autorização |
| Manifest | `web/manifest.json` com nome "lele", descrição de template, cores azuis e orientação `portrait-primary`; ícones já usam a arte da marca | Nome/descrição pt-BR, `lang=pt-BR`, `short_name`, `start_url`, `scope`, `display: standalone`, `theme_color`, ícones 192/512 e maskable conferidos, `orientation: any`, screenshots |
| Service worker | `flutter_service_worker.js` de 784 bytes que se auto-desregistra; sem cache offline | SW customizado versionado: precache do shell e assets locais, cache-first para estáticos, network-first para navegação com fallback offline, atualização com aviso/recarga, sem interceptar Auth/Firestore/Functions |
| Instalável | Não atende (manifest/ícones/SW) | Atender critérios de instalabilidade do Chrome/Edge; instruções de "Adicionar à Tela de Início" no Safari iOS |
| Offline | Sem cache de app shell; Firestore web sem persistência por padrão; leituras `Source.server` falham após reload offline | Abrir o shell offline e manter sessão/preferências locais; ações server-owned mostram estado offline claro; IndexedDB em F3 |
| Performance | Build demo/emulador do CTO com `main.dart.js` ~1,1 MB; Mobile reportou 3,7 MB no release sem defines; CanvasKit e Firebase JS via gstatic | Medir carga em 4G/3G simulado, orçamento inicial, cache de assets; otimizar depois se necessário |
| Acessibilidade | Testes de layout em 12 tamanhos e escala 2.0; sem auditoria web; semântica só sob demanda e `textScaler` limitado a 1.25 | Semântica, teclado/foco (Tab/Enter em botões e cartões), leitor de tela, zoom 200%, escala de texto, contraste, WCAG 2.1 AA nas áreas de pais |
| Navegadores | Experimento headless em Chrome (390x844 e 1280x800); sem matriz real | Matriz: Chrome/Edge atuais (Android, ChromeOS, Windows, macOS), Safari 16.4+ (iOS/iPadOS/macOS), Firefox atual desktop (melhor esforço) |

## 5. Segurança e LGPD

- **Mesma fronteira de confiança:** Rules e Functions continuam autorizando; o cliente web não escreve progresso, entitlement, consentimento nem perfis diretamente. `enforceAppCheck` vale para callables; a enforcement de Firestore/Storage no console continua gate separado (ADR 0004).
- **App Check web:** chave pública reCAPTCHA no config, segredo só no console; monitorar métricas de rejeição antes de enforcement em produção; nunca usar debug provider em release (validador já rejeita); documentar bloqueio por adblock/redes restritivas como risco de suporte.
- **CORS:** migrar callables de wildcard para `WEB_ALLOWED_ORIGINS` por ambiente, com emulador local permitido só em dev; origem não permitida é negada e testada; não colocar domínio em wildcard.
- **Sessão no navegador:** Firebase Auth persiste a sessão no navegador; em computador compartilhado pela família isso é sensível. Não usar "lembrar senha" do app; oferecer saída clara, e garantir que logout, troca de conta e exclusão limpem `SharedPreferences` (localStorage), inclusive chaves `session.<uid>.*` (que guardam nome/idade da criança), caches do service worker e, quando houver IndexedDB, `clearIndexedDbPersistence` antes de trocar de UID. Hoje logout/exclusão não limpam cache Firestore (inexistente) e a limpeza de sessão precisa ser revisada para o navegador.
- **Armazenamento local:** o app já guarda sessão/perfil selecionado, preferências e fila local de lições em `SharedPreferences` (localStorage no web). O MVP não liga IndexedDB do Firestore; quando ligar, precisa de limite de cache, multi-abas (`WebPersistentMultipleTabManager`) e limpeza por UID.
- **Headers/CSP:** Hosting com CSP restritiva, sem scripts inline desnecessários; self-host do Firebase JS ou allowlist de `gstatic.com`/reCAPTCHA; `frame-ancestors 'none'`; HSTS; sem PII/IDs infantis em URLs ou logs.
- **LGPD/D07 e ECA Digital:** atualizar a matriz D07 com: cookies/localStorage, Firebase Auth, IndexedDB (se ligado), reCAPTCHA/Google, logs de Hosting (IP/user-agent), FCM web (quando houver), retenção, exclusão e direitos do titular. A política de privacidade precisa ter URL pública (depende de domínio). A Lei 15.211/2025 (ECA Digital), em vigor desde 17/03/2026, alcança produtos voltados a crianças ou de acesso provável por elas e prevê supervisão parental, informações de risco, sinal de idade e ferramentas de limitação de uso; o founder/Jurídico precisa mapear o que se aplica ao web antes de lançamento público. Isto não é parecer jurídico.
- **Sem rastreamento por padrão:** Analytics continua desativado; Crashlytics fica desligado/oculto no web; nenhum SDK de analytics é adicionado no MVP.

## 6. Fases, MVP, esforço e dependências

Esforço em dias-dev de uma pessoa; estimativa preliminar combinando CTO, Mobile e Backend, sem contar espera de terceiros.

### F0 — Fundação local (pode começar agora, sem billing) — 4–6 dias-dev

Objetivo: deixar o build web confiável e testável localmente, sem tocar cloud.

- **Mobile (2–3 dias-dev):** shell `web/index.html` e manifest pt-BR/ícones conferidos; service worker customizado + fallback offline + atualização; Crashlytics off no web (`useFirebase && !kIsWeb`, switch oculto); textos web de paywall/avisos sem checkout/push; ocultar Google não configurado; remover travamento de retrato no web; teclado/foco e hover/cursor básicos; testes de config web e smoke local em Chrome + emuladores.
- **Backend (2–3 dias-dev):** CORS allowlist `WEB_ALLOWED_ORIGINS` nas callables (emulador local permitido em dev; produção sem wildcard), mantendo `enforceAppCheck`, com testes de origem permitida/negada; bloco `hosting` no `firebase.json` com rewrites/headers e preview local (Firebase Hosting emulator); job web no CI (build demo/emulador + checagens de manifest/SW/headers), sem deploy.
- **Pronto quando:** `flutter analyze` zero, 455+ testes Flutter verdes, build web demo/emulador reproduzível, shell passa em checagens de manifest/SW, fluxo local web (login emulador → consentimento → criança → lição) exercitado em Chrome com evidência, validador rejeita config web incompleta, CORS nega origem fora da allowlist e aceita a permitida. Nada de cloud.

### F1 — MVP web/PWA em dev/staging (depende de decisões e console) — 8–11 dias-dev adicionais

Objetivo: MVP gratuito restrito ao módulo 1, ponta a ponta contra Firebase real em dev/staging e navegadores suportados; Premium UID-wide continua vindo do Android e não há compras no navegador.

**Pode andar sem console nesta rodada:** workflow de deploy de Hosting manual e pausado (`HOSTING_DEPLOY_ENABLED` só após autorização), revisão de cache/CSP, caminho de configs públicas fail-closed por ambiente, CORS allowlist por ambiente, limpeza de sessão/cache no navegador em logout/troca/exclusão, URLs limpas/deep links, PWA e testes web/emulador.

**Depende do console/founder:** valores públicos das Web Apps, App Check reCAPTCHA, domínios de Auth, deploy de Hosting em dev/staging, E2E real em staging e Google Sign-In no web. O runbook de console permanece pausado até autorização específica.

- **Console/owner (fora do esforço):** autorizar e executar o registro de Web Apps nos três projetos e fornecer configs públicas web; decidir/habilitar Google ou manter oculto; domínios autorizados de Auth; App Check reCAPTCHA; autorizar deploy de Hosting; decidir domínio e D07.
- **Mobile (6–8 dias-dev):** configs web fail-closed por ambiente (valores públicos entram após console); `ActionCodeSettings` em reset/verificação (depende de domínios de Auth); fluxo de auth/consentimento/exclusão no navegador; limpeza de sessão/cache em logout/troca/exclusão; TTS/áudio (fallback visual e gesto do usuário); layout desktop/hover/teclado; URLs limpas e deep link; matriz de navegadores e dispositivos (Chrome/Edge Android/desktop, Safari iOS/iPadOS/macOS, Firefox desktop); acessibilidade (semântica, teclado, foco, leitor de tela, zoom, escala de texto); testes E2E de regressão web.
- **Backend (2–3 dias-dev):** configs públicas e validação fail-closed; Hosting config + workflow de deploy de Hosting (pausado até autorização, gate explícito); headers/CSP/cache validados; revisão do CORS por ambiente; E2E em staging com contas sintéticas, App Check e consentimento (após console); documentação/runbook de deploy e rollback web.
- **Pronto quando:** fluxo completo (cadastro → verificação → consentimento → criança → avaliação → lição → recompensa → biblioteca → dashboard → exclusão) passa em staging nos navegadores Tier 1; usuário não-Premium fica restrito ao módulo 1 e não vê compra; Premium vindo do Android desbloqueia o mesmo UID; PWA instalável e shell offline; headers/segurança conferidos; nenhuma compra/push/Crashlytics expostos; evidência sem PII.
- **Observação de escopo:** a decisão do founder restringe o MVP gratuito ao módulo 1. A manutenção de livros gratuitos fora desse módulo, se ainda existir na biblioteca, precisa ser confirmada pelo founder/D07 antes de F2.

### F2 — Publicação e hardening (depende do owner) — 4–7 dias-dev

Objetivo: abrir ao público com domínio e conformidade.

- **Owner/Jurídico:** domínio registrado/DNS, textos D07/política/termos, revisão LGPD/ECA Digital, decisão grátis x pago.
- **Time:** domínio no Hosting + Auth + links de e-mail; deploy produção com aprovação; auditoria Lighthouse/PWA/offline/instalação; auditoria de acessibilidade; matriz manual final; runbook de incidente/rollback; monitoramento de erros de Hosting/Functions sem PII.
- **Pronto quando:** URL pública com HTTPS/domínio, textos aprovados, gate de privacidade acessível, deploy autorizado e rollback ensaiado, nenhum P0/P1 aberto.

### F3 — Evoluções (cada uma com decisão própria)

| Evolução | Esforço estimado | Depende de |
| --- | --- | --- |
| Push web (FCM web/VAPID, SW de messaging, backend aceitar `web`) | 4–6 dias-dev (Mobile 2–4, Backend 1–2) | Decisão de escopo, chave VAPID, D07, staging; iOS Safari 16.4+ instalado |
| Offline Firestore IndexedDB multi-abas + limpeza por UID | 3–5 dias-dev | D07/LGPD e testes de troca de conta |
| Telemetria de erro opt-in no web (alternativa ao Crashlytics) | 2–3 dias-dev | D07, escolha de ferramenta/custo |
| Cobrança web (Stripe ou outro) | 10–15 dias-dev + novo ADR | Founder: escopo pago, provedor, impostos, gate parental; billing/Blaze; sandbox |
| Wasm/performance/SEO | 3–5 dias-dev | Resolver `flutter_tts_web` ou trocar estratégia; avaliar COOP/COEP |

Total F0–F2: cerca de 16–24 dias-dev (Mobile 8–11, Backend 4–6, mais 4–7 de
publicação/hardening), ou 2–3 semanas de calendário com Mobile e Backend em
paralelo depois de destravadas as decisões do founder e o console. Backups,
alertas e restore na nuvem (T20) seguem no gate G2 e não entram neste total.

## 7. O que pode andar sem billing

- Todo o F0 no repositório: build web local/emulador, shell/manifest/SW, config/validador, CORS allowlist, bloco Hosting com preview local, CI web, testes de layout/acessibilidade e fluxo com Firebase Emulator Suite (Auth, Firestore, Functions, Hosting).
- Em paralelo, sem custo de cloud: decisão de escopo, registro de domínio (custo de registrar fica com o founder), textos D07/Jurídico, revisão ECA Digital.
- **Sem autorização explícita do founder não fazemos:** criar billing, vincular Blaze, mexer no console, gerar chaves/segredos, fazer deploy ou publicar. Após autorização, registrar Web Apps e obter configs públicas/App Check no console é possível sem billing; o app real contra Functions só funciona com Blaze. Hosting estático e FCM têm cota gratuita no Spark, mas o deploy e o console seguem dependendo de autorização.

## 8. Decisões do founder e autorizações pendentes

Atualizado em 29/12/2026 após o deploy dev/staging e as decisões do founder.

| Decisão | Status em 29/12/2026 | Bloqueia |
| --- | --- | --- |
| Escopo grátis x pago | **Decidido pelo founder:** MVP web gratuito e restrito ao módulo 1, sem compras no navegador; Premium UID-wide continua vindo do Android | Nada em F1; orienta textos do paywall, testes e escopo de produto |
| Teto de nuvem / billing (`OR_BACR2_59`) | **Resolvido pelo founder:** billing ativo nos três projetos, teto mensal de R$ 550/mês confirmado e orçamento criado nesse valor; dev/staging implantados | Produção (preparação pendente abaixo) |
| Domínio | **Em aberto:** usar `*.web.app`/`*.firebaseapp.com` em dev/staging; domínio próprio antes de F2/produção | Links de privacidade/e-mail, marca e confiança em produção |
| D07/Jurídico/ECA Digital | **Em aberto:** textos, versão de consentimento, retenção, matriz de armazenamento no navegador/reCAPTCHA/logs do Hosting e avaliação ECA Digital | Lançamento público/F2 e eventual bump de consentimento |
| Console (Web Apps/App Check/Auth domains/Hosting) | **Em aberto:** aguardando autorização específica do founder; nenhum runbook de console executado | Configs públicas web, App Check reCAPTCHA, Auth domains e deploy de Hosting |
| Google no web | **Em aberto:** MVP mantém botão oculto até habilitar OAuth e domínios; se habilitar, prever fallback para Safari/ITP | Não bloqueia o MVP enquanto oculto |
| Deploy de Hosting em dev/staging | **Em aberto:** workflow manual será preparado com gate explícito (`HOSTING_DEPLOY_ENABLED`) e permanecerá pausado até autorização | Publicação web em dev/staging |
| Produção (backend/Hosting) | **Em aberto:** revisada e não alterada; faltam `FUNCTIONS_ENV`, secrets Stripe (reais ou placeholder, decisão do founder), repo `gcf-artifacts`, bindings IAM e APIs `firebaseextensions`/`deploymentmanager` | Deploy de produção |

### Lista exata para o founder autorizar o runbook web

Nenhum item abaixo foi executado. A autorização é específica para o founder
liberar o runbook de console/deploy em dev/staging, sem tocar produção.

1. **Executar o runbook de console em dev e staging:** registrar/consultar Web
   Apps, configurar App Check e domínios de Auth e revisar o Hosting desses
   projetos. Produção fica fora desta autorização.
2. **Registrar as Web Apps e entregar apenas os valores públicos por ambiente:**
   `FIREBASE_WEB_APP_ID`, `FIREBASE_WEB_API_KEY`, `FIREBASE_AUTH_DOMAIN` e
   `APP_CHECK_RECAPTCHA_SITE_KEY` (e, se Google for aprovado,
   `GOOGLE_WEB_CLIENT_ID`). Nunca enviar chaves privadas, service accounts ou
   secrets por chat/repo; o app já valida os quatro campos de forma
   fail-closed.
3. **Aprovar o provedor de App Check web:** reCAPTCHA v3 ou Enterprise para
   novas integrações; confirmar que o custo/uso cabe no teto confirmado de
   R$ 550/mês (Enterprise tem cota gratuita de 10 mil avaliações/mês, com
   risco de bloqueio por adblock/redes restritivas).
4. **Autorizar os domínios de Auth/Hosting de dev/staging:** usar
   `https://letrando-dev-app.web.app`/`.firebaseapp.com` e equivalente de
   staging nas origens permitidas e nos links de continuidade; domínio próprio
   continua decisão separada para F2/produção.
5. **Decidir Google Sign-In no web:** manter oculto no MVP (recomendado) ou
   autorizar habilitar o provedor OAuth e os domínios autorizados; se
   habilitar, prever fallback de redirect para Safari/ITP.
6. **Aprovar D07/Jurídico/ECA Digital antes de lançamento público:** textos,
   versão de consentimento, retenção, matriz de dados do navegador/reCAPTCHA/
   logs do Hosting e URL pública de privacidade. O runbook técnico de
   dev/staging pode avançar com domínio padrão, mas nada é publicado ao público
   sem este gate.
7. **Autorizar o deploy de Hosting em dev/staging** depois que os valores
   públicos estiverem aplicados e o workflow pausado revisado (variável
   `HOSTING_DEPLOY_ENABLED=true` no GitHub Environment). Deploy de produção
   exige autorização separada e a preparação de `FUNCTIONS_ENV`, secrets,
   repo `gcf-artifacts`, bindings IAM e APIs.

**Andamento do time (29/12/2026):**

1. **Concluído:** F0 (PRs #31, #32 e #36) e deploy dev/staging do backend com
   smoke de dev 11/11; evidência consolidada em
   `Shared/plans/backend-deploy-dev-staging-2026-12-29.md`.
2. **Em andamento (sem console):** PRs de Backend (workflow de Hosting pausado,
   cache/CSP, configs públicas fail-closed por ambiente, revisão do CORS) e
   Mobile (limpeza de sessão/cache no web, URLs limpas/deep links, PWA e testes
   web), com evidência em `docs/evidence/web/`.
3. **Bloqueado:** itens 1 a 7 acima dependem de autorização/decisão do founder;
   não há deploy de Hosting, console, produção ou segredo real nesta rodada.

## 9. Evidências locais desta avaliação (29/12/2026)

- CTO: `flutter build web --dart-define=USE_FIREBASE=true --dart-define=USE_EMULATOR=true` compila em 33,2 s (`build/web/main.dart.js` ~1,1 MB); dry run Wasm acusa lint em `flutter_tts_web`; `flutter_service_worker.js` de 784 bytes se auto-desregistra; `flutter_bootstrap.js` avisa que o service worker do Flutter está deprecado.
- CTO: `dart tool/verify_firebase_config.dart --config=config/firebase.dev.json --platform=web --environment=dev` → falha esperada `FIREBASE_WEB_APP_ID ausente ou incompatível com plataforma/projeto.`
- Mobile: `flutter analyze` 0 issues e 455 testes verdes; `flutter build web --release` OK em 31,6 s (JS, `main.dart.js` 3.707.800 B; dry-run Wasm só acusa lint em `flutter_tts_web`); release sem defines sobe vazio por `FormatException` do guard de release; build local/profile renderiza splash em 390x844 e 1280x800 no Chrome headless; `SystemChrome` trava `portraitUp`; rotas em hash; `LeleButton`/cartões sem foco/Tab/Enter; semântica só sob demanda e `textScaler` em 1.25; TTS só loga falta de voz pt-BR; áudio `audioplayers_web` OK com `setAudioContext` no-op; `crashReportingSupportedProvider` instancia sink no web.
- Backend: callables v2 com `cors: true` default (wildcard) e sem allowlist; consentimento só aceita `parent_app`; `createCheckoutSession` sempre rejeita e `isApprovedWebCheckoutApp=false`; `device_registration.ts` só aceita `android`/`ios`; `firebase.json` sem `hosting`; workflow sem deploy web; sessão/exclusão sem limpeza de cache Firestore (inexistente) e de chaves de sessão no navegador; `trackServerEvent` já está gateado por consentimento/analytics no ADR 0028 (T19), sem pendência de código local.
- Docs oficiais (18/12/2026): App Check web com reCAPTCHA v3/Enterprise (Enterprise recomendado para novas integrações; 10 mil avaliações/mês gratuitas; Spark limita scores); Firebase Hosting tem cota gratuita no Spark, Cloud Functions exigem Blaze; Lei 15.211/2025 (ECA Digital) em vigor desde 17/03/2026.
