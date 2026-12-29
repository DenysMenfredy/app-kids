import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lele/core/consent/parent_consent.dart';
import 'package:lele/core/platform/platform_providers.dart';
import 'package:lele/features/notifications/application/notification_controller.dart';
import 'package:lele/features/notifications/domain/notification_ports.dart';
import 'package:lele/features/notifications/domain/notification_preferences.dart';
import 'package:lele/features/notifications/presentation/notification_settings_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

class FakePlatform implements NotificationPlatform {
  bool permission = false;
  int demos = 0;
  int tokens = 0;
  int stops = 0;
  int clears = 0;
  Completer<String?>? pendingToken;
  @override
  bool get supported => true;
  @override
  String get platform => 'android';
  @override
  Future<void> initialize({
    required void Function() onOpen,
    required void Function() onTokenRefresh,
  }) async {}
  @override
  Future<bool> allowed() async => permission;
  @override
  Future<bool> requestPermission() async => permission;
  @override
  Future<void> showDemo() async {
    demos++;
  }

  @override
  Future<String?> token() async {
    tokens++;
    return pendingToken?.future ?? Future.value('test-token');
  }

  @override
  Future<void> stopRemote() async {
    stops++;
  }

  @override
  Future<void> clear() async {
    clears++;
  }

  @override
  void dispose() {}
}

class FakeRepository implements NotificationRepository {
  final registrations = <(String, Map<String, dynamic>)>[];
  final unregistrations = <String>[];
  final savedUids = <String>[];
  bool failUnregister = false;
  NotificationPreferences stored = const NotificationPreferences();
  @override
  Future<NotificationPreferences> load(String uid) async => stored;
  @override
  Future<void> save(String uid, NotificationPreferences preferences) async {
    savedUids.add(uid);
    stored = preferences;
  }

  @override
  Future<void> register(String uid, Map<String, dynamic> installation) async {
    registrations.add((uid, installation));
  }

  @override
  Future<void> unregister(String uid, Map<String, dynamic> installation) async {
    unregistrations.add(uid);
    if (failUnregister) throw StateError('offline');
  }
}

class FakeConsentService implements ParentConsentService {
  FakeConsentService({ParentConsentStatus? current})
    : current =
          current ??
          const ParentConsentStatus(
            required: false,
            purposes: {
              'notifications': false,
              'marketing': true,
              'analytics': true,
            },
          );

  ParentConsentStatus current;
  final records = <Map<String, bool>>[];
  bool failRecord = false;
  Completer<void>? recordGate;

  @override
  Future<ParentConsentResult> record({Map<String, bool>? purposes}) async {
    final next = Map<String, bool>.from(purposes ?? currentConsentPurposes);
    records.add(next);
    final gate = recordGate;
    if (gate != null) await gate.future;
    if (failRecord) throw StateError('offline');
    current = ParentConsentStatus(required: false, purposes: next);
    return const ParentConsentResult(
      changed: true,
      textVersion: currentConsentTextVersion,
    );
  }

  @override
  Future<ParentConsentStatus> status() async => current;
}

