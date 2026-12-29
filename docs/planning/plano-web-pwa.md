# Plano Web + PWA do Letrando

- Dono: CTO
- Data: 29/12/2026
- Base: `main` em `7b7cb7d` (PRs #22 a #29), Flutter 3.47.4
- Decisão de arquitetura: ADR 0029 (`backend/docs/adr/0029-web-pwa-channel.md`)
- Regra: o caminho Android-first G1–G3 (ADR 0019) e a cobrança store-only do
  app (ADR 0017) seguem valendo; web/PWA tem ondas próprias e não autoriza
  billing, console, segredo, deploy nem publicação pública sem o founder.

## 1. Resumo executivo

**Viável e recomendado:** lançar web + PWA a partir do mesmo código Flutter e
do mesmo backend Firebase, como canal de aprendizagem gratuita no MVP. O app
já compila para web em modo local/emulador, e boa parte do código já tem
desvios `kIsWeb` (App Check reCAPTCHA, TTS, login Google por popup,
notificações ocultas). O que falta é menos reescrita e mais acabamento de
produto web: shell PWA real, service worker próprio (o embutido do Flutter
está deprecado e se auto-desregistra), configs públicas web, hospedagem,
correções de telas/cópia específicas de navegador, acessibilidade, testes em
navegadores e o gate legal/LGPD/ECA Digital.

**Fora do MVP web:** compras no navegador (o checkout Stripe foi aposentado
pelo ADR 0017), push web (FCM web/VAPID), Crashlytics (não existe no web) e
analytics. Premium continua sendo por UID: assinatura comprada no Android
desbloqueia o web; usuário só-web fica no módulo gratuito até decisão futura.

**Primeiro passo:** iniciar F0 local agora (sem billing): Mobile cuida do
shell/PWA e das correções web do app; Backend cuida de config/validador web,
Hosting local e job web no CI. Em paralelo, o founder destrava billing
(`OR_BACR2_59`), domínio, D07/legal e escopo grátis x pago.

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
| UI e fluxos | 18 telas, temas, fontes locais, `AdaptivePage`/`AdaptiveWidth`, 455 testes, go_router | Testar larguras desktop (1280/1366/1440/1920), paisagem, teclado, mouse e toque no trace; layout do shell web | Mobile |
| Auth parental | Firebase Auth e-mail/senha, verificação de e-mail, reset, reauth, exclusão de conta | Google popup já existe no código, mas o provedor Google não está ativo nos projetos corporativos; ocultar/desabilitar botão até configurar; Apple já fica fora; limpar sessão/cache do navegador em logout/troca/exclusão | Mobile + Backend |
| Consentimento parental | `recordParentConsent` e `consent/current` server-owned; gate de analytics/notificações | Texto/versão D07 precisam incluir armazenamento no navegador, reCAPTCHA, logs do Hosting e ausência de Crashlytics; re-consentimento se a versão mudar | CTO + Founder/Jurídico + Mobile |
| App Check | `enforceAppCheck` em todas as callables; cliente já usa reCAPTCHA no web | Registrar Web App e provedor reCAPTCHA (v3 ou Enterprise) nos 3 projetos; chave pública em `APP_CHECK_RECAPTCHA_SITE_KEY`; segredo só no console; documentar no D07. Docs oficiais recomendam Enterprise para novas integrações; no Spark só há alguns scores e cota gratuita de 10 mil avaliações/mês | Backend + CEO (console) |
| Voz/TTS | `flutter_tts` já usa Web Speech API, escolhe voz pt-BR, espera lista assíncrona e usa rate 0.85 | Voz depende do navegador/SO, pode faltar pt-BR ou variar offline; testar Chrome/Edge/Safari/Firefox; manter texto visível e mensagem/fallback claro quando não houver voz; não introduzir TTS pago sem decisão de custo/LGPD | Mobile |
| Áudio e feedback | `audioplayers` toca WAVs sintetizados; háptico já é no-op no desktop/web | Navegadores bloqueiam áudio antes de gesto do usuário; testar desbloqueio no primeiro toque, narração e sons de acerto/erro em Safari/iOS e Chrome | Mobile |
| Notificações/push | T18 no servidor (missões diárias, fila, quiet hours) e chamada `ensureDailyMission` no dashboard | `MobileNotificationPlatform` é desligado no web; UI de avisos precisa de texto web; push web fica para F3: FCM web com chave VAPID, `firebase-messaging-sw.js`, backend aceitar `platform: 'web'` e payload webpush (hoje só aceita android/ios); no iOS Safari exige PWA instalada (16.4+) e permissão por gesto | Mobile + Backend |
| Compras/entitlement | Entitlement UID-wide (D08); paywall desabilitado sem preço inventado | Web não tem Play Billing; Stripe legado está aposentado e sem verificação validada; paywall web precisa dizer que assinatura é gerenciada no app Android/loja; cobrança web futura exige novo ADR, provedor, impostos e sandbox | CTO + Founder + Backend + Mobile |
| Crashlytics/analytics | Gate de consentimento T19 no app e servidor | Crashlytics não tem suporte web (`firebase_crashlytics 5.2.7`: Android/iOS/macOS); ocultar o switch e usar sink no-op no web; sem analytics por padrão; telemetria alternativa só depois com consentimento/D07 | Mobile + Backend |
| Offline/service worker | `SharedPreferences` (localStorage), fila local de lições, telas de erro; `flutter build web` gera o bundle | O service worker gerado pelo Flutter 3.47 só se auto-desregistra (deprecado); exige SW customizado versionado, cache do shell/assets/CanvasKit, fallback offline e atualização; Firestore web está sem persistência por padrão (`cloud_firestore_web 5.7.2`); IndexedDB só em F3 com multi-abas e limpeza | Mobile + Backend |
| Hospedagem/deploy | Firebase Hosting por projeto, HTTPS e CDN inclusos; deploy workflow já usa WIF | `backend/firebase.json` não tem bloco `hosting`; workflow atual só deploya rules/indexes/storage/functions; adicionar hosting, rewrites SPA, headers de cache/segurança e job de build web; Hosting cabe no Spark com cota, mas Functions exigem Blaze | Backend |
| Acessibilidade | `Semantics`, `AdaptivePage`, `reduceMotion` respeitado, testes de layout com escala de texto até 2.0 | Flutter Web renderiza em canvas: garantir árvore semântica, foco/teclado, leitor de tela (NVDA, VoiceOver, TalkBack web), zoom 200%, contraste e rótulos; meta WCAG 2.1 AA nas áreas de pais; SEO/SEO de conteúdo não é prioridade do app logado | Mobile |

## 3. Arquitetura e hospedagem

- **Cliente:** um projeto `lele/`; build web `flutter build web --release --no-web-resources-cdn --dart-define-from-file=config/firebase.<env>.json` (JS/CanvasKit no MVP). O `--no-web-resources-cdn` evita depender do CanvasKit no gstatic; o Firebase JS SDK ainda é injetado de `gstatic.com/firebasejs` pelo `firebase_core_web`, então o plano é self-hostar os módulos usados ou cacheá-los explicitamente no service worker, com CSP coerente.
- **Wasm:** adiado. O dry run local de 29/12/2026 apontou incompatibilidades em `flutter_tts_web`; além disso, skwasm multi-thread pede COOP/COEP, que exige cuidado para não quebrar popup de login Google.
- **Backend:** inalterado como fonte de verdade (Auth, Firestore, Rules, Functions em `southamerica-east1`, App Check). Nenhum modelo de dados novo no MVP web.
- **Hosting:** Firebase Hosting em cada projeto (`letrando-dev-app`, `letrando-staging-app`, `letrando-production`), com:
  - rewrite de todas as rotas para `/index.html` (URLs limpas de SPA);
  - cache imutável para assets com hash e `no-cache` para `index.html`, `manifest.webmanifest`, service worker e `version.json`;
  - headers de segurança: CSP compatível com scripts do Firebase/reCAPTCHA (ou self-host), `Strict-Transport-Security`, `X-Content-Type-Options`, `Referrer-Policy`, `Permissions-Policy`, `frame-ancestors 'none'`;
  - domínio customizado só depois de registrado e autorizado; dev/staging podem usar `*.web.app`/`*.firebaseapp.com`.
- **Configuração pública por ambiente:** adicionar aos `config/firebase.{dev,staging,production}.json` e ao `firebase.example.json` os campos públicos `FIREBASE_WEB_APP_ID`, `FIREBASE_WEB_API_KEY`, `FIREBASE_AUTH_DOMAIN` e `APP_CHECK_RECAPTCHA_SITE_KEY`, mantendo o validador fail-closed. Hoje os três configs são Android-only e o build real web falha com `FIREBASE_WEB_APP_ID ausente` (verificado).
- **CI/CD:** job web no CI para `flutter analyze`, `flutter test`, `flutter build web` (demo/emulador), validação de manifest/ícones/SW/headers e teste de fumaça estático; workflow de deploy ganha alvo `hosting` (e build web) somente depois de WIF, Environments e autorização. Nada dispara em push.

## 4. Requisitos PWA do MVP

| Requisito | Estado atual (29/12/2026) | Entrega W1 |
| --- | --- | --- |
| HTTPS | Hosting fornece HTTPS por padrão; nenhum deploy feito | Validar em dev/staging após autorização |
| Manifest | `web/manifest.json` com nome "lele", descrição de template, cores azuis e orientação `portrait-primary` | Nome/descrição pt-BR, `short_name`, `start_url`, `scope`, `display: standalone`, `theme_color`, ícones 192/512 e maskable, `orientation: any`, screenshots |
| Ícones/identidade | Ícones padrão do template | Gerar a partir de `store/app-icon-master.png`/arte oficial (mesmo pipeline do app) e conferir contraste/máscara |
| Service worker | `flutter_service_worker.js` de 784 bytes que se auto-desregistra; sem cache offline | SW customizado versionado: precache do shell e assets locais, cache-first para estáticos, network-first para navegação com fallback offline, atualização com aviso/recarga, sem interceptar Auth/Firestore/Functions |
| Instalável | Não atende (manifest/ícones/SW) | Atender critérios de instalabilidade do Chrome/Edge; instruções de "Adicionar à Tela de Início" no Safari iOS |
| Offline | Sem cache de app shell; Firestore web sem persistência por padrão | Abrir o shell offline e manter sessão/preferências locais; ações server-owned mostram estado offline claro; IndexedDB em F3 |
| Performance | `main.dart.js` ~1,1 MB minificado + CanvasKit; Firebase JS via gstatic | Medir carga em 4G/3G simulado, orçamento inicial, cache de assets; otimizar depois se necessário |
| Acessibilidade | Testes de layout em 12 tamanhos e escala 2.0; sem auditoria web | Semântica, teclado/foco, leitor de tela, zoom 200%, contraste, WCAG 2.1 AA nas áreas de pais |
| Navegadores | Nunca testado em navegador real nesta rodada | Matriz: Chrome/Edge atuais (Android, ChromeOS, Windows, macOS), Safari 16.4+ (iOS/iPadOS/macOS), Firefox atual desktop (melhor esforço) |

## 5. Segurança e LGPD

- **Mesma fronteira de confiança:** Rules e Functions continuam autorizando; o cliente web não escreve progresso, entitlement, consentimento nem perfis diretamente. `enforceAppCheck` vale para callables; a enforcement de Firestore/Storage no console continua gate separado (ADR 0004).
- **App Check web:** chave pública reCAPTCHA no config, segredo só no console; monitorar métricas de rejeição antes de enforcement em produção; nunca usar debug provider em release (validador já rejeita).
- **Sessão no navegador:** Firebase Auth persiste a sessão no navegador; em computador compartilhado pela família isso é sensível. Não usar "lembrar senha" do app; oferecer saída clara, e garantir que logout, troca de conta e exclusão limpem `SharedPreferences` (localStorage), caches do service worker e, quando houver IndexedDB, `clearIndexedDbPersistence` antes de trocar de UID.
- **Armazenamento local:** o app já guarda sessão/perfil selecionado, preferências e fila local de lições em `SharedPreferences` (localStorage no web). O MVP não liga IndexedDB do Firestore; quando ligar, precisa de limite de cache, multi-abas (`WebPersistentMultipleTabManager`) e limpeza por UID.
- **Headers/CSP:** Hosting com CSP restritiva, sem scripts inline desnecessários; self-host do Firebase JS ou allowlist de `gstatic.com`/reCAPTCHA; `frame-ancestors 'none'`; HSTS; sem PII/IDs infantis em URLs ou logs.
- **LGPD/D07 e ECA Digital:** atualizar a matriz D07 com: cookies/localStorage, Firebase Auth, IndexedDB (se ligado), reCAPTCHA/Google, logs de Hosting (IP/user-agent), FCM web (quando houver), retenção, exclusão e direitos do titular. A política de privacidade precisa ter URL pública (depende de domínio). A Lei 15.211/2025 (ECA Digital), em vigor desde 17/03/2026, alcança produtos voltados a crianças ou de acesso provável por elas e prevê supervisão parental, informações de risco, sinal de idade e ferramentas de limitação de uso; o founder/Jurídico precisa mapear o que se aplica ao web antes de lançamento público. Isto não é parecer jurídico.
- **Sem rastreamento por padrão:** Analytics continua desativado; Crashlytics fica desligado/oculto no web; nenhum SDK de analytics é adicionado no MVP.

## 6. Fases, MVP, esforço e dependências

Esforço em dias-dev de uma pessoa; estimativa preliminar, a confirmar com as avaliações do Backend e do Mobile, sem contar espera de terceiros.

### F0 — Fundação local (pode começar agora, sem billing)

Objetivo: deixar o build web confiável e testável localmente, sem tocar cloud.

- **Mobile (4–6 dias-dev):** shell `web/index.html` e manifest pt-BR/ícones reais; service worker customizado + fallback offline + atualização; remover/ocultar recursos não suportados no web (switch de Crashlytics, links de loja, texto de notificações, paywall); ocultar Google não configurado; testes de layout desktop/teclado/toque; smoke local em Chrome + emuladores.
- **Backend (2–3 dias-dev):** schema/validador de config web (`FIREBASE_WEB_*`, `APP_CHECK_RECAPTCHA_SITE_KEY`, exemplos e testes); bloco `hosting` no `firebase.json` com rewrites/headers e comando de preview local (Firebase Hosting emulator); job web no CI (build demo/emulador + checagens de manifest/SW/headers); auditoria de contrato/CORS das callables para origem web.
- **Pronto quando:** `flutter analyze` zero, 455+ testes Flutter verdes, build web demo/emulador reproduzível, shell passa em checagens de manifest/SW, fluxo local web (login emulador → consentimento → criança → lição) exercitado em Chrome com evidência, validador rejeita config web incompleta. Nada de cloud.

### F1 — MVP web/PWA em dev/staging (depende de decisões e console)

Objetivo: MVP gratuito ponta a ponta contra Firebase real em dev/staging e navegadores suportados.

- **Console/owner (fora do esforço):** registrar Web Apps nos três projetos e fornecer configs públicas web; decidir/habilitar Google ou manter oculto; domínios autorizados de Auth; App Check reCAPTCHA; Blaze vinculado + autorização de deploy; domínio e D07.
- **Mobile (8–12 dias-dev):** configs web fail-closed por ambiente; fluxo de auth/consentimento/exclusão no navegador; limpeza de sessão/cache em logout/troca/exclusão; TTS/áudio (fallback e gesto do usuário); matriz de navegadores e dispositivos (Chrome/Edge Android/desktop, Safari iOS/iPadOS/macOS, Firefox desktop); acessibilidade básica (semântica, teclado, foco, leitor de tela, zoom); testes E2E de regressão web.
- **Backend (4–6 dias-dev):** configs públicas e validação; Hosting config + deploy workflow com alvo hosting (pausado até autorização); headers/CSP/cache validados; E2E em staging com contas sintéticas, App Check e consentimento; documentação/runbook de deploy e rollback web.
- **Pronto quando:** fluxo completo (cadastro → verificação → consentimento → criança → avaliação → lição → recompensa → biblioteca → dashboard → exclusão) passa em staging nos navegadores Tier 1; PWA instalável e shell offline; headers/segurança conferidos; nenhuma compra/push/Crashlytics expostos; evidência sem PII.

### F2 — Publicação e hardening (depende do owner)

Objetivo: abrir ao público com domínio e conformidade.

- **Owner/Jurídico:** domínio registrado/DNS, textos D07/política/termos, revisão LGPD/ECA Digital, decisão grátis x pago.
- **Time (4–7 dias-dev):** domínio no Hosting + Auth + links de e-mail; deploy produção com aprovação; auditoria Lighthouse/PWA/offline/instalação; auditoria de acessibilidade; matriz manual final; runbook de incidente/rollback; monitoramento de erros de Hosting/Functions sem PII.
- **Pronto quando:** URL pública com HTTPS/domínio, textos aprovados, gate de privacidade acessível, deploy autorizado e rollback ensaiado, nenhum P0/P1 aberto.

### F3 — Evoluções (cada uma com decisão própria)

| Evolução | Esforço estimado | Depende de |
| --- | --- | --- |
| Push web (FCM web/VAPID, SW de messaging, backend aceitar `web`) | 4–6 dias-dev | Decisão de escopo, chave VAPID, D07, staging; iOS Safari 16.4+ instalado |
| Offline Firestore IndexedDB multi-abas + limpeza por UID | 3–5 dias-dev | D07/LGPD e testes de troca de conta |
| Telemetria de erro opt-in no web (alternativa ao Crashlytics) | 2–3 dias-dev | D07, escolha de ferramenta/custo |
| Cobrança web (Stripe ou outro) | 10–15 dias-dev + novo ADR | Founders: escopo pago, provedor, impostos, gate parental; billing/Blaze; sandbox |
| Wasm/performance/SEO | 3–5 dias-dev | Resolver `flutter_tts_web` ou trocar estratégia; avaliar COOP/COEP |

## 7. O que pode andar sem billing

- Todo o F0 no repositório: build web local/emulador, shell/manifest/SW, config/validador, CI web, Hosting emulator/preview, testes de layout/acessibilidade e fluxo com Firebase Emulator Suite (Auth, Firestore, Functions, Hosting).
- Em paralelo, sem custo de cloud: decisão de escopo, registro de domínio (custo de registrar fica com o founder), textos D07/Jurídico, revisão ECA Digital.
- **Sem autorização explícita do founder não fazemos:** criar billing, vincular Blaze, mexer no console, gerar chaves/segredos, fazer deploy ou publicar. Após autorização, registrar Web Apps e obter configs públicas/App Check no console é possível sem billing; o app real contra Functions só funciona com Blaze.

## 8. Decisões do founder e primeiro passo

| Decisão | Recomendação do CTO | Bloqueia |
| --- | --- | --- |
| Escopo grátis x pago | Web MVP grátis (módulo 1), sem compra no navegador; manter Premium UID-wide vindo do Android quando G3 existir | F1/F2 e texto do paywall |
| Domínio | Registrar domínio próprio antes de F2; usar `*.web.app` em dev/staging | Links de privacidade/e-mail, marca e confiança em produção |
| Billing/Blaze (`OR_BACR2_59`) | Resolver meio de pagamento, aprovar teto mensal (sugestão US$ 100/mês com alertas 50/80/100%) e autorizar vínculo aos 3 projetos/deploy | F1 staging real, deploy Hosting/Functions, App Check de produção |
| D07/Jurídico/ECA Digital | Aprovar textos, versão de consentimento, retenção, matriz de dados web e avaliação ECA Digital | F2 lançamento público e bump de consentimento |
| Console (Web Apps/App Check/Auth domains) | Autorizar o CEO/console a executar o runbook web e entregar apenas dados públicos | F1 |
| Google no web | MVP só e-mail/senha; ocultar botão Google até habilitar OAuth/domínios | Não bloqueia o MVP; decisão de produto |

**Primeiro passo do time (F0, sem billing):**

1. **Mobile:** abrir branch/PR de fundação web/PWA com shell/manifest/SW customizado, correções de UI web e testes locais, sem cloud.
2. **Backend:** abrir branch/PR de config/validador web, bloco Hosting (preview local) e job web no CI, sem deploy.
3. **CTO:** consolidar os PRs de F0, registrar evidências em `docs/evidence/` e levar ao founder as decisões da tabela acima.
4. **CEO/Founder:** responder escopo, domínio, D07 e billing; com billing resolvido, executar o registro dos Web Apps/App Check e autorizar o deploy de dev/staging.

## 9. Evidências locais desta avaliação (29/12/2026)

- `flutter build web --dart-define=USE_FIREBASE=true --dart-define=USE_EMULATOR=true` → sucesso em 33,2 s; `build/web/main.dart.js` com ~1,1 MB; aviso de dry run Wasm em `flutter_tts_web`; `build/web/flutter_service_worker.js` com 784 bytes que se auto-desregistra e aviso de service worker deprecado no `flutter_bootstrap.js`.
- `dart tool/verify_firebase_config.dart --config=config/firebase.dev.json --platform=web --environment=dev` → falha esperada `FIREBASE_WEB_APP_ID ausente ou incompatível com plataforma/projeto.`
- `lele/web/manifest.json` e `index.html`: metadados/cores/ícones de template ainda.
- `cloud_firestore_web 5.7.2`: comentário no código-fonte "default for web is no persistence".
- `firebase_crashlytics 5.2.7`: `pubspec.yaml` declara apenas Android, iOS e macOS.
- `backend/functions/src/notifications/device_registration.ts`: só aceita `platform` `android` ou `ios`.
- `backend/firebase.json`: sem bloco `hosting`; `.github/workflows/deploy-backend.yml` sem deploy de Hosting.
- Docs oficiais (18/12/2026): App Check web com reCAPTCHA v3/Enterprise (Enterprise recomendado para novas integrações; 10 mil avaliações/mês gratuitas; Spark limita scores); Firebase Hosting tem cota gratuita no Spark, Cloud Functions exigem Blaze; Lei 15.211/2025 (ECA Digital) em vigor desde 17/03/2026.
