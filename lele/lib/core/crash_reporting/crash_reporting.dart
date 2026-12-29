import 'dart:async';

import 'package:firebase_crashlytics/firebase_crashlytics.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../config/app_config.dart';
import '../consent/parent_consent.dart';
import '../firebase/firebase_providers.dart';
import '../platform/platform_providers.dart';

/// What the app should do with Crashlytics for the current auth/consent state.
///
/// - [enable]: a current consent record explicitly allows analytics.
/// - [disableKeepQueued]: state is not resolved yet; stop collection but leave
///   any queued report alone until we know whether the parent allows it.
/// - [disableAndDelete]: no signed-in parent or no current analytics consent;
///   stop collection and discard queued reports.
enum CrashReportingDecision { enable, disableKeepQueued, disableAndDelete }

/// Pure gate decision, kept testable without Firebase. Missing, malformed,
/// loading or failed consent always fails closed.
CrashReportingDecision crashReportingDecisionFrom({
  required bool authResolved,
  required String? uid,
  required bool consentResolved,
  required bool consentFailed,
  required ParentConsentStatus? status,
}) {
  if (!authResolved) {
    return CrashReportingDecision.disableKeepQueued;
  }
  if (uid == null) {
    return CrashReportingDecision.disableAndDelete;
  }
  if (!consentResolved) {
    return CrashReportingDecision.disableKeepQueued;
  }
  if (consentFailed || status == null || !status.analyticsAllowed) {
    return CrashReportingDecision.disableAndDelete;
  }
  return CrashReportingDecision.enable;
}

/// Thin boundary around the Crashlytics SDK so the consent gate is testable
/// without platform channels. It deliberately exposes no user identifier,
/// custom key or log API: reports carry only Crashlytics' technical data.
abstract interface class CrashReportingSink {
  Future<void> setCollectionEnabled(bool enabled);
  Future<void> deleteUnsentReports();
  Future<void> recordFlutterError(FlutterErrorDetails details);
  Future<void> recordError(Object error, StackTrace stack);
  void crash();
}

class NoopCrashReportingSink implements CrashReportingSink {
  const NoopCrashReportingSink();

  @override
  Future<void> setCollectionEnabled(bool enabled) async {}

  @override
  Future<void> deleteUnsentReports() async {}

  @override
  Future<void> recordFlutterError(FlutterErrorDetails details) async {}

  @override
  Future<void> recordError(Object error, StackTrace stack) async {}

  @override
  void crash() {}
}

class FirebaseCrashlyticsSink implements CrashReportingSink {
  FirebaseCrashlyticsSink({FirebaseCrashlytics? crashlytics})
    : _crashlytics = crashlytics ?? FirebaseCrashlytics.instance;

  final FirebaseCrashlytics _crashlytics;

  @override
  Future<void> setCollectionEnabled(bool enabled) =>
      _crashlytics.setCrashlyticsCollectionEnabled(enabled);

  @override
  Future<void> deleteUnsentReports() => _crashlytics.deleteUnsentReports();

  @override
  Future<void> recordFlutterError(FlutterErrorDetails details) =>
      _crashlytics.recordFlutterFatalError(details);

  @override
  Future<void> recordError(Object error, StackTrace stack) =>
      _crashlytics.recordError(error, stack, fatal: true);

  @override
  void crash() => _crashlytics.crash();
}

/// Serializes collection changes so a late response cannot re-enable
/// Crashlytics after logout or consent revocation.
class CrashReportingController extends ChangeNotifier {
  CrashReportingController(this._sink);

  final CrashReportingSink _sink;
  bool _active = false;
  bool _disposed = false;
  CrashReportingDecision? _lastDecision;
  String? _accountUid;
  bool _hasResolvedAccount = false;
  Future<void> _queue = Future<void>.value();

  bool get active => _active;

  Future<void> apply({
    required CrashReportingDecision decision,
    required bool authResolved,
    String? uid,
  }) {
    final operation = _queue
        .then((_) async {
          if (_disposed) return;
          if (authResolved && _hasResolvedAccount && uid != _accountUid) {
            // Never carry one parent's queued reports into another account.
            await _apply(CrashReportingDecision.disableAndDelete);
          }
          if (authResolved) {
            _accountUid = uid;
            _hasResolvedAccount = true;
          }
          var next = decision;
          if (authResolved && uid == null) {
            next = CrashReportingDecision.disableAndDelete;
          }
          await _apply(next);
        })
        .catchError((Object error, StackTrace stack) {
          _setActive(false);
          _lastDecision = null;
          _logFailure(error);
        });
    _queue = operation;
    return operation;
  }