void main() {
  late FakePlatform platform;
  late FakeRepository repository;
  late FakeConsentService consent;
  late SharedPreferences prefs;
  late NotificationController controller;
  late int consentChanges;
  String? uid;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    platform = FakePlatform();
    repository = FakeRepository();
    consent = FakeConsentService();
    consentChanges = 0;
    uid = 'parent-a';
    controller = NotificationController(
      platform: platform,
      repository: repository,
      consentService: consent,
      onConsentChanged: () => consentChanges++,
      prefs: prefs,
      currentUid: () => uid,
      remoteEnabled: true,
    );
  });
  tearDown(() => controller.dispose());

  test('refusal is non-blocking and never creates a token', () async {
    await controller.enable();
    await controller.showDemo();
    expect(controller.permitted, isFalse);
    expect(controller.enabled, isFalse);
    expect(platform.tokens, 0);
    expect(platform.demos, 0);
    expect(consent.records, isEmpty);
    expect(controller.message, contains('continua disponível'));
  });

  test(
    'opting into reminders records notifications and preserves purposes',
    () async {
      platform.permission = true;
      await controller.enable();
      expect(consent.records, [
        {
          'notifications': true,
          'marketing': true,
          'analytics': true,
          'usageData': false,
        },
      ]);
      expect(consentChanges, 1);
      expect(controller.enabled, isTrue);
      expect(controller.registered, isTrue);
    },
  );

  test(
    'failed consent write keeps device off and never registers it',
    () async {
      platform.permission = true;
      consent.failRecord = true;
      await controller.enable();
      expect(consent.records, [
        {
          'notifications': true,
          'marketing': true,
          'analytics': true,
          'usageData': false,
        },
      ]);
      expect(controller.enabled, isFalse);
      expect(controller.registered, isFalse);
      expect(platform.tokens, 0);
      expect(repository.registrations, isEmpty);
      expect(
        controller.message,
        contains('Não foi possível atualizar os avisos'),
      );
    },
  );

  test(
    'required base consent keeps reminders off with clear guidance',
    () async {
      platform.permission = true;
      consent.current = const ParentConsentStatus(required: true);
      await controller.enable();
      expect(consent.records, isEmpty);
      expect(controller.enabled, isFalse);
      expect(platform.tokens, 0);
      expect(controller.message, contains('Aceite os termos atuais'));
    },
  );

  test(
    'enabling a category records missing notifications consent first',
    () async {
      repository.stored = const NotificationPreferences(dailyReminder: false);
      await controller.refresh();
      await controller.save(
        controller.preferences.copyWith(dailyReminder: true),
      );
      expect(consent.records, [
        {
          'notifications': true,
          'marketing': true,
          'analytics': true,
          'usageData': false,
        },
      ]);
      expect(consentChanges, 1);
      expect(repository.stored.dailyReminder, isTrue);
      expect(repository.savedUids, ['parent-a']);
    },
  );

  test(
    'changing time or timezone alone does not record notification consent',
    () async {
      await controller.refresh();
      await controller.save(
        controller.preferences.copyWith(
          preferredTime: '19:30',
          timezone: 'America/Belem',
        ),
      );
      expect(consent.records, isEmpty);
      expect(repository.stored.preferredTime, '19:30');
      expect(repository.stored.timezone, 'America/Belem');
    },
  );

  test(
    'account switch during consent write cannot save old preferences',
    () async {
      repository.stored = const NotificationPreferences(dailyReminder: false);
      await controller.refresh();
      consent.recordGate = Completer<void>();
      final saving = controller.save(
        controller.preferences.copyWith(dailyReminder: true),
      );
      while (consent.records.isEmpty) {
        await Future<void>.delayed(Duration.zero);
      }
      uid = 'parent-b';
      consent.recordGate!.complete();
      await saving;
      expect(repository.savedUids, isEmpty);
    },
  );

  test(
    'demo mode shows a native demo without requesting an FCM token',
    () async {
      final demo = NotificationController(
        platform: platform,
        prefs: prefs,
        currentUid: () => null,
        remoteEnabled: false,
      );
      addTearDown(demo.dispose);
      platform.permission = true;
      await demo.enable();
      await demo.showDemo();
      expect(platform.demos, 1);
      expect(platform.tokens, 0);
      expect(demo.message, contains('Não é um envio remoto'));
    },
  );

  test('installation survives retries and opt-in is parent scoped', () async {
    platform.permission = true;
    await controller.enable();
    await controller.refresh();
    final first = repository.registrations.first.$2;
    expect(first['deviceId'], matches(RegExp(r'^[a-f0-9]{32}$')));
    expect(first['installationSecret'], matches(RegExp(r'^[a-f0-9]{64}$')));
    expect(repository.registrations.last.$2, first);
    uid = 'parent-b';
    await controller.refresh();
    expect(controller.enabled, isFalse);
    expect(repository.registrations, hasLength(2));
  });

  test('late token response cannot register for a previous parent', () async {
    platform.permission = true;
    platform.pendingToken = Completer<String?>();
    final enabling = controller.enable();
    while (platform.tokens == 0) {
      await Future<void>.delayed(Duration.zero);
    }
    uid = 'parent-b';
    platform.pendingToken!.complete('late-token');
    await enabling;
    expect(repository.registrations, isEmpty);
    expect(controller.registered, isFalse);
  });

  test(
    'logout still invalidates token and clears tray if unregister is offline',
    () async {
      platform.permission = true;
      await controller.enable();
      repository.failUnregister = true;
      await controller.detachForSignOut();
      expect(platform.stops, 1);
      expect(platform.clears, 1);
      expect(controller.registered, isFalse);
    },
  );

  test(
    'category/time preferences persist independently of OS permission',
    () async {
      await controller.save(
        const NotificationPreferences(
          dailyReminder: false,
          preferredTime: '19:30',
          timezone: 'America/Belem',
        ),
      );
      expect(repository.stored.dailyReminder, isFalse);
      expect(repository.stored.preferredTime, '19:30');
      expect(repository.stored.toMap()['marketing'], isFalse);
      expect(platform.tokens, 0);
      expect(consent.records, isEmpty);
    },
  );

  testWidgets('parent screen labels local demo and shows refusal guidance', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          notificationControllerProvider.overrideWithValue(controller),
        ],
        child: const MaterialApp(home: NotificationSettingsScreen()),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('Não testa o envio remoto'), findsOneWidget);
    await tester.tap(find.text('Ativar avisos neste aparelho'));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pumpAndSettle();
    expect(controller.message, contains('Você pode continuar usando o app'));
    await tester.scrollUntilVisible(
      find.textContaining('Você pode continuar usando o app'),
      200,
    );
    expect(
      find.textContaining('Você pode continuar usando o app'),
      findsOneWidget,
    );
    await tester.scrollUntilVisible(
      find.byKey(const Key('quiet-hours-note')),
      200,
    );
    expect(find.textContaining('21h e 6h59'), findsOneWidget);
    expect(platform.tokens, 0);
  });

  testWidgets(
    'web explains push is unavailable and hides activation controls',
    (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            isWebProvider.overrideWithValue(true),
            notificationControllerProvider.overrideWithValue(controller),
          ],
          child: const MaterialApp(home: NotificationSettingsScreen()),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.textContaining('O navegador ainda não recebe notificações push'),
        findsOneWidget,
      );
      expect(find.textContaining('abra o app para Android'), findsOneWidget);
      expect(find.text('Ativar avisos neste aparelho'), findsNothing);
      expect(find.text('Mostrar demonstração'), findsNothing);
      expect(find.textContaining('Android e iOS'), findsNothing);
    },
  );
}
