# T19 — Crashlytics com consentimento parental (local, 2026-12-19)

Status: **cliente integrado e validado localmente**. Coleta desligada por
padrão, ativada somente por consentimento parental vigente de `analytics`, sem
dados de criança. A ingestão no console/staging, o upload de símbolos de release
e a validação em aparelho físico continuam gates posteriores.

## O que mudou

- `firebase_crashlytics` `5.2.7` (Compatível com `firebase_core` `4.13.0`),
  plugins Android `com.google.gms.google-services` `4.6.0` e
  `com.google.firebase.crashlytics` `3.0.8`.
- Coleta nativa desligada por padrão:
  - Android: `firebase_crashlytics_collection_enabled=false` no manifesto.
  - iOS: `FirebaseCrashlyticsCollectionEnabled=false` no `Info.plist`.
- Contrato único com o Backend em `users/{uid}/consent/current`: somente ativa
  com `schemaVersion=1`, `uid` igual ao autenticado, `textVersion` atual,
  `acceptedAt` presente e `purposes.analytics=true`. O `trackServerEvent` do
  Backend usa o mesmo predicado e vira no-op quando o consentimento falha.
- A tela **Configurações da conta** ganhou a seção **Privacidade e
  diagnóstico** com o interruptor **Enviar relatórios de erro**, desligado por
  padrão. Ao ativar/desativar, o app reenvia `recordParentConsent` com
  `textVersion`, `purposes` completo (preservando `notifications` e `marketing`)
  e `origin=parent_app`; não cria texto legal novo.
- O gate reage a login/logout, troca de conta, consentimento revogado e retorno
  do app ao primeiro plano. Ao perder o consentimento, desliga a coleta e remove
  relatórios ainda não enviados; na troca de conta também descarta relatórios da
  conta anterior. Enquanto o consentimento está carregando, a coleta fica
  desligada sem apagar relatórios pendentes.
- Erros fatais do Flutter e erros assíncronos não tratados só são enviados
  enquanto o gate está ativo. O app não define `userIdentifier`, chaves custom,
  logs do Crashlytics nem eventos novos de analytics. O Firebase Analytics
  continua desligado no manifesto.
- Botão de crash simbólico só existe em build debug compilado com
  `--dart-define=CRASHLYTICS_SMOKE_CRASH=true`, visível apenas com
  consentimento de analytics ativo.

## Contrato e fluxo

```text
auth + consent/current (servidor)
            |
            v
  decisão fail-closed do gate
   | unknown          | sem login / sem analytics | analytics=true
   v                  v                           v
 desliga            desliga + apaga fila         liga Crashlytics
 (mantém fila)      local de não enviados        (sem user ID/keys/logs)
```

## Campos para o Data Safety (rascunho para CTO/Jurídico)

