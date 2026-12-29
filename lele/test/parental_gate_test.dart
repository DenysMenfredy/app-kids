import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:lele/app/router/app_router.dart';
import 'package:lele/core/storage/local_storage.dart';
import 'package:lele/core/theme/app_theme.dart';
import 'package:lele/features/child_home/presentation/child_home_screen.dart';
import 'package:lele/features/dashboard/presentation/dashboard_screen.dart';
import 'package:lele/features/parental_gate/application/parental_gate.dart';
import 'package:lele/features/parental_gate/domain/parental_challenge.dart';
import 'package:lele/features/parental_gate/presentation/parental_gate_screen.dart';
import 'package:lele/features/paywall/presentation/paywall_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/app_fonts.dart';

String? redirect(ParentalGate gate, String uri, {bool signedIn = true}) =>
    parentalRedirectFor(gate: gate, signedIn: signedIn, uri: Uri.parse(uri));

void main() {
  setUpAll(loadAppFonts);

  group('challenge', () {
    test('only uses factors a small child cannot count out', () {
      final random = Random(1);
      for (var i = 0; i < 200; i++) {
        final challenge = ParentalChallenge.random(random);
        expect(challenge.left, inInclusiveRange(6, 9));
        expect(challenge.right, inInclusiveRange(6, 9));
      }
    });

    test('accepts the product and nothing else', () {
      const challenge = ParentalChallenge(7, 8);
      expect(challenge.accepts(' 56 '), isTrue);
      for (final wrong in ['', '55', '78', 'abc']) {
        expect(challenge.accepts(wrong), isFalse, reason: wrong);
      }
    });
  });

  group('gate', () {
    const challenge = ParentalChallenge(7, 8);

    test('starts locked and opens with the right answer', () {
      final gate = ParentalGate();
      expect(gate.unlocked, isFalse);
      expect(gate.submit(challenge, '56'), isTrue);
      expect(gate.unlocked, isTrue);
    });

    test('three wrong answers block even the right one for a while', () {
      var now = DateTime(2026);
      final gate = ParentalGate(now: () => now);
      for (var i = 0; i < ParentalGate.maxAttempts; i++) {
        expect(gate.submit(challenge, '1'), isFalse);
      }
      expect(gate.remainingCooldown, ParentalGate.cooldown);
      expect(gate.submit(challenge, '56'), isFalse);
      now = now.add(ParentalGate.cooldown);
      expect(gate.submit(challenge, '56'), isTrue);
    });
  });

  group('redirect', () {
    test('every parent screen is behind the gate after a cold start', () {
      for (final path in [
        '/dashboard',
        '/notifications',
        '/settings/account',
        '/paywall',
        '/profile-setup?new=true',
        '/assessment/questions',
      ]) {
        final target = Uri.parse(redirect(ParentalGate(), path)!);
        expect(target.path, '/parental-gate');
        expect(parentalGateDestination(target.queryParameters['from']), path);
      }
    });

    test('clean deep link keeps path and query through the parental gate', () {
      final target = Uri.parse(
        redirect(ParentalGate(), '/dashboard?tab=progress')!,
      );
      expect(target.path, '/parental-gate');
      expect(target.queryParameters['from'], '/dashboard?tab=progress');
      expect(target.toString(), isNot(contains('#')));
      expect(
        parentalGateDestination('/dashboard?tab=progress'),
        '/dashboard?tab=progress',
      );
    });

    test('child screens stay open and lock the parent area again', () {
      for (final path in ['/child', '/lesson/tap', '/reward', '/books/sapo']) {
        final gate = ParentalGate()..unlock();
        expect(redirect(gate, path), isNull);
        expect(gate.unlocked, isFalse, reason: path);
      }
    });

    test('signing in counts as the adult; merely starting up does not', () {
      final gate = ParentalGate();
      redirect(gate, '/', signedIn: false);
      redirect(gate, '/login');
      expect(gate.unlocked, isFalse);
      redirect(gate, '/login', signedIn: false);
      expect(redirect(gate, '/dashboard'), isNull);
    });

    test('the destination cannot leave the parent area', () {
      for (final from in [
        null,
        'https://example.com/dashboard',
        '//example.com/dashboard',
        '/child',
        '/parental-gate',
        '/dashboardx',
      ]) {
        expect(parentalGateDestination(from), '/dashboard', reason: '$from');
      }
    });
  });

  group('in the app', () {
    late ProviderContainer container;
    late GoRouter router;

    Future<void> settle(WidgetTester tester) async {
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
    }

    Future<void> open(WidgetTester tester, String location) async {
      tester.view.physicalSize = const Size(393, 851);
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(tester.view.reset);
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      container = ProviderContainer(
        overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
      );
      addTearDown(container.dispose);
      router = container.read(appRouterProvider);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp.router(
            theme: AppTheme.light,
            routerConfig: router,
          ),
        ),
      );
      router.go(location);
      await settle(tester);
    }

    int answerOnScreen(WidgetTester tester) {
      final question = tester
          .widget<Text>(find.textContaining('Quanto é'))
          .data!;
      return RegExp(r'\d+')
          .allMatches(question)
          .map((match) => int.parse(match[0]!))
          .reduce((a, b) => a * b);
    }

    Future<void> answer(WidgetTester tester, String value) async {
      await tester.enterText(find.byType(TextField), value);
      await tester.tap(find.text('Continuar'));
      await settle(tester);
    }

    testWidgets('the child home menu asks before opening the dashboard', (
      tester,
    ) async {
      await open(tester, '/child');
      await tester.tap(find.bySemanticsLabel('Abrir a área dos pais'));
      await settle(tester);
      expect(find.byType(ParentalGateScreen), findsOneWidget);
      expect(find.byType(DashboardScreen), findsNothing);

      await answer(tester, '1');
      expect(find.byType(ParentalGateScreen), findsOneWidget);
      expect(find.textContaining('Resposta incorreta'), findsOneWidget);

      await answer(tester, '${answerOnScreen(tester)}');
      expect(find.byType(DashboardScreen), findsOneWidget);

      router.go('/child');
      await settle(tester);
      router.go('/dashboard');
      await settle(tester);
      expect(find.byType(ParentalGateScreen), findsOneWidget);
    });

    testWidgets('a paywall pushed from the books goes through the gate', (
      tester,
    ) async {
      await open(tester, '/books');
      unawaited(router.pushNamed(AppRoutes.paywall));
      await settle(tester);
      expect(find.byType(ParentalGateScreen), findsOneWidget);
      await answer(tester, '${answerOnScreen(tester)}');
      expect(find.byType(PaywallScreen), findsOneWidget);
    });

    testWidgets('the child can always go back, and guessing gets blocked', (
      tester,
    ) async {
      await open(tester, '/dashboard');
      for (var i = 0; i < ParentalGate.maxAttempts; i++) {
        await answer(tester, '1');
      }
      expect(find.textContaining('Muitas tentativas'), findsOneWidget);
      await tester.tap(find.text('Ir para o modo criança'));
      await settle(tester);
      expect(find.byType(ChildHomeScreen), findsOneWidget);
    });
  });
}
