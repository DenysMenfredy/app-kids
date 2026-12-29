import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../config/app_config.dart';

/// Whether the app is running on the web client.
///
/// A provider (instead of reading [kIsWeb] in every widget) keeps the web
/// guardrails testable on the VM test runner.
final isWebProvider = Provider<bool>((ref) => kIsWeb);

/// Opt-in flag for Google Sign-In on web once OAuth and the authorized
/// domains are configured in the Firebase console.
final webGoogleSignInEnabledProvider = Provider<bool>(
  (ref) => AppConfig.webGoogleSignInEnabled,
);

/// Google Sign-In is hidden on web unless explicitly enabled for that build.
bool googleSignInAvailable({required bool isWeb, required bool webEnabled}) =>
    !isWeb || webEnabled;

final googleSignInAvailableProvider = Provider<bool>(
  (ref) => googleSignInAvailable(
    isWeb: ref.watch(isWebProvider),
    webEnabled: ref.watch(webGoogleSignInEnabledProvider),
  ),
);

/// Phones keep the portrait lock; browsers must allow landscape and desktop
/// windows to resize freely.
bool portraitLockEnabled({required bool isWeb}) => !isWeb;
