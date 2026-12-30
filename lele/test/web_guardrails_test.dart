import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lele/core/config/app_config.dart';
import 'package:lele/core/crash_reporting/crash_reporting.dart';
import 'package:lele/core/platform/platform_providers.dart';
import 'package:lele/core/theme/app_theme.dart';
import 'package:lele/core/widgets/lele_button.dart';
import 'package:lele/features/auth/presentation/google_sign_in_button.dart';
import 'package:lele/features/auth/presentation/login_screen.dart';
import 'package:lele/features/auth/presentation/or_divider.dart';
import 'package:lele/features/auth/presentation/register_screen.dart';
import 'package:lele/features/learning/domain/module_access.dart';
import 'package:lele/features/paywall/application/store_catalog_provider.dart';
import 'package:lele/features/paywall/domain/plan.dart';
import 'package:lele/features/paywall/presentation/paywall_screen.dart';
import 'package:lele/features/settings/data/account_deletion_service.dart';
import 'package:lele/features/settings/domain/account_deletion.dart';
import 'package:lele/features/settings/domain/store_links.dart';
import 'package:lele/features/settings/presentation/account_settings_screen.dart';

class _FakeDeletionService implements AccountDeletionService {
  @override
  bool get supported => true;
  @override
  bool get isPasswordProvider => true;
  @override
  String? get email => 'synthetic@example.com';
  @override
  String? get providerId => 'password';

  @override
  Future<void> reauthenticateWithPassword(String password) async {}
  @override
  Future<void> reauthenticateWithProvider() async {}
  @override
  Future<AccountDeletionResult> request(String requestId) async =>
      const AccountDeletionResult(
        status: AccountDeletionStatus.requested,
        requestId: 'request-1',
        changed: true,
      );
  @override
  Future<void> clearLocalState() async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('web guardrail policies', () {
    test('Google Sign-In is hidden on web unless explicitly opted in', () {
      expect(googleSignInAvailable(isWeb: true, webEnabled: false), isFalse);
      expect(googleSignInAvailable(isWeb: true, webEnabled: true), isTrue);
      expect(googleSignInAvailable(isWeb: false, webEnabled: false), isTrue);
      expect(AppConfig.webGoogleSignInEnabled, isFalse);
    });

    test('portrait lock applies to phones only', () {
      expect(portraitLockEnabled(isWeb: true), isFalse);
      expect(portraitLockEnabled(isWeb: false), isTrue);
    });

    test('path URL strategy is applied on web only', () {
      var calls = 0;
      configureWebUrlStrategy(isWeb: true, usePath: () => calls++);
      expect(calls, 1);
      configureWebUrlStrategy(isWeb: false, usePath: () => calls++);
      expect(calls, 1);
    });

    test(
      'first-module-free and UID-wide Premium rules do not depend on web',
      () {
        for (var module = 1; module <= 7; module++) {
          expect(
            canOpenModule(
              moduleNumber: module,
              premium: false,
              firebaseEnabled: true,
            ),
            module == 1,
            reason: 'non-premium module $module',
          );
          expect(
            canOpenModule(
              moduleNumber: module,
              premium: true,
              firebaseEnabled: true,
            ),
            isTrue,
            reason: 'Android-origin Premium module $module',
          );
        }
      },
    );

    test('Crashlytics is unsupported on web even with Firebase enabled', () {
      expect(
        crashReportingSupportedFor(useFirebase: true, isWeb: true),
        isFalse,
      );
      expect(
        crashReportingSupportedFor(useFirebase: false, isWeb: false),
        isFalse,
      );
      expect(
        crashReportingSupportedFor(useFirebase: true, isWeb: false),
        isTrue,
      );
    });

    test('store links never send web users to the App Store', () {
      expect(
        storeSubscriptionsUri(isWeb: true, isIOS: true).host,
        'play.google.com',
      );
      expect(
        storeSubscriptionsUri(isWeb: false, isIOS: true).host,
        'apps.apple.com',
      );
      expect(
        storeSubscriptionsUri(isWeb: false, isIOS: false).host,
        'play.google.com',
      );
      expect(
        storeSubscriptionsLabel(isWeb: true, isIOS: true),
        'Abrir assinaturas na Google Play',
      );
      expect(
        storeSubscriptionsLabel(isWeb: false, isIOS: true),
        'Gerenciar assinaturas na App Store',
      );
      expect(
        storeSubscriptionsLabel(isWeb: false, isIOS: false),
        'Gerenciar assinaturas na Google Play',
      );
    });

    test('main.dart guards the portrait lock behind the web policy', () {
      final source = File('lib/main.dart').readAsStringSync();
      expect(source, contains('if (portraitLockEnabled(isWeb: kIsWeb))'));
      expect(source, contains('configureWebUrlStrategy(isWeb: kIsWeb);'));
      expect(
        RegExp(
          r'await SystemChrome\.setPreferredOrientations',
        ).hasMatch(source),
        isTrue,
      );
    });
  });

