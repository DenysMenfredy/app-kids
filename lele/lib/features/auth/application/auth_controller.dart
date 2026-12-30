import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/config/app_config.dart';
import '../../../core/consent/parent_consent.dart';
import '../../../core/firebase/firebase_providers.dart';
import '../../../core/platform/platform_providers.dart';
import '../../../core/storage/account_local_state.dart';
import '../../../core/storage/local_storage.dart';
import '../../lesson/application/lesson_session_controller.dart';
import '../../notifications/application/notification_controller.dart';
import '../../session/application/session_controller.dart';
import '../data/auth_repository.dart';
import '../domain/apple_account_link_outcome.dart';
import '../domain/sign_in_outcome.dart';

/// What the sign-in and registration screens actually do.
///
/// The screens used to reach past this layer and drive [AuthRepository]
/// themselves, which meant the one step that is not a repository call —
/// recording the parent's name for the dashboard greeting — sat in a widget,
/// where the next screen to offer registration would have had to remember
/// it. Failures still surface as [AuthFailure] for the screen to present.
class AuthController {
  const AuthController(this._ref);

  final Ref _ref;

  AuthRepository get _repository => _ref.read(authRepositoryProvider);

  Future<void> signIn({required String email, required String password}) =>
      _repository.signIn(email: email, password: password);

  /// Registers the parent and records the name they gave.
  ///
  /// The name is what the dashboard greets them by, here and on every device
  /// they later sign in from, so it is part of registering rather than a
  /// step the caller has to remember.
  Future<void> signUp({
    required String name,
    required String email,
    required String password,
  }) async {
    await _repository.signUp(name: name, email: email, password: password);
    _ref.read(sessionProvider.notifier).setParentName(name);
    await recordRegistrationConsent();
  }

  /// Records the box the parent ticked to create the account, whichever way
  /// they created it. Call it only when they did tick it. If the call fails,
  /// the consent gate before child creation asks again instead of blocking
  /// registration itself.
  Future<void> recordRegistrationConsent() async {
    if (!AppConfig.useFirebase) return;
    try {
      await _ref.read(parentConsentServiceProvider).record();
      _ref.invalidate(parentConsentStatusProvider);
    } catch (error) {
      logConsentFailure(error);
    }
  }

  Future<SignInOutcome> signInWithGoogle() => _repository.signInWithGoogle();

  Future<SignInOutcome> signInWithApple() => _repository.signInWithApple();

  Future<AppleAccountLinkOutcome> linkAppleAccount() {
    final repository = _repository;
    if (repository is AppleAccountLinkRepository) {
      return (repository as AppleAccountLinkRepository).linkAppleAccount();
    }
    return Future.value(AppleAccountLinkOutcome.cancelled);
  }

  Future<void> sendPasswordReset(String email) =>
      _repository.sendPasswordReset(email);

  Future<void> sendEmailVerification() => _repository.sendEmailVerification();

  Future<bool> refreshEmailVerification() =>
      _repository.refreshEmailVerification();

  String? get currentUserEmail => _repository.currentUserEmail;

  bool get requiresEmailVerification => _repository.requiresEmailVerification;

  Future<void> signOut() async {
    final repository = _repository;
    final isWeb = _ref.read(isWebProvider);
    // Capture the UID before signing out: Firebase Auth clears currentUser
    // during signOut, and the web cleanup must remove only this parent's keys.
    final uid = repository.currentUserId;
    try {
      try {
        await _ref.read(notificationControllerProvider).detachForSignOut();
      } finally {
        await _ref.read(lessonSessionProvider).clearRecoveryForSignOut();
      }
    } finally {
      try {
        if (isWeb && uid != null) {
          await clearAccountLocalState(
            _ref.read(sharedPreferencesProvider),
            uid,
          );
        }
      } catch (error) {
        // A local-storage failure must not leave the parent signed in on a
        // shared browser.
        if (kDebugMode) {
          debugPrint(
            'Falha ao limpar o estado local do UID no logout web: $error',
          );
        }
      } finally {
        await repository.signOut();
      }
    }
  }
}

final authControllerProvider = Provider<AuthController>(AuthController.new);

/// Whether the current Firebase account already has an Apple identity.
/// Keeps the auth SDK stream out of presentation widgets.
final appleAccountLinkedProvider = StreamProvider<bool>((ref) {
  if (!AppConfig.useFirebase) return Stream.value(false);
  final auth = ref.watch(firebaseAuthProvider);
  return auth.userChanges().map(
    (user) =>
        user?.providerData.any(
          (provider) => provider.providerId == 'apple.com',
        ) ??
        false,
  );
});
