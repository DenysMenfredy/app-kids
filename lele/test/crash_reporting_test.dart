import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lele/core/consent/parent_consent.dart';
import 'package:lele/core/crash_reporting/crash_reporting.dart';

class _FakeSink implements CrashReportingSink {
  final calls = <String>[];
  bool failSetEnabled = false;

  @override
  Future<void> setCollectionEnabled(bool enabled) async {
    calls.add('set:$enabled');
    if (failSetEnabled) throw StateError('sdk unavailable');
  }

  @override
  Future<void> deleteUnsentReports() async {
    calls.add('delete');
  }

  @override
  Future<void> recordFlutterError(FlutterErrorDetails details) async {
    calls.add('flutter');
  }

  @override
  Future<void> recordError(Object error, StackTrace stack) async {
    calls.add('error');
  }

  @override
  void crash() {
    calls.add('crash');
  }
}

ParentConsentStatus _status({
  bool required = false,
  bool analytics = false,
  bool notifications = false,
}) => ParentConsentStatus(
  required: required,
  purposes: {
    'notifications': notifications,
    'marketing': false,
    'analytics': analytics,
  },
);

void main() {
  group('crashReportingDecisionFrom', () {
    test('fails closed while auth or consent is unresolved', () {
      expect(
        crashReportingDecisionFrom(
          authResolved: false,
          uid: null,
          consentResolved: false,
          consentFailed: false,
          status: null,
        ),
        CrashReportingDecision.disableKeepQueued,
      );
      expect(
        crashReportingDecisionFrom(
          authResolved: true,
          uid: 'parent-a',
          consentResolved: false,
          consentFailed: false,
          status: null,
        ),
        CrashReportingDecision.disableKeepQueued,
      );
    });

    test('disables and deletes for signed-out, missing or denied consent', () {
      for (final case_ in [
        (uid: null, failed: false, status: null),
        (uid: 'parent-a', failed: true, status: null),
        (uid: 'parent-a', failed: false, status: null),
        (uid: 'parent-a', failed: false, status: _status(required: true)),
        (uid: 'parent-a', failed: false, status: _status()),
      ]) {
        expect(
          crashReportingDecisionFrom(
            authResolved: true,
            uid: case_.uid,
            consentResolved: true,
            consentFailed: case_.failed,
            status: case_.status,
          ),
          CrashReportingDecision.disableAndDelete,
          reason: '${case_.uid}/${case_.failed}/${case_.status?.required}',
        );
      }
    });

    test('enables only with current explicit analytics consent', () {
      expect(
        crashReportingDecisionFrom(
          authResolved: true,
          uid: 'parent-a',
          consentResolved: true,
          consentFailed: false,
          status: _status(analytics: true),
        ),
        CrashReportingDecision.enable,
      );
    });
  });

  group('CrashReportingController', () {
    late _FakeSink sink;
    late CrashReportingController controller;

    setUp(() {
      sink = _FakeSink();
      controller = CrashReportingController(sink);
    });
    tearDown(() => controller.dispose());

    test('starts off and disables a persisted native override', () async {
      expect(controller.active, isFalse);
      await controller.apply(
        decision: CrashReportingDecision.disableKeepQueued,
        authResolved: false,
      );
      expect(controller.active, isFalse);
      expect(sink.calls, ['set:false']);
    });

    test('enables after consent and disables/deletes on revoke', () async {
      await controller.apply(
        decision: CrashReportingDecision.enable,
        authResolved: true,
        uid: 'parent-a',
      );
      expect(controller.active, isTrue);
      expect(sink.calls, ['set:true']);

      await controller.apply(
        decision: CrashReportingDecision.disableAndDelete,
        authResolved: true,
        uid: 'parent-a',
      );
      expect(controller.active, isFalse);
      expect(sink.calls, ['set:true', 'set:false', 'delete']);
    });

    test(
      'account switch clears queued reports before another parent',
      () async {
        await controller.apply(
          decision: CrashReportingDecision.enable,
          authResolved: true,
          uid: 'parent-a',
        );
        sink.calls.clear();

        await controller.apply(
          decision: CrashReportingDecision.disableKeepQueued,
          authResolved: true,
          uid: 'parent-b',
        );
        expect(controller.active, isFalse);
        expect(sink.calls, contains('delete'));
        expect(sink.calls.first, 'set:false');

        sink.calls.clear();
        await controller.apply(
          decision: CrashReportingDecision.enable,
          authResolved: true,
          uid: 'parent-b',
        );
        expect(controller.active, isTrue);
        expect(sink.calls, ['set:true']);
      },
    );

    test(
      'rapid changes cannot leave collection enabled after revoke',
      () async {
        final enabling = controller.apply(
          decision: CrashReportingDecision.enable,
          authResolved: true,
          uid: 'parent-a',
        );
        final revoking = controller.apply(
          decision: CrashReportingDecision.disableAndDelete,
          authResolved: true,
          uid: 'parent-a',
        );
        await Future.wait([enabling, revoking]);
        expect(controller.active, isFalse);
        expect(sink.calls, ['set:true', 'set:false', 'delete']);
      },
    );

    test(
      'sdk failure keeps collection off and a later sync can recover',
      () async {
        sink.failSetEnabled = true;
        await controller.apply(
          decision: CrashReportingDecision.enable,
          authResolved: true,
          uid: 'parent-a',
        );
        expect(controller.active, isFalse);

        sink.failSetEnabled = false;
        await controller.apply(
          decision: CrashReportingDecision.enable,
          authResolved: true,
          uid: 'parent-a',
        );
        expect(controller.active, isTrue);
      },
    );

    test('errors and smoke crashes are only recorded while active', () async {
      final details = FlutterErrorDetails(exception: StateError('synthetic'));
      expect(
        await controller.recordError(StateError('x'), StackTrace.current),
        isFalse,
      );
      expect(controller.crashForSmokeTest(), isFalse);
      expect(sink.calls, isEmpty);

      await controller.apply(
        decision: CrashReportingDecision.enable,
        authResolved: true,
        uid: 'parent-a',
      );
      expect(
        await controller.recordError(StateError('x'), StackTrace.current),
        isTrue,
      );
      await controller.recordFlutterError(details);
      expect(controller.crashForSmokeTest(), isTrue);
      expect(sink.calls, ['set:true', 'error', 'flutter', 'crash']);
    });

    test('inactive Flutter errors are not queued to the sink', () async {
      final details = FlutterErrorDetails(exception: StateError('synthetic'));

      await controller.recordFlutterError(details);

      expect(sink.calls, isEmpty);
    });

    test('error handlers forward only while the gate is active', () async {
      final previousFlutter = FlutterError.onError;
      final previousPlatform = PlatformDispatcher.instance.onError;
      addTearDown(() {
        FlutterError.onError = previousFlutter;
        PlatformDispatcher.instance.onError = previousPlatform;
      });
      var presented = 0;
      var platformFallback = 0;
      FlutterError.onError = (_) => presented++;
      PlatformDispatcher.instance.onError = (_, _) {
        platformFallback++;
        return false;
      };

      installCrashReportingErrorHandlers(controller);
      FlutterError.onError!(
        FlutterErrorDetails(exception: StateError('synthetic')),
      );
      expect(presented, 1);
      expect(
        PlatformDispatcher.instance.onError!(
          StateError('synthetic'),
          StackTrace.current,
        ),
        isFalse,
      );
      await Future<void>.delayed(Duration.zero);
      expect(sink.calls, isEmpty);
      expect(platformFallback, 1);

      await controller.apply(
        decision: CrashReportingDecision.enable,
        authResolved: true,
        uid: 'parent-a',
      );
      FlutterError.onError!(
        FlutterErrorDetails(exception: StateError('synthetic')),
      );
      expect(
        PlatformDispatcher.instance.onError!(
          StateError('synthetic'),
          StackTrace.current,
        ),
        isTrue,
      );
      await Future<void>.delayed(Duration.zero);
      expect(sink.calls, ['set:true', 'flutter', 'error']);
    });
  });

  test('the Crashlytics boundary exposes no user id, custom keys or logs', () {
    final source = File(
      'lib/core/crash_reporting/crash_reporting.dart',
    ).readAsStringSync();
    expect(source, isNot(contains('setUserIdentifier')));
    expect(source, isNot(contains('setCustomKey')));
    expect(source, isNot(contains('.log(')));
  });
}