  group('web UI guardrails', () {
    testWidgets('login hides Google and the divider on web by default', (
      tester,
    ) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [isWebProvider.overrideWithValue(true)],
          child: const MaterialApp(home: LoginScreen()),
        ),
      );
      await tester.pump();

      expect(find.byType(GoogleSignInButton), findsNothing);
      expect(find.byType(OrDivider), findsNothing);
      expect(find.text('Entrar'), findsOneWidget);
    });

    testWidgets('login shows Google on web only with the opt-in flag', (
      tester,
    ) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            isWebProvider.overrideWithValue(true),
            webGoogleSignInEnabledProvider.overrideWithValue(true),
          ],
          child: const MaterialApp(home: LoginScreen()),
        ),
      );
      await tester.pump();

      expect(find.byType(GoogleSignInButton), findsOneWidget);
      expect(find.byType(OrDivider), findsOneWidget);
    });

    testWidgets('register hides Google and the divider on web by default', (
      tester,
    ) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [isWebProvider.overrideWithValue(true)],
          child: const MaterialApp(home: RegisterScreen()),
        ),
      );
      await tester.pump();

      expect(find.byType(GoogleSignInButton), findsNothing);
      expect(find.byType(OrDivider), findsNothing);
    });

    testWidgets('register shows Google on web with the opt-in flag', (
      tester,
    ) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            isWebProvider.overrideWithValue(true),
            webGoogleSignInEnabledProvider.overrideWithValue(true),
          ],
          child: const MaterialApp(home: RegisterScreen()),
        ),
      );
      await tester.pump();

      expect(find.byType(GoogleSignInButton), findsOneWidget);
      expect(find.byType(OrDivider), findsOneWidget);
    });

    testWidgets(
      'paywall on web says subscription is managed in the Android app',
      (tester) async {
        await tester.pumpWidget(
          ProviderScope(
            overrides: [isWebProvider.overrideWithValue(true)],
            child: const MaterialApp(home: PaywallScreen()),
          ),
        );
        await tester.pump();

        expect(
          find.textContaining('A assinatura do Letrando é gerenciada no app'),
          findsOneWidget,
        );
        expect(find.textContaining('não realiza compras'), findsOneWidget);
        expect(find.textContaining('Google Play'), findsWidgets);
        expect(find.text('Assinatura pelo app Android'), findsOneWidget);
        expect(find.text('Assinaturas em breve'), findsNothing);
        expect(find.textContaining('Google Play ou App Store'), findsNothing);
        expect(find.textContaining('R\$'), findsNothing);
        final button = tester.widget<LeleButton>(
          find.widgetWithText(LeleButton, 'Assinatura pelo app Android'),
        );
        expect(button.enabled, isFalse);
      },
    );

    testWidgets(
      'paywall on web hides plans and keeps checkout disabled even with a catalog',
      (tester) async {
        final container = ProviderContainer(
          overrides: [
            isWebProvider.overrideWithValue(true),
            storeCatalogProvider.overrideWithValue(const [
              Plan(
                id: 'annual',
                name: 'Anual',
                subtitle: '12 meses',
                price: 'R\$ 99,90',
              ),
            ]),
          ],
        );
        addTearDown(container.dispose);
        expect(container.read(storeCatalogProvider), hasLength(1));

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: const MaterialApp(home: PaywallScreen()),
          ),
        );
        await tester.pump();

        expect(find.text('Anual'), findsNothing);
        expect(find.text('R\$ 99,90'), findsNothing);
        expect(
          find.textContaining('gerenciada no app para Android'),
          findsOneWidget,
        );
        expect(find.text('Assinatura pelo app Android'), findsOneWidget);
        final button = tester.widget<LeleButton>(
          find.widgetWithText(LeleButton, 'Assinatura pelo app Android'),
        );
        expect(button.enabled, isFalse);
      },
    );

    test('web catalog defaults to empty so no purchase can be offered', () {
      final container = ProviderContainer(
        overrides: [isWebProvider.overrideWithValue(true)],
      );
      addTearDown(container.dispose);
      expect(container.read(storeCatalogProvider), isEmpty);
    });

    testWidgets(
      'account settings on web uses Android/Google Play copy and link',
      (tester) async {
        tester.view.physicalSize = const Size(540, 1800);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              isWebProvider.overrideWithValue(true),
              accountDeletionServiceProvider.overrideWithValue(
                _FakeDeletionService(),
              ),
            ],
            child: MaterialApp(
              theme: AppTheme.light,
              home: AccountSettingsScreen(signOutOverride: () async {}),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('crash-reporting-switch')), findsNothing);
        expect(
          find.textContaining('gerenciadas no app para Android'),
          findsOneWidget,
        );
        expect(find.text('Abrir assinaturas na Google Play'), findsOneWidget);
        expect(find.textContaining('App Store'), findsNothing);

        await tester.tap(find.text('Excluir minha conta'));
        await tester.pumpAndSettle();
        expect(
          find.textContaining('não cancela automaticamente'),
          findsOneWidget,
        );
        expect(
          find.textContaining('app Android (Google Play)'),
          findsOneWidget,
        );
        expect(find.textContaining('App Store'), findsNothing);
      },
    );
  });
}
