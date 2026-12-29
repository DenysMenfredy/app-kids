import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_web_plugins/url_strategy.dart';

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

/// Uses clean History API URLs (no `#/`) on the web.
///
/// Hosting rewrites every path to `/index.html` and the service worker serves
/// the cached shell for navigation when offline, so deep links such as
/// `/lesson/tap` and query strings survive a reload. Non-web platforms have no
/// browser URL to configure, and the helper is a no-op there.
void configureWebUrlStrategy({required bool isWeb, void Function()? usePath}) {
  if (!isWeb) return;
  (usePath ?? usePathUrlStrategy)();
}
