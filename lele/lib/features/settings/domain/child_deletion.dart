import 'account_deletion.dart';

/// [processing] means the profile is gone and the server is still removing
/// the rest on its own.
enum ChildDeletionStatus { completed, processing }

ChildDeletionStatus childDeletionStatusFrom(Object? data) {
  return switch (data is Map ? data['status'] : null) {
    'completed' => ChildDeletionStatus.completed,
    'processing' => ChildDeletionStatus.processing,
    _ => throw childDeletionFailureFrom(code: 'unknown'),
  };
}

/// Same typed codes as account deletion, worded for one profile.
AccountDeletionFailure childDeletionFailureFrom({
  required String code,
  Object? details,
}) {
  final base = accountDeletionFailureFrom(code: code, details: details);
  return switch (base.code) {
    AccountDeletionFailureCode.reauthRequired => AccountDeletionFailure(
      base.code,
      'Confirme sua identidade novamente para excluir o perfil.',
    ),
    AccountDeletionFailureCode.pending ||
    AccountDeletionFailureCode.unavailable => base,
    _ => AccountDeletionFailure(
      base.code,
      'Não foi possível excluir o perfil agora. Tente novamente.',
    ),
  };
}
