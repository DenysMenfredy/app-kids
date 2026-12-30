import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../session/application/child_provider.dart';
import '../../session/domain/child_record.dart';
import '../application/account_deletion_controller.dart';
import '../application/child_deletion_controller.dart';
import '../domain/account_deletion.dart';
import '../domain/child_deletion.dart';

/// Lets the parent delete one child without closing the account. Absent while
/// there is no stored profile to delete.
class ChildDeletionSection extends ConsumerWidget {
  const ChildDeletionSection({super.key});

  Future<void> _delete(BuildContext context, ChildRecord child) async {
    final messenger = ScaffoldMessenger.of(context);
    final status = await showDialog<ChildDeletionStatus>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _DeleteChildDialog(child: child),
    );
    if (status == null) return;
    messenger.showSnackBar(
      SnackBar(
        content: Text(switch (status) {
          ChildDeletionStatus.completed =>
            'O perfil de ${child.profile.name} foi excluído.',
          ChildDeletionStatus.processing =>
            'O perfil de ${child.profile.name} foi excluído. O restante dos '
                'dados será apagado em alguns minutos.',
        }),
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(remoteChildrenProvider);
    final children = state.hasError
        ? const <ChildRecord>[]
        : state.value ?? const <ChildRecord>[];
    if (children.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Perfis das crianças', style: AppTextStyles.screenTitle),
        const SizedBox(height: AppSpacing.md),
        Text(
          'Você pode excluir o perfil de uma criança e continuar com a conta.',
          style: AppTextStyles.body.copyWith(height: 1.4),
        ),
        for (final child in children)
          Padding(
            padding: const EdgeInsets.only(top: AppSpacing.sm),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    '${child.profile.name}, ${child.profile.age} anos',
                    style: AppTextStyles.body,
                  ),
                ),
                TextButton(
                  onPressed: () => _delete(context, child),
                  style: TextButton.styleFrom(
                    foregroundColor: AppColors.redDark,
                  ),
                  child: Text(
                    'Excluir perfil',
                    semanticsLabel: 'Excluir perfil de ${child.profile.name}',
                  ),
                ),
              ],
            ),
          ),
        const SizedBox(height: AppSpacing.xl),
      ],
    );
  }
}

/// Says what will be lost and confirms who is asking, in one step.
class _DeleteChildDialog extends ConsumerStatefulWidget {
  const _DeleteChildDialog({required this.child});

  final ChildRecord child;

  @override
  ConsumerState<_DeleteChildDialog> createState() => _DeleteChildDialogState();
}

class _DeleteChildDialogState extends ConsumerState<_DeleteChildDialog> {
  final _password = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _password.dispose();
    super.dispose();
  }

  Future<void> _confirm() async {
    if (_busy) return;
    final account = ref.read(accountDeletionControllerProvider);
    if (account.isPasswordProvider && _password.text.isEmpty) {
      setState(() => _error = 'Informe sua senha para continuar.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      if (account.isPasswordProvider) {
        await account.reauthenticateWithPassword(_password.text);
      } else {
        await account.reauthenticateWithProvider();
      }
      final status = await ref
          .read(childDeletionControllerProvider)
          .delete(widget.child.id);
      if (mounted) Navigator.of(context).pop(status);
    } on AccountDeletionFailure catch (failure) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = failure.message;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final account = ref.read(accountDeletionControllerProvider);
    final error = _error;
    return PopScope(
      canPop: !_busy,
      child: AlertDialog(
        title: Text('Excluir o perfil de ${widget.child.profile.name}?'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Serão apagados o nome, a idade, as respostas, o progresso, os '
                'pontos e os livros em andamento desta criança. Não é possível '
                'desfazer. Sua conta e os outros perfis continuam.',
              ),
              const SizedBox(height: AppSpacing.lg),
              if (account.isPasswordProvider)
                TextField(
                  controller: _password,
                  obscureText: true,
                  enabled: !_busy,
                  textInputAction: TextInputAction.done,
                  onSubmitted: (_) => _confirm(),
                  decoration: const InputDecoration(
                    labelText: 'Senha da conta',
                  ),
                )
              else
                Text(
                  'Para confirmar, entre novamente com '
                  '${account.providerId == 'apple.com' ? 'a Apple' : 'o Google'}.',
                ),
              if (error != null) ...[
                const SizedBox(height: AppSpacing.sm),
                Semantics(
                  liveRegion: true,
                  child: Text(
                    error,
                    style: AppTextStyles.bodySmall.copyWith(
                      color: AppColors.redDark,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: _busy ? null : () => Navigator.of(context).pop(),
            child: const Text('Cancelar'),
          ),
          TextButton(
            onPressed: _busy ? null : _confirm,
            style: TextButton.styleFrom(foregroundColor: AppColors.redDark),
            child: Text(_busy ? 'Excluindo...' : 'Excluir perfil'),
          ),
        ],
      ),
    );
  }
}
