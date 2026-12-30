import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../app/router/app_router.dart';
import '../../../core/consent/parent_consent.dart';
import '../../../core/crash_reporting/crash_reporting.dart';
import '../../../core/platform/platform_providers.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_radius.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/widgets/lele_button.dart';
import '../../auth/application/auth_controller.dart';
import '../../legal/presentation/legal_links.dart';
import '../application/account_deletion_controller.dart';
import '../domain/account_deletion.dart';
import '../domain/store_links.dart';
import 'child_deletion_section.dart';

class AccountSettingsScreen extends ConsumerStatefulWidget {
  const AccountSettingsScreen({super.key, this.signOutOverride});

  /// Tests inject a sign-out without building the Firebase auth graph.
  final Future<void> Function()? signOutOverride;

  @override
  ConsumerState<AccountSettingsScreen> createState() =>
      _AccountSettingsScreenState();
}

class _AccountSettingsScreenState extends ConsumerState<AccountSettingsScreen> {
  final _passwordController = TextEditingController();
  bool _busy = false;
  bool _showReauth = false;
  String? _error;
  bool _consentBusy = false;
  String? _consentError;
  AccountDeletionResult? _pending;
  String? _requestId;

  static const _crashSmokeEnabled = bool.fromEnvironment(
    'CRASHLYTICS_SMOKE_CRASH',
  );

