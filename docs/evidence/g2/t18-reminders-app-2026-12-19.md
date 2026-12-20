# T18 app — missão diária, consentimento de lembretes e deep link (local, 2026-12-19)

Status: **app alinhado ao contrato do T18 backend** (`85fafec`, PR #24
mesclado). A entrega é local e testada; push FCM real, quiet hours fim a fim em
staging e aparelho físico continuam gates posteriores. Sem deploy, billing ou
console.

## O que mudou

### 1. Missão diária ao carregar o dashboard

- O dashboard monta `DailyMissionSync`, que chama a callable
  `ensureDailyMission` com `{ "childId": "<id>" }` para cada criança do
  responsável enquanto o dashboard está aberto.
- A resposta `{ mission: {...} | null }` é validada em `DailyMission`
  (`localDate`, `lessonId`, `timezone`, `status`, `preferredTime`, `sendAt`,
  `windowEndsAt`). Sem lição publicada/acessível o servidor devolve
  `mission: null` e nenhum lembrete é agendado.
- A chamada é idempotente e fica em cache no Riverpod por criança enquanto o
  dashboard está montado; ao voltar do segundo plano o app invalida o provider
  para garantir a missão do dia corrente.
- Falha de rede, consentimento ou conta trocada no meio da chamada não quebra
  o dashboard e não vaza a missão para outra conta. Em modo local não há
  chamada Firebase.
- O cliente não escreve `dailyMissions`; as Rules continuam somente leitura
  para o responsável.

### 2. Consentimento `notifications=true` ao optar por lembretes

- Ao ativar **Ativar avisos neste aparelho** (ou ligar uma categoria que estava
  desligada), o app carrega o consentimento atual e reenvia
  `recordParentConsent` com `textVersion` atual, `origin=parent_app` e o mapa
  completo de finalidades, mudando somente `notifications` para `true` e
  preservando `analytics` e `marketing`.
- Se o consentimento base estiver pendente ou a gravação falhar, o app não
  marca o aparelho como ativo, não pede token FCM e não registra dispositivo;
  o servidor também falha fechado sem `purposes.notifications=true`.
- Após gravar, o provider de consentimento é invalidado; o toggle de
  relatórios de erro (analytics) continua preservando o `notifications` atual.
- Recusa da permissão do sistema continua não bloqueando o app; o modo local
  de demonstração não chama Firebase.

### 3. Preferências atuais e horário silencioso no servidor

- O app continua usando as preferências existentes
  `dailyReminder`, `preferredTime` e `timezone`; nenhum campo novo foi criado.
  O documento mantém as demais chaves exigidas pelas Rules atuais
  (`achievement`, `weeklyReport`, `subscription`, `marketing`) e envia
  `updatedAt` do servidor.
- Salvar `preferredTime` ou `timezone` dispara o trigger
  `onNotificationPreferencesUpdated` no backend, que reagenda a fila do dia.
- O horário silencioso **21:00–06:59** e a revalidação de missão, conclusão,
  acesso e consentimento são política do servidor. O app apenas informa o
  limite na tela de avisos, sem calcular quiet hours nem prometer entrega.

### 4. Deep link autenticado

- Tocar em um aviso abre `/dashboard` quando o responsável está autenticado e
  `/login` quando não está; depois do login o fluxo continua para o dashboard.
- A fronteira de autenticação foi separada em `authRedirectFor` (pura e
  testável) e o destino do aviso em `notificationOpenLocation`; rotas
  protegidas continuam negando visitante deslogado.

## Evidência local

| Item | Resultado |
| --- | --- |
| Base | `85fafec` (main com T18 backend mesclado) |
| `flutter analyze` | zero issues |
| `flutter test` | **443 testes passando** (de 422 na base), incluindo `test/daily_mission_test.dart`, `test/auth_redirect_test.dart`, novos casos em `test/notification_flow_test.dart` e `test/parent_consent_test.dart` |
| Build Android debug | `flutter build apk --debug --dart-define=USE_FIREBASE=true --dart-define=USE_EMULATOR=true` com JDK 21: sucesso |
| APK local | `lele/build/app/outputs/flutter-apk/app-debug.apk` (fora do git; 165 MB; SHA-256 `df5565ba24dd4bbacb436652969c7c7ae85a8a7e8aaacf2c4c051b814de64eea`) |
| Cobertura de consentimento | opt-in grava `notifications=true` preservando `analytics`/`marketing`; falha e consentimento pendente mantêm aparelho desligado, sem token/registro; troca de conta durante gravação não salva preferências da conta antiga; alterar só horário/fuso não grava consentimento |
| Cobertura de missão | payload `{childId}`; parsing de missão e `mission: null`; payload malformado não lança; deslogado não chama; resposta tardia de outra conta é descartada; dashboard sincroniza uma vez por criança e engole falha sem quebrar |
| Cobertura de deep link | aviso com sessão abre `/dashboard`; sem sessão abre `/login`; redirecionamentos de rotas protegidas e verificação de e-mail preservados |
| Copy de quiet hours | tela de avisos mostra o limite 21h–6h59 no fuso escolhido, sem lógica de bloqueio no cliente |

### Limites desta rodada

- Sem aparelho físico/emulador Android conectado nesta rodada: não houve
  entrega real de FCM, abertura do app a partir de push encerrado nem
  verificação visual de quiet hours em staging.
- A validação ponta a ponta com Functions emuladas/cloud, App Check e
  agendador (`sendDailyReminders`) depende de staging/cloud e aparelho físico.
- Texto legal final do opt-in e retenção D07 continuam com Jurídico/founder; o
  app registra o consentimento e exibe orientação simples, sem criar política
  nova.
- Não houve deploy, billing, console ou publicação.

## Arquivos principais

- `lele/lib/features/missions/domain/daily_mission.dart`
- `lele/lib/features/missions/data/daily_mission_repository.dart`
- `lele/lib/features/missions/application/daily_mission_providers.dart`
- `lele/lib/features/missions/presentation/daily_mission_sync.dart`
- `lele/lib/core/consent/parent_consent.dart`
- `lele/lib/features/notifications/application/notification_controller.dart`
- `lele/lib/features/notifications/presentation/notification_settings_screen.dart`
- `lele/lib/app/app.dart`, `lele/lib/app/router/app_router.dart`
- `lele/lib/features/dashboard/presentation/dashboard_screen.dart`
- `lele/test/daily_mission_test.dart`, `lele/test/auth_redirect_test.dart`, `lele/test/notification_flow_test.dart`, `lele/test/parent_consent_test.dart`
