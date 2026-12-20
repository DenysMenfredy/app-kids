# Hardening de release Android (local, 2026-12-19)

Status: **hardening implementado e validado localmente; AAB/APK de produção
gerados apenas com chave de teste efêmera**. Keystore real e segredos dos
GitHub Environments `staging`/`production`, upload de símbolos ao Crashlytics e
validação em aparelho físico continuam gates do founder/CTO. Sem deploy,
billing, console ou Play Console.

Base: `main` em `5fe51ee` (PR #27 mesclada). Branch: `chore/release-hardening`.
Commits: `f22ee54` (versão `+N`), `b9c4eaf` (falha clara sem config/keystore),
`6f399ff` (manifesto/permissões), `180fc69` (AAB/APK, símbolos e workflow) e o
commit desta evidência. Nenhum segredo, keystore ou build artifact foi
versionado.

## 1. Versão única `pubspec.yaml` (`+N`)

- `lele/pubspec.yaml` passou de `0.1.0` para `0.1.0+1`. O `versionName` é
  `0.1.0` e o `versionCode` é `1` para debug, profile, release, staging e
  production; não há flavors com versões divergentes.
- `lele/tool/verify_build_version.dart` exige
  `MAJOR.MINOR.PATCH+BUILD` com `BUILD` inteiro positivo e no limite do Google
  Play (`2100000000`). O Gradle executa `verifyBuildVersion` em `preBuild` para
  todo build e falha se o valor passado pelo Flutter divergir do `pubspec.yaml`
  (inclusive tentativa de `--build-name`/`--build-number` em um ambiente só),
  se faltar `+N` ou se o número for inválido.
- No push de tag `v*`, o workflow de release valida que a tag é
  `v<versionName>` (ex.: `v0.1.0`). Cada novo upload à Play deve incrementar
  `+N` no `pubspec.yaml` antes de gerar a tag/build.
- Testes: `lele/test/build_version_test.dart` cobre parsing, `+N` ausente/zero,
  limite Play, divergência entre pubspec e Gradle e o próprio `pubspec.yaml`.

## 2. Configuração e assinatura fail-closed

- `lele/android/app/build.gradle.kts` removeu o fallback para a chave de debug.
  Sem `android/key.properties` completo (ou com keystore ausente/vazia), a task
  `verifyReleaseSigning`, ligada a `preReleaseBuild`, falha antes de empacotar
  com a lista do que falta e instrução para `lele/README.md > Releasing on
  Android`. Debug/profile continuam sem precisar da upload key.
- A task `verifyBuildVersion` roda antes de todos os builds. O validador de
  Firebase existente ganhou mensagem acionável para release sem config,
  indicando `--dart-define-from-file=config/firebase.<APP_ENV>.json` e a cópia
  de `config/native/<APP_ENV>/google-services.json` para
  `android/app/google-services.json`.
- `.github/workflows/release-android.yml` agora:
  - roda `flutter analyze` além de `flutter test`;
  - valida arquivos públicos/nativos do ambiente antes de copiar;
  - faz preflight dos quatro segredos de assinatura e falha nomeando cada
    ausente (sem imprimir valores);
  - continua sem fallback: configuração incompleta falha o build;
  - documenta que os quatro segredos de upload pertencem aos dois GitHub
    Environments (`staging` e `production`), com custódia do founder.
- Testes locais de falha:
  - `flutter build apk --release` sem config: `verifyReleaseFirebase` falha com
    "Release exige Firebase real: use --dart-define-from-file=..."
  - `flutter build apk --release --dart-define-from-file=config/firebase.staging.json`
    com nativo staging e sem keystore: `verifyReleaseSigning` falha com
    "Build release bloqueado: assinatura de upload ausente ou incompleta
    (android/key.properties não encontrado)... Não existe fallback para a
    chave de debug."
  - `key.properties` parcial apontando para keystore inexistente: falha listando
    `keyAlias`, `keyPassword` e o arquivo ausente.
  - `dart tool/verify_build_version.dart --name=0.1.0 --code=2` contra
    `0.1.0+1`: falha por versão incoerente.

## 3. Manifesto mesclado e permissões

- `lele/android/app/src/main/AndroidManifest.xml`:
  - `android:allowBackup="false"`;
  - `android:usesCleartextTraffic="false"` (o bloqueio de cleartext do release
    continua sem `networkSecurityConfig`; debug/profile mantêm a política local
    de emuladores);
  - remove com `tools:node="remove"` as permissões `USE_BIOMETRIC` e
    `USE_FINGERPRINT`, herdadas de `androidx.credentials` →
    `androidx.biometric` via `google_sign_in`/`firebase_auth`, sem fluxo de
    biometria ou passkey no app;
  - mantém os meta-data `firebase_messaging_auto_init_enabled=false`,
    `firebase_analytics_collection_enabled=false` e
    `firebase_crashlytics_collection_enabled=false`.
- `lele/tool/audit_android_manifest.dart` audita o manifesto mesclado (debug no
  CI, release no workflow de release) contra allowlist fechada, bloqueia
  permissões sensíveis (Advertising ID, localização, câmera, microfone,
  contatos, telefone/SMS, armazenamento/mídia, overlay, `QUERY_ALL_PACKAGES`,
  `REQUEST_INSTALL_PACKAGES`, `GET_ACCOUNTS`), exige as três flags de coleta
  `false`, `allowBackup=false` e, em release, sem `debuggable`, sem cleartext e
  sem `networkSecurityConfig`. Qualquer permissão nova fora da allowlist falha
  o CI até revisão explícita.
- Permissões efetivas no APK/merged release (9):

| Permissão | Origem | Motivo / decisão |
| --- | --- | --- |
| `android.permission.INTERNET` | app | Firebase Auth/Firestore/Functions e conteúdo |
| `android.permission.POST_NOTIFICATIONS` | app | aviso de lembretes no Android 13+, solicitado só após opt-in dos pais |
| `android.permission.ACCESS_NETWORK_STATE` | `firebase_messaging` | entrega/registro de push |
| `android.permission.WAKE_LOCK` | `firebase_messaging` | entrega de push com aparelho em repouso |
| `android.permission.VIBRATE` | `flutter_local_notifications` | alerta local de notificação |
| `com.android.vending.BILLING` | `in_app_purchase` / Play Billing | fluxo de compras previsto (G3); nenhuma compra/cobrança executada |
| `com.google.android.c2dm.permission.RECEIVE` | `firebase_messaging` | recebimento de mensagens FCM |
| `com.google.android.providers.gsf.permission.READ_GSERVICES` | `recaptcha` (artefato transitivo de Auth/App Check) | permissão normal residual do SDK; release do app usa Play Integrity explicitamente |
| `br.com.lele.lele.DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION` | `androidx.core` | permissão de assinatura interna do AndroidX |

- `USE_BIOMETRIC` e `USE_FINGERPRINT` não aparecem mais no merged
  debug/release. Nenhum dos manifestos fonte tem `usesCleartextTraffic="true"`.
- Evidência local: auditoria passou no merged debug (`9 permissões`, flags
  desligadas, `allowBackup=false`) e no merged release (`9 permissões`,
  `allowBackup=false`, `cleartext=false`, sem `networkSecurityConfig`).
- Testes: `lele/test/android_manifest_audit_test.dart` cobre allowlist,
  permissões sensíveis, flags de coleta, release sem cleartext/rede de emulador
  e manifesto fonte.

## 4. AAB, APK e símbolos de crash

### Preparo no repositório

- `lele/tool/verify_android_release.sh` (executável) valida:
  - AAB existente, zip íntegro e assinatura JAR verificada por `jarsigner`
    (aceita certificado self-signed de upload key, sem exigir cadeia pública);
  - APK assinado via `apksigner verify --print-certs`;
  - `applicationId=br.com.lele.lele`, `versionName`/`versionCode` iguais ao
    `pubspec.yaml`;
  - imprime as permissões efetivas do APK e o SHA-256 do certificado.
- O upload automático de mapping nativo do Crashlytics
  (`uploadCrashlyticsMappingFileRelease`) ficou **desligado por padrão** no
  Gradle para builds locais (evita contato acidental com o console). O workflow
  de release ativa com
  `ORG_GRADLE_PROJECT_firebaseCrashlyticsUploadMapping=true`.
- O workflow de release compila AAB e APK com `--obfuscate
  --split-debug-info=build/symbols/{aab,apk}`, audita o manifesto release,
  executa `verify_android_release.sh`, guarda os `.symbols` como artefato e,
  após autenticação WIF e somente quando há distribuição/tag, envia os símbolos
  Dart com `firebase crashlytics:symbols:upload --app=<appId> <dir>` antes de
  distribuir o APK aos testers.
- `lele/README.md` documenta comandos locais, deobfuscação manual com
  `flutter symbolize`, custódia da keystore e variáveis dos Environments.

### Validação local com config de produção (chave efêmera)

Para validar o empacotamento sem usar/gerar a chave real de produção, foi
criada uma keystore RSA 2048 temporária em `android/app/` (ignorada pelo git,
senha local descartável, certificado `CN=Local Release Test`), usada com
`config/firebase.production.json` e
`config/native/production/google-services.json`. A keystore, o
`key.properties` e o arquivo de config nativo foram removidos/restaurados ao
final; nada disso foi commitado.

| Item | Resultado |
| --- | --- |
| `flutter analyze` | zero issues |
| `flutter test` | **455 testes passando** (443 da base + 12 novos de versão/manifesto/config) |
| Build debug local (`USE_FIREBASE=true`, `USE_EMULATOR=true`) | sucesso sem keystore; merged debug auditado com 9 permissões |
| `flutter build appbundle --release --obfuscate --split-debug-info=build/symbols/aab --dart-define-from-file=config/firebase.production.json` | Gradle `bundleRelease` produziu AAB de 57 MB com versão validada `0.1.0 (versionCode 1)` e config `production / android`; `.sym` de `libapp.so`/`libflutter.so`/`libdartjni.so` presentes em `BUNDLE-METADATA` das 3 ABIs |
| Checagem pós-build do CLI Flutter para AAB | retornou erro local apenas porque o Android SDK desta máquina não tem `cmdline-tools`/`apkanalyzer` (`flutter doctor`); o AAB produzido pelo Gradle foi validado independentemente pelo script abaixo |
| `flutter build apk --release --obfuscate --split-debug-info=build/symbols/apk --dart-define-from-file=config/firebase.production.json` | sucesso; APK de 56,1 MB, versão validada `0.1.0 (versionCode 1)` |
| `tool/verify_android_release.sh` | passou: AAB JAR verificado, APK assinado, `package=br.com.lele.lele versionName=0.1.0 versionCode=1`, 9 permissões efetivas, SHA-256 do certificado `d6c72cf2...15ed18` (certificado efêmero de teste) |
| Auditoria do merged release | passou: 9 permissões, 3 flags de coleta desligadas, `allowBackup=false`, `cleartext=false`, sem `networkSecurityConfig` |
| Símbolos Dart | 3 arquivos por build (`app.android-arm64.symbols`, `app.android-arm.symbols`, `app.android-x64.symbols`); hashes idênticos entre `aab/` e `apk/`: arm64 `19cb9127...8f80b` (3.811.968 bytes), arm `40314e49...0d8d4` (3.266.148 bytes), x64 `ad33ed44...d73cd` (3.812.664 bytes) |
| Mapa nativo / upload acidental | logs locais sem chamada de upload Crashlytics; mapping upload desligado por padrão |
| Artefatos locais (fora do git, chave efêmera) | AAB SHA-256 `54f23eb8...c8c9c`; APK SHA-256 `de8d7c9d...04346` |

### Limites e bloqueios

- **Keystore real e segredos:** criar a upload keystore, guardá-la em custódia
  segura, cadastrar Play App Signing e configurar os quatro secrets nos GitHub
  Environments `staging` e `production` dependem do founder. Sem isso o release
  workflow falha no preflight, por desenho.
- **AAB/APK reais:** o AAB/APK locais usaram chave efêmera e não são válidos
  para Play; ainda falta gerar o AAB assinado com a chave real (e validar no
  runner com `cmdline-tools` completo) antes de qualquer upload. Nenhum upload
  à Play, App Distribution ou Crashlytics foi executado.
- **Símbolos no Crashlytics:** o envio dos símbolos Dart, o mapping nativo e a
  confirmação de stack trace deobfuscado no console dependem de staging/cloud,
  credenciais e aparelho físico; o comando e o passo de CI estão preparados e
  documentados, mas não executados nesta rodada.
- **Aparelho físico/staging:** validar instalação do release assinado, App Check
  Play Integrity, notificações e Crashlytics de ponta a ponta.
- **D07/legal e G3:** inalterados, seguem com founder/Jurídico; nenhum billing
  ou console foi tocado.

## Arquivos principais

- `lele/pubspec.yaml`, `lele/tool/verify_build_version.dart`,
  `lele/test/build_version_test.dart`
- `lele/android/app/build.gradle.kts`,
  `lele/android/app/src/main/AndroidManifest.xml`
- `lele/tool/audit_android_manifest.dart`,
  `lele/test/android_manifest_audit_test.dart`
- `lele/tool/verify_android_release.sh`
- `.github/workflows/ci.yml`, `.github/workflows/release-android.yml`
- `lele/README.md`
- `lele/lib/core/config/firebase_build_config.dart`,
  `lele/test/firebase_build_config_test.dart`
