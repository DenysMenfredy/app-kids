# ADR 0029 — Web + PWA como segundo canal do Letrando

Date: 2026-12-29 · Status: aceito pelo CTO para planejamento e execução local;
publicação e decisões comerciais dependem do founder (ver "Decisões abertas")

## Contexto

Em 29/12/2026 o founder pediu o lançamento de uma versão web e PWA do
Letrando, além do app Android. O ADR 0019 definia o MVP como Android-first
(Google Play) e o ADR 0017 aposentou a aquisição externa (web checkout Stripe)
em favor de compras nativas nas lojas. O pedido não pede iOS: pede um canal
web/PWA instalável.

Estado do repositório em `main` (`7b7cb7d`, PRs #22 a #29):

- App Flutter 3.47.4 com 18 telas, 7 módulos, 37 lições, 148 atividades, 6
  histórias, 6 livros, 455 testes; backend Firebase (Functions, Firestore,
  Auth) com T18/T19/T20 prontos em código e testes locais.
- Projetos corporativos `letrando-dev-app`, `letrando-staging-app` e
  `letrando-production` em Firebase Spark, Auth e-mail/senha ativo, Analytics
  desativado. Billing/Blaze não vinculados (erro `OR_BACR2_59` em 27/12/2026),
  nada deployado, domínio não registrado, D07/Jurídico e escopo grátis x pago
  pendentes.
- O código já tem parte do caminho web: `kIsWeb` no App Check (reCAPTCHA),
  rate e espera de vozes no TTS web, login Google por popup, Google Identity
  nativo fora do web, notificações ocultas no web e campos
  `FIREBASE_WEB_*`/`APP_CHECK_RECAPTCHA_SITE_KEY` no validador.
- Evidência local de 29/12/2026: `flutter build web` em modo
  demo/emulador compila (`main.dart.js` com ~1,1 MB, build de 33,2 s). O
  build real falha fechado por falta dos campos web em
  `config/firebase.dev.json` (`FIREBASE_WEB_APP_ID ausente`). O shell web
  ainda é o padrão do template (título "lele", descrição "A new Flutter
  project", cores azuis), o `flutter_service_worker.js` gerado tem 784 bytes
  e se auto-desregistra (o service worker embutido do Flutter está
  deprecado), o Firestore web está sem persistência por padrão
  (`cloud_firestore_web 5.7.2`), o Crashlytics não tem plataforma web
  (`firebase_crashlytics 5.2.7`: Android/iOS/macOS), o registro de
  notificações só aceita `android`/`ios` e o paywall está desabilitado e
  anuncia compra apenas por Google Play/App Store.

## Decisão

1. **Um único código Flutter, dois clientes.** O canal web/PWA usa o mesmo
   projeto `lele/` compilado para web e o mesmo backend Firebase, sem reescrever
   a UI em outro framework neste MVP. Um app React/Next separado só reutilizaria
   o backend e duplicaria telas, regras de consentimento, navegação e testes;
   fica rejeitado para o MVP e só voltaria à mesa se performance, acessibilidade
   ou SEO provarem o Flutter Web inadequado.
2. **Backend continua sendo a autoridade.** Auth, consentimento parental,
   perfis infantis, progresso, recompensas, entitlement e App Check continuam
   server-owned. O ADR 0019 continua valendo para o caminho Android/Google Play
   (G1–G3) e o iOS segue fora; o ADR 0017 continua valendo para compras: o web
   nasce sem aquisição e sem checkout externo.
3. **Escopo do MVP web/PWA (W1):** experiência de aprendizagem gratuita
   (módulo 1 e livros gratuitos conforme política atual), login
   e-mail/senha, consentimento parental, perfis, avaliação, lições, biblioteca,
   painel dos pais e exclusão de conta. Google Sign-In no web só entra depois
   de habilitar o provedor e os domínios autorizados; até lá o botão fica
   oculto ou desabilitado com mensagem clara. Compra, push web, Crashlytics e
   analytics ficam fora do MVP.
4. **Entitlement UID-wide (D08) preservado.** Quando o G3 Android existir, um
   Premium comprado no Android desbloqueia o mesmo UID no web. Usuário só-web
   permanece no módulo gratuito até uma decisão futura de cobrança web. Nova
   cobrança web (Stripe ou outro provedor) exige ADR próprio, verificação
   server-side, gate parental, impostos/consumidor e testes em sandbox.
5. **PWA de verdade, não só aba do navegador.** O MVP entrega HTTPS via
   Firebase Hosting, manifest pt-BR com ícones corretos, service worker
   customizado e versionado para cache do shell e dos assets, fallback offline
   e fluxo de atualização. O build usa CanvasKit/JS com recursos próprios
   (`--no-web-resources-cdn`) e trata o carregamento do Firebase JS SDK
   (hoje via gstatic) por self-host ou cache explícito. Wasm fica para depois:
   o dry run atual acusa incompatibilidades no `flutter_tts_web`.
6. **Offline honesto no MVP.** O service worker garante abrir o app e a última
   sessão/preferências locais; conteúdo e ações autoritativas (iniciar/entregar
   lição, recompensa, avaliação, compras) continuam exigindo servidor. A
   persistência IndexedDB do Firestore web fica desligada no MVP e só entra em
   fase posterior, com multi-abas e limpeza em logout/troca de conta/exclusão,
   após revisão de D07/LGPD.
7. **Segurança e privacidade iguais às do app.** Mesmas Rules e Functions com
   `enforceAppCheck`; App Check web com reCAPTCHA (v3 ou Enterprise, chave
   pública no config, segredo só no console); CSP e headers de segurança no
   Hosting; nenhum PII/ID infantil em URL; logout, troca de conta e exclusão
   limpam sessão, preferências e caches do navegador; sem Crashlytics no web e
   sem analytics por padrão. reCAPTCHA, armazenamento local, logs do Hosting e
   eventuais cookies entram na matriz D07 e na política de privacidade.
8. **LGPD e ECA Digital entram no gate de publicação.** D07 precisa cobrir
   armazenamento no navegador, reCAPTCHA/Google, logs de Hosting, retenção e
   exclusão, além dos requisitos de produto voltado a crianças (Lei
   15.211/2025, em vigor desde 17/03/2026: supervisão parental, informações de
   risco, idade etc.). O CTO não substitui avaliação jurídica; sem texto e
   domínio aprovados não há lançamento público.
9. **Compatibilidade definida.** Alvo primário: Chrome/Edge atuais em Android,
   ChromeOS, Windows e macOS; Safari 16.4+ em iPadOS/iOS e macOS; Firefox atual
   em desktop como melhor esforço. Sem suporte a navegadores antigos sem WebGL.
   Teclado, foco, leitor de tela e zoom 200% entram na meta de acessibilidade
   (WCAG 2.1 AA nas áreas de pais).
10. **Hospedagem e entrega.** Firebase Hosting por ambiente, com rewrite SPA
    para `index.html`, cache longo para assets versionados e `no-cache` para
    HTML/manifest/service worker. O Hosting tem cota gratuita no Spark, mas o
    app real depende de Functions, que exigem Blaze; o deploy só ocorre após
    billing e autorização explícita do founder. O workflow de deploy atual não
    publica Hosting e precisa de alvo próprio.

## Fases e esforço (estimativa, sem compromisso de calendário)

Detalhamento em `docs/planning/plano-web-pwa.md`.

| Fase | Escopo | Esforço estimado | Pode andar sem billing? |
| --- | --- | --- | --- |
| F0 — Fundação local | Shell/manifest pt-BR, service worker offline, config web fail-closed, correções de UI web, CI web, testes locais/emulador | 6–9 dias-dev (Mobile 4–6, Backend 2–3) | Sim |
| F1 — MVP web/PWA | Configs públicas web, App Check reCAPTCHA, Hosting e deploy autorizado, fluxo E2E, limpeza de sessão/cache, TTS/áudio e matriz de navegadores, noções de acessibilidade | 12–18 dias-dev adicionais (Mobile 8–12, Backend 4–6) | Parcial: código e emulador sim; console/deploy/Blaze não |
| F2 — Publicação | Domínio próprio, D07/legal/ECA Digital, staging e produção, auditoria PWA/acessibilidade, runbook e rollback | 4–7 dias-dev + pendências do owner | Não para publicar |
| F3 — Evoluções | Push web (4–6), IndexedDB offline (3–5), erro telemetria opt-in (2–3), cobrança web (10–15, novo ADR), Wasm/performance (3–5) | 22–34 dias-dev se tudo for aprovado | Itens específicos dependem de billing/console/decisão |

Total F0–F2: cerca de 22–34 dias-dev, ou 2–3 semanas de calendário com Mobile
e Backend em paralelo depois de destravadas as decisões do founder e o console.

## Decisões abertas (founder)

- **Escopo grátis x pago:** confirmar web MVP somente grátis (recomendado) ou
  condicionar o lançamento ao G3 pago; definir se e quando haverá cobrança web.
- **Domínio:** registrar domínio e definir DNS/URLs de privacidade e links de
  e-mail; até lá, dev/staging usam subdomínios `web.app`/`firebaseapp.com`.
- **Billing/Blaze:** resolver `OR_BACR2_59`, aprovar teto mensal (recomendação:
  US$ 100/mês com alertas em 50/80/100%, sem promessa de corte automático) e
  autorizar o vínculo aos três projetos e o primeiro deploy.
- **D07/Jurídico:** aprovar textos, versão de consentimento, retenção/exclusão,
  matriz de armazenamento no navegador/reCAPTCHA/logs e avaliação ECA Digital.
- **Console:** autorizar o registro dos Web Apps nos três projetos Firebase,
  chaves públicas web, App Check reCAPTCHA e domínios autorizados de Auth.
- **Google no web:** decidir se entra no MVP (exige habilitar provedor OAuth e
  origens autorizadas) ou se o botão fica oculto até depois.

## Consequências

- O caminho Android-first G1–G3 não é bloqueado nem redefinido; o web tem
  ondas e gate próprios (W0/W1/W2).
- O ADR 0017 continua válido para Mobile; o botão de compra no web fica
  desabilitado e o texto do paywall precisa deixar claro que assinatura ativa
  é gerenciada no app Android/loja.
- Nada de billing, console, segredo, deploy ou publicação é executado por este
  ADR; a execução de F0 pode começar localmente assim que o plano for aceito.
- O primeiro passo é F0 (Mobile + Backend em paralelo) e, em paralelo, o
  founder destravar billing, domínio, D07 e escopo.