Fonte das características automáticas do SDK: documentação oficial
[Prepare for Google Play's data disclosure](https://firebase.google.com/docs/android/play-data-disclosure)
e [Privacidade e segurança no Firebase](https://firebase.google.com/support/privacy).
Este rascunho não foi enviado ao Play Console.

| Categoria Play (Data Safety) | Dados | Coleta | Obrigatório? | Observações |
| --- | --- | --- | --- | --- |
| App info and performance > Crash logs | Stack traces, estado do app no erro, mensagem/tipo de exceção, sinal fatal, timestamp | Coletado após opt-in | Opcional (opt-in no app) | Usado para diagnosticar falhas e melhorar estabilidade; não inclui dados de criança |
| App info and performance > Diagnostics | Modelo do aparelho, fabricante, arquitetura de CPU, versão do Android, versão do app, RAM/espaço em disco, orientação, app em segundo plano, sensores técnicos disponíveis | Coletado após opt-in | Opcional | Metadados técnicos do dispositivo no momento do erro |
| Device or other IDs > Device or other IDs | Crashlytics Installation UUID, Firebase Installation ID (FID) e session ID aleatório | Coletado após opt-in | Opcional | Identificadores técnicos de instalação/sessão; não é ID de publicidade nem UID do responsável |

- **Não coletado pelo app via Crashlytics:** nome, e-mail, UID do responsável,
  nome/apelido/idade/avatar da criança, IDs de criança, progresso, respostas de
  atividades, localização, contatos, anúncios ou Advertising ID.
- **Compartilhamento:** Google/Firebase atua como operador de serviço; Jurídico
  deve confirmar a marcação de compartilhamento no formulário.
- **Segurança:** dados em trânsito criptografados pelo SDK; retenção do provedor
  para stack traces/identificadores associados é de 90 dias antes do início da
  remoção dos sistemas ativos e de backup (fonte oficial Firebase). A retenção
  do D07 no app ainda depende de aprovação do Jurídico/founder.
- **Exclusão:** o responsável pode desativar no app a qualquer momento; o app
  desliga a coleta e apaga relatórios ainda não enviados. O pedido de exclusão
  de conta já existente no app continua sendo o fluxo de exclusão de conta;
  confirmar no Jurídico como declarar a exclusão de relatórios já recebidos.
- **Finalidade sugerida:** App functionality (diagnóstico de falhas) e, se o
  CTO/Jurídico entenderem necessário, Analytics para métricas de estabilidade.
  Não há anúncios nem venda de dados.

## Evidência local

| Item | Resultado |
| --- | --- |
| `flutter analyze` | zero issues |
| `flutter test` | **422 testes passando** (inclui `test/crash_reporting_test.dart`, `test/crash_reporting_settings_test.dart` e novos casos em `test/parent_consent_test.dart`) |
| Build Android debug | `flutter build apk --debug --dart-define=USE_FIREBASE=true --dart-define=USE_EMULATOR=true` com JDK 21: sucesso |
| APK local | `lele/build/app/outputs/flutter-apk/app-debug.apk` (fora do git; 165 MB; SHA-256 `ab29eac8c3294c19838b9efa34f648aec1fba38155f9f42f73dd137f254fec01`) |
| Manifesto mesclado | `firebase_crashlytics_collection_enabled=false` e `firebase_analytics_collection_enabled=false` presentes; permissões mescladas idênticas à `main` (declaradas pelo app: `INTERNET` e `POST_NOTIFICATIONS`; transitivas de plugins já existentes: `ACCESS_NETWORK_STATE`, `WAKE_LOCK`, `VIBRATE`, `USE_BIOMETRIC`, `USE_FINGERPRINT`, `BILLING`, `C2DM RECEIVE`, `READ_GSERVICES`) |
| Crash simbólico | Testes com sink falso cobrem: coleta inicia desligada; `crashForSmokeTest()` retorna falso antes do consentimento e chama o sink só depois de ativar; erros do Flutter/plataforma só são encaminhados com o gate ativo; revogação e troca de conta desligam e apagam fila |
| Privacidade estática | Teste garante que a fronteira do Crashlytics não expõe `setUserIdentifier`, `setCustomKey` nem `.log(` |

### Limites desta rodada

- Não houve execução em emulador/aparelho nesta rodada (nenhum AVD ou device
  conectado) nem envio ao console Crashlytics: a validação nativa de crash e o
  dashboard ficam para staging/cloud com App Check e aparelho físico.
- O upload de símbolos de release/ofuscação (`firebase crashlytics:symbols:upload`
  quando aplicável) e a validação do AAB dependem da configuração de produção,
  keystore e projeto staging/produção.
- Texto final do opt-in e matriz de retenção/exclusão do D07 continuam com
  Jurídico/founder; o texto atual da tela descreve os dados técnicos enviados,
  sem substituir a política de privacidade.

## Arquivos principais

- `lele/lib/core/crash_reporting/crash_reporting.dart`
- `lele/lib/core/consent/parent_consent.dart`
- `lele/lib/features/settings/presentation/account_settings_screen.dart`
- `lele/lib/app/app.dart`
- `lele/test/crash_reporting_test.dart`
- `lele/test/crash_reporting_settings_test.dart`
- `lele/test/parent_consent_test.dart`
- `lele/android/app/src/main/AndroidManifest.xml`, `lele/android/settings.gradle.kts`, `lele/android/app/build.gradle.kts`, `lele/ios/Runner/Info.plist`, `lele/pubspec.yaml`, `lele/pubspec.lock`