  @override
  void dispose() {
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _confirmStart() async {
    final isWeb = ref.read(isWebProvider);
    final accepted = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Excluir sua conta?'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Serão apagados a conta do responsável, os perfis das crianças '
                'e o progresso de aprendizagem. Esta ação não pode ser desfeita.',
              ),
              const SizedBox(height: AppSpacing.md),
              Text(
                isWeb
                    ? 'A exclusão da conta não cancela automaticamente uma '
                          'assinatura feita no app Android (Google Play). '
                          'Cancele no app ou na Google Play antes de continuar, '
                          'se houver uma assinatura ativa.'
                    : 'A exclusão da conta não cancela automaticamente uma '
                          'assinatura feita na Google Play ou na App Store. '
                          'Cancele na loja antes de continuar, se houver uma '
                          'assinatura ativa.',
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancelar'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Continuar'),
          ),
        ],
      ),
    );
    if (accepted == true && mounted) {
      setState(() {
        _showReauth = true;
        _error = null;
      });
    }
  }

  Future<void> _reauthWithPassword() async {
    if (_busy) return;
    final password = _passwordController.text;
    if (password.isEmpty) {
      setState(() => _error = 'Informe sua senha para continuar.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref
          .read(accountDeletionControllerProvider)
          .reauthenticateWithPassword(password);
      await _requestDeletion();
    } on AccountDeletionFailure catch (failure) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = failure.message;
        });
      }
    }
  }

  Future<void> _reauthWithProvider() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref
          .read(accountDeletionControllerProvider)
          .reauthenticateWithProvider();
      await _requestDeletion();
    } on AccountDeletionFailure catch (failure) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = failure.message;
        });
      }
    }
  }

  Future<void> _requestDeletion() async {
    final service = ref.read(accountDeletionControllerProvider);
    final requestId = _requestId ?? newAccountDeletionRequestId();
    _requestId = requestId;
    try {
      final result = await service.request(requestId);
      if (!mounted) return;
      setState(() {
        _busy = false;
        _pending = result;
      });
      if (result.status == AccountDeletionStatus.failed) {
        setState(
          () => _error =
              'A solicitação falhou e pode ser tentada novamente pelo suporte.',
        );
        return;
      }
      await _showPendingDialog(result);
    } on AccountDeletionFailure catch (failure) {
      if (!mounted) return;
      setState(() => _busy = false);
      switch (failure.code) {
        case AccountDeletionFailureCode.reauthRequired:
          setState(() {
            _showReauth = true;
            _error = failure.message;
          });
        case AccountDeletionFailureCode.sessionRevocationFailed:
          await _showRevocationFailure();
        case AccountDeletionFailureCode.pending:
          setState(
            () => _pending = const AccountDeletionResult(
              status: AccountDeletionStatus.requested,
              requestId: 'existing',
              changed: false,
            ),
          );
          await _showPendingDialog(_pending!);
        default:
          setState(() => _error = failure.message);
      }
    }
  }

  Future<void> _showPendingDialog(AccountDeletionResult result) async {
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        title: const Text('Conta em exclusão'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Status: ${accountDeletionStatusLabel(result.status)}.',
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: AppSpacing.md),
              Text(
                ref.read(isWebProvider)
                    ? 'A solicitação foi registrada no servidor. O '
                          'processamento continua fora do app e você será '
                          'desconectado agora. A assinatura do app Android '
                          '(Google Play), se existir, não é cancelada por aqui.'
                    : 'A solicitação foi registrada no servidor. O '
                          'processamento continua fora do app e você será '
                          'desconectado agora. A assinatura da loja, se '
                          'existir, não é cancelada por aqui.',
              ),
              const SizedBox(height: AppSpacing.md),
              const Text(
                'Não crie outra conta com os mesmos dados enquanto a exclusão '
                'estiver pendente.',
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Sair da conta'),
          ),
        ],
      ),
    );
    await _finishAndSignOut();
  }

  Future<void> _showRevocationFailure() async {
    if (!mounted) return;
    final retry = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        title: const Text('Solicitação registrada'),
        content: const Text(
          'A conta já está bloqueada para novos dados, mas não foi possível '
          'encerrar todas as sessões. Tente novamente; a solicitação é '
          'idempotente.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Sair da conta'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Tentar novamente'),
          ),
        ],
      ),
    );
    if (!mounted) return;
    if (retry == true) {
      setState(() => _busy = true);
      await _requestDeletion();
    } else {
      await _finishAndSignOut();
    }
  }

  Future<void> _finishAndSignOut() async {
    final service = ref.read(accountDeletionControllerProvider);
    await service.clearLocalState();
    final signOut =
        widget.signOutOverride ??
        () => ref.read(authControllerProvider).signOut();
    await signOut();
  }

  Future<void> _setCrashReporting(bool enabled) => _savePurposes(
    (status) => consentPurposesWithAnalytics(status: status, enabled: enabled),
  );

  Future<void> _setUsageData(bool enabled) => _savePurposes(
    (status) => consentPurposesWithUsageData(status: status, enabled: enabled),
  );

  Future<void> _savePurposes(
    Map<String, bool> Function(ParentConsentStatus status) purposesFrom,
  ) async {
    if (_consentBusy) return;
    final status = ref.read(parentConsentStatusProvider).asData?.value;
    if (status == null || status.required) {
      setState(
        () => _consentError =
            'Não foi possível carregar o consentimento atual. Tente novamente.',
      );
      return;
    }
    setState(() {
      _consentBusy = true;
      _consentError = null;
    });
    try {
      await ref
          .read(parentConsentServiceProvider)
          .record(purposes: purposesFrom(status));
      if (!mounted) return;
      ref.invalidate(parentConsentStatusProvider);
      setState(() => _consentBusy = false);
    } catch (error) {
      logConsentFailure(error);
      if (mounted) {
        setState(() {
          _consentBusy = false;
          _consentError =
              'Não foi possível salvar sua escolha. Verifique a conexão e tente novamente.';
        });
      }
    }
  }

  void _triggerCrashSmokeTest() {
    final started = ref
        .read(crashReportingControllerProvider)
        .crashForSmokeTest();
    if (!started && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Ative os relatórios de erro antes do teste.'),
        ),
      );
    }
  }

  Future<void> _openStoreSubscriptions() async {
    final isWeb = ref.read(isWebProvider);
    final isIOS = defaultTargetPlatform == TargetPlatform.iOS;
    final uri = storeSubscriptionsUri(isWeb: isWeb, isIOS: isIOS);
    final storeName = usesAppStoreSubscriptions(isWeb: isWeb, isIOS: isIOS)
        ? 'a App Store'
        : 'a Google Play';
    try {
      final opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
      if (!opened && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Não foi possível abrir $storeName.')),
        );
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Não foi possível abrir $storeName.')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final service = ref.watch(accountDeletionControllerProvider);
    final isWeb = ref.watch(isWebProvider);
    final isIOS = defaultTargetPlatform == TargetPlatform.iOS;
    final crashSupported = ref.watch(crashReportingSupportedProvider);
    final consentState = ref.watch(parentConsentStatusProvider);
    final consent = consentState.asData?.value;
    final analyticsEnabled = consent?.analyticsAllowed ?? false;
    final usageDataSupported = ref.watch(usageDataSupportedProvider);
    final usageDataEnabled = consent?.usageDataAllowed ?? false;
    final canChangeConsent =
        consent != null && !consent.required && !_consentBusy;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Configurações da conta'),
        leading: IconButton(
          tooltip: 'Voltar ao painel',
          icon: const Icon(Icons.arrow_back),
          onPressed: () => context.goNamed(AppRoutes.dashboard),
        ),
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(AppSpacing.xxl),
          children: [
            if (service.email != null && service.email!.isNotEmpty) ...[
              Text('Conta', style: AppTextStyles.sectionTitle),
              const SizedBox(height: AppSpacing.sm),
              Text(service.email!, style: AppTextStyles.body),
              const SizedBox(height: AppSpacing.xl),
            ],
            if (crashSupported || usageDataSupported) ...[
              Text(
                'Privacidade e diagnóstico',
                style: AppTextStyles.screenTitle,
              ),
              const SizedBox(height: AppSpacing.md),
              Text(
                'Estas opções começam desligadas. O app funciona igual sem '
                'elas, e você pode mudar de ideia a qualquer momento.',
                style: AppTextStyles.body.copyWith(height: 1.4),
              ),
              if (crashSupported)
                _OptionalDataSwitch(
                  switchKey: const Key('crash-reporting-switch'),
                  title: 'Enviar relatórios de erro',
                  description:
                      'Quando o app falha, envia ao Firebase Crashlytics o '
                      'registro do erro, modelo do aparelho, versão do '
                      'Android e do app e identificadores técnicos da '
                      'instalação. Não enviamos nome, e-mail, dados da '
                      'criança nem identificadores dela.',
                  value: analyticsEnabled,
                  saving: _consentBusy,
                  loading: consentState.isLoading,
                  onChanged: canChangeConsent ? _setCrashReporting : null,
                ),
              if (usageDataSupported)
                _OptionalDataSwitch(
                  switchKey: const Key('usage-data-switch'),
                  title: 'Compartilhar dados de uso',
                  description:
                      'Quando uma lição ou avaliação termina, registra qual '
                      'foi, a pontuação, a duração, a sequência de dias e o '
                      'módulo indicado (e se o plano gratuito o limitou), '
                      'junto ao código interno da sua conta. '
                      'Usamos para melhorar o Letrando. Não incluímos nome, '
                      'e-mail nem o código da criança.',
                  value: usageDataEnabled,
                  saving: _consentBusy,
                  loading: consentState.isLoading,
                  onChanged: canChangeConsent ? _setUsageData : null,
                ),
              if (consentState.hasError ||
                  consentState.hasValue && consent == null)
                Text(
                  'Não foi possível carregar o consentimento atual. Estas '
                  'opções permanecem desligadas.',
                  style: AppTextStyles.bodySmall.copyWith(
                    color: AppColors.redDark,
                  ),
                ),
              if (_consentError != null) ...[
                const SizedBox(height: AppSpacing.sm),
                Semantics(
                  liveRegion: true,
                  child: Text(
                    _consentError!,
                    style: AppTextStyles.bodySmall.copyWith(
                      color: AppColors.redDark,
                    ),
                  ),
                ),
              ],
              if (crashSupported &&
                  kDebugMode &&
                  _crashSmokeEnabled &&
                  analyticsEnabled &&
                  !_consentBusy) ...[
                const SizedBox(height: AppSpacing.sm),
                OutlinedButton(
                  key: const Key('crash-smoke-test'),
                  onPressed: _triggerCrashSmokeTest,
                  child: const Text('Disparar crash simbólico (debug)'),
                ),
              ],
              const SizedBox(height: AppSpacing.xl),
            ],
            Text('Documentos', style: AppTextStyles.screenTitle),
            const LegalLinks(),
            const SizedBox(height: AppSpacing.xl),
            const ChildDeletionSection(),
            Text('Excluir conta', style: AppTextStyles.screenTitle),
            const SizedBox(height: AppSpacing.md),
            Text(
              'Apaga a conta do responsável, os perfis das crianças e o '
              'progresso de aprendizagem. Não é possível desfazer.',
              style: AppTextStyles.body.copyWith(height: 1.4),
            ),
            const SizedBox(height: AppSpacing.lg),
            Container(
              padding: const EdgeInsets.all(AppSpacing.lg),
              decoration: BoxDecoration(
                color: AppColors.panel,
                borderRadius: BorderRadius.circular(AppRadius.field),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    isWeb ? 'Assinatura' : 'Assinatura da loja',
                    style: AppTextStyles.sectionTitle,
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  Text(
                    isWeb
                        ? 'Assinaturas do Letrando são gerenciadas no app para '
                              'Android, pela Google Play. Este site não '
                              'realiza compras nem gerencia assinaturas.'
                        : 'Excluir a conta não cancela uma assinatura feita na '
                              'Google Play ou na App Store. Se você tem uma '
                              'assinatura ativa, cancele na loja antes de '
                              'continuar.',
                    style: AppTextStyles.bodySmall.copyWith(height: 1.4),
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  TextButton.icon(
                    onPressed: _openStoreSubscriptions,
                    icon: const Icon(Icons.open_in_new_rounded),
                    label: Text(
                      storeSubscriptionsLabel(isWeb: isWeb, isIOS: isIOS),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: AppSpacing.xl),
            if (!service.supported)
              Text(
                'A exclusão de conta exige uma conta conectada ao Firebase.',
                style: AppTextStyles.bodySmall.copyWith(
                  color: AppColors.textMuted,
                ),
              )
            else if (_pending == null && !_showReauth)
              LeleButton(
                label: 'Excluir minha conta',
                color: AppColors.red,
                shadowColor: AppColors.redDark,
                onPressed: _busy ? null : _confirmStart,
              )
            else if (_pending == null) ...[
              Text(
                'Confirme sua identidade para continuar',
                style: AppTextStyles.sectionTitle,
              ),
              const SizedBox(height: AppSpacing.md),
              if (service.isPasswordProvider) ...[
                TextField(
                  controller: _passwordController,
                  obscureText: true,
                  enabled: !_busy,
                  textInputAction: TextInputAction.done,
                  onSubmitted: (_) => _reauthWithPassword(),
                  decoration: const InputDecoration(
                    labelText: 'Senha da conta',
                  ),
                ),
                const SizedBox(height: AppSpacing.md),
                LeleButton(
                  label: _busy ? 'Confirmando...' : 'Confirmar e excluir',
                  color: AppColors.red,
                  shadowColor: AppColors.redDark,
                  enabled: !_busy,
                  onPressed: _reauthWithPassword,
                ),
              ] else ...[
                LeleButton(
                  label: _busy
                      ? 'Confirmando...'
                      : service.providerId == 'apple.com'
                      ? 'Confirmar com Apple'
                      : 'Confirmar com Google',
                  color: AppColors.red,
                  shadowColor: AppColors.redDark,
                  enabled: !_busy,
                  onPressed: _reauthWithProvider,
                ),
              ],
              const SizedBox(height: AppSpacing.sm),
              TextButton(
                onPressed: _busy
                    ? null
                    : () => setState(() => _showReauth = false),
                child: const Text('Cancelar'),
              ),
            ],
            if (_error != null) ...[
              const SizedBox(height: AppSpacing.md),
              Semantics(
                liveRegion: true,
                child: Text(
                  _error!,
                  style: AppTextStyles.bodySmall.copyWith(
                    color: AppColors.redDark,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// One optional data choice: what is sent, in full, next to its own switch.
class _OptionalDataSwitch extends StatelessWidget {
  const _OptionalDataSwitch({
    required this.switchKey,
    required this.title,
    required this.description,
    required this.value,
    required this.saving,
    required this.loading,
    required this.onChanged,
  });

  final Key switchKey;
  final String title;
  final String description;
  final bool value;
  final bool saving;
  final bool loading;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: AppSpacing.md),
        SwitchListTile(
          key: switchKey,
          contentPadding: EdgeInsets.zero,
          title: Text(title),
          subtitle: Text(
            saving
                ? 'Salvando...'
                : loading
                ? 'Carregando...'
                : value
                ? 'Ativado'
                : 'Desativado',
          ),
          value: value,
          onChanged: onChanged,
        ),
        Text(
          description,
          style: AppTextStyles.bodySmall.copyWith(
            color: AppColors.textMuted,
            height: 1.4,
          ),
        ),
      ],
    );
  }
}
