import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lele/core/consent/parent_consent.dart';
import 'package:lele/core/crash_reporting/crash_reporting.dart';
import 'package:lele/core/theme/app_theme.dart';
import 'package:lele/features/settings/presentation/account_settings_screen.dart';

class _FakeConsentService implements ParentConsentService {
  _FakeConsentService(this.current);

  ParentConsentStatus current;
  final records = <Map<String, bool>?>[];
  bool fail = false;

  @override
  Future<ParentConsentResult> record({Map<String, bool>? purposes}) async {
    records.add(purposes);
    if (fail) throw StateError('offline');
    current = ParentConsentStatus(
      required: false,
      purposes: Map<String, bool>.from(purposes ?? currentConsentPurposes),
    );
    return const ParentConsentResult(
      changed: true,
      textVersion: currentConsentTextVersion,
    );
  }

  @override
  Future<ParentConsentStatus> status() async => current;
}

void _useTallView(WidgetTester tester) {
  tester.view.physicalSize = const Size(540, 1800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

Future<void> _pumpSettings(
  WidgetTester tester,
  _FakeConsentService service, {
  bool supported = true,
  bool usageData = false,
}) async {
  _useTallView(tester);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        crashReportingSupportedProvider.overrideWithValue(supported),
        usageDataSupportedProvider.overrideWithValue(usageData),
        parentConsentServiceProvider.overrideWithValue(service),
        parentConsentStatusProvider.overrideWith(
          (ref) => ref.watch(parentConsentServiceProvider).status(),
        ),
      ],
      child: MaterialApp(
        theme: AppTheme.light,
        home: AccountSettingsScreen(signOutOverride: () async {}),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

bool _switchValue(WidgetTester tester) => tester
    .widget<SwitchListTile>(find.byKey(const Key('crash-reporting-switch')))
    .value;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('defaults off, records opt-in and preserves other purposes', (
    tester,
  ) async {
    final service = _FakeConsentService(
      const ParentConsentStatus(
        required: false,
        purposes: {
          'notifications': true,
          'marketing': false,
          'analytics': false,
        },
      ),
    );
    await _pumpSettings(tester, service);

    expect(find.text('Enviar relatórios de erro'), findsOneWidget);
    expect(find.textContaining('Não enviamos nome, e-mail'), findsOneWidget);
    expect(_switchValue(tester), isFalse);

    await tester.tap(find.byKey(const Key('crash-reporting-switch')));
    await tester.pumpAndSettle();

    expect(service.records, [
      {
        'notifications': true,
        'marketing': false,
        'analytics': true,
        'usageData': false,
      },
    ]);
    expect(_switchValue(tester), isTrue);
    expect(find.text('Ativado'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'revoking sends analytics false without touching other purposes',
    (tester) async {
      final service = _FakeConsentService(
        const ParentConsentStatus(
          required: false,
          purposes: {
            'notifications': true,
            'marketing': true,
            'analytics': true,
          },
        ),
      );
      await _pumpSettings(tester, service);
      expect(_switchValue(tester), isTrue);

      await tester.tap(find.byKey(const Key('crash-reporting-switch')));
      await tester.pumpAndSettle();

      expect(service.records, [
        {
          'notifications': true,
          'marketing': true,
          'analytics': false,
          'usageData': false,
        },
      ]);
      expect(_switchValue(tester), isFalse);
      expect(find.text('Desativado'), findsOneWidget);
    },
  );

  testWidgets('failed consent write keeps the switch off and shows an error', (
    tester,
  ) async {
    final service = _FakeConsentService(
      const ParentConsentStatus(
        required: false,
        purposes: {
          'notifications': false,
          'marketing': false,
          'analytics': false,
        },
      ),
    )..fail = true;
    await _pumpSettings(tester, service);

    await tester.tap(find.byKey(const Key('crash-reporting-switch')));
    await tester.pumpAndSettle();

    expect(_switchValue(tester), isFalse);
    expect(
      find.textContaining('Não foi possível salvar sua escolha'),
      findsOneWidget,
    );
  });

  testWidgets('required or unavailable consent leaves the switch disabled', (
    tester,
  ) async {
    final service = _FakeConsentService(
      const ParentConsentStatus(required: true),
    );
    await _pumpSettings(tester, service);

    final tile = tester.widget<SwitchListTile>(
      find.byKey(const Key('crash-reporting-switch')),
    );
    expect(tile.onChanged, isNull);
    expect(tile.value, isFalse);
  });

  testWidgets('local mode without Firebase hides the crash reporting option', (
    tester,
  ) async {
    final service = _FakeConsentService(ParentConsentStatus.granted);
    await _pumpSettings(tester, service, supported: false);

    expect(find.byKey(const Key('crash-reporting-switch')), findsNothing);
    expect(find.text('Privacidade e diagnóstico'), findsNothing);
  });

  testWidgets('usage data is a separate choice from crash reports', (
    tester,
  ) async {
    // A record from before the split: crash reports on, usage never asked.
    final service = _FakeConsentService(
      const ParentConsentStatus(
        required: false,
        purposes: {
          'notifications': false,
          'marketing': false,
          'analytics': true,
        },
      ),
    );
    await _pumpSettings(tester, service, usageData: true);

    SwitchListTile usage() => tester.widget<SwitchListTile>(
      find.byKey(const Key('usage-data-switch')),
    );
    expect(_switchValue(tester), isTrue);
    expect(usage().value, isFalse);
    expect(find.textContaining('a pontuação, a duração'), findsOneWidget);

    await tester.tap(find.byKey(const Key('usage-data-switch')));
    await tester.pumpAndSettle();
    expect(usage().value, isTrue);

    await tester.tap(find.byKey(const Key('crash-reporting-switch')));
    await tester.pumpAndSettle();
    expect(_switchValue(tester), isFalse);
    expect(usage().value, isTrue);
    expect(service.records.map((r) => (r!['analytics'], r['usageData'])), [
      (true, true),
      (false, true),
    ]);
  });

  testWidgets('the web offers usage data without crash reports', (
    tester,
  ) async {
    final service = _FakeConsentService(ParentConsentStatus.granted);
    await _pumpSettings(tester, service, supported: false, usageData: true);

    expect(find.byKey(const Key('crash-reporting-switch')), findsNothing);
    expect(find.byKey(const Key('usage-data-switch')), findsOneWidget);
  });
}