  Future<void> _apply(CrashReportingDecision decision) async {
    if (_lastDecision == decision) return;
    try {
      switch (decision) {
        case CrashReportingDecision.enable:
          await _sink.setCollectionEnabled(true);
          _setActive(true);
          break;
        case CrashReportingDecision.disableKeepQueued:
          await _sink.setCollectionEnabled(false);
          _setActive(false);
          break;
        case CrashReportingDecision.disableAndDelete:
          await _sink.setCollectionEnabled(false);
          await _sink.deleteUnsentReports();
          _setActive(false);
          break;
      }
      _lastDecision = decision;
    } catch (error) {
      _setActive(false);
      _lastDecision = null;
      _logFailure(error);
    }
  }

  void _setActive(bool value) {
    if (_active == value || _disposed) return;
    _active = value;
    notifyListeners();
  }

  void _logFailure(Object error) {
    if (kDebugMode) {
      debugPrint('crash reporting unavailable: ${error.runtimeType}');
    }
  }

  Future<void> recordFlutterError(FlutterErrorDetails details) async {
    if (!_active) return;
    try {
      await _sink.recordFlutterError(details);
    } catch (error) {
      _logFailure(error);
    }
  }

  Future<bool> recordError(Object error, StackTrace stack) async {
    if (!_active) return false;
    try {
      await _sink.recordError(error, stack);
      return true;
    } catch (sinkError) {
      _logFailure(sinkError);
      return false;
    }
  }

  /// Debug-only smoke check: the caller must be built with the explicit
  /// CRASHLYTICS_SMOKE_CRASH define and must have analytics consent active.
  bool crashForSmokeTest() {
    if (!_active) return false;
    try {
      _sink.crash();
      return true;
    } catch (error) {
      _logFailure(error);
      return false;
    }
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

/// Routes framework and platform errors to Crashlytics only while the gate is
/// active. When inactive, Flutter's normal error presentation is preserved and
/// nothing is queued for Crashlytics.
void installCrashReportingErrorHandlers(CrashReportingController controller) {
  final previousFlutterError = FlutterError.onError;
  FlutterError.onError = (details) {
    if (controller.active) {
      unawaited(controller.recordFlutterError(details));
    } else if (previousFlutterError != null) {
      previousFlutterError(details);
    } else {
      FlutterError.presentError(details);
    }
  };
  final previousPlatformError = PlatformDispatcher.instance.onError;
  PlatformDispatcher.instance.onError = (error, stack) {
    if (controller.active) {
      unawaited(controller.recordError(error, stack));
      return true;
    }
    return previousPlatformError?.call(error, stack) ?? false;
  };
}

/// Crashlytics has no web platform: web builds never instantiate the sink or
/// show the analytics switch.
bool crashReportingSupportedFor({
  required bool useFirebase,
  required bool isWeb,
}) => useFirebase && !isWeb;

/// UI-only support flag; tests can override it without touching Firebase.
final crashReportingSupportedProvider = Provider<bool>(
  (ref) => crashReportingSupportedFor(
    useFirebase: AppConfig.useFirebase,
    isWeb: ref.watch(isWebProvider),
  ),
);

final crashReportingSinkProvider = Provider<CrashReportingSink>((ref) {
  if (!ref.watch(crashReportingSupportedProvider)) {
    return const NoopCrashReportingSink();
  }
  return FirebaseCrashlyticsSink();
});

final crashReportingControllerProvider = Provider<CrashReportingController>((
  ref,
) {
  final controller = CrashReportingController(
    ref.watch(crashReportingSinkProvider),
  );
  ref.onDispose(controller.dispose);
  return controller;
});

/// Watches Firebase auth and the server-owned consent document and reconciles
/// Crashlytics with the result. Watched by the app widget so it stays alive.
final crashReportingGateProvider = Provider<void>((ref) {
  if (!ref.watch(crashReportingSupportedProvider)) return;
  final controller = ref.watch(crashReportingControllerProvider);
  final auth = ref.watch(firebaseAuthUserProvider);
  final consent = ref.watch(parentConsentStatusProvider);
  final authResolved = !auth.isLoading && (auth.hasValue || auth.hasError);
  final consentResolved =
      !consent.isLoading && (consent.hasValue || consent.hasError);
  final decision = crashReportingDecisionFrom(
    authResolved: authResolved,
    uid: auth.asData?.value?.uid,
    consentResolved: consentResolved,
    consentFailed: consent.hasError,
    status: consent.asData?.value,
  );
  unawaited(
    controller.apply(
      decision: decision,
      authResolved: authResolved,
      uid: auth.asData?.value?.uid,
    ),
  );
});
