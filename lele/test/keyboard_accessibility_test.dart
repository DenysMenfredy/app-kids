import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:lele/app/router/app_router.dart';
import 'package:lele/core/audio/feedback_cues.dart';
import 'package:lele/core/services/feedback_service.dart';
import 'package:lele/core/services/tts_service.dart';
import 'package:lele/core/storage/local_storage.dart';
import 'package:lele/core/theme/app_theme.dart';
import 'package:lele/core/widgets/lele_button.dart';
import 'package:lele/core/widgets/lele_card.dart';
import 'package:lele/features/lesson/application/lesson_session_controller.dart';
import 'package:lele/features/lesson/application/lesson_stats_controller.dart';
import 'package:lele/features/lesson/presentation/activities/tap_activity_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _SilentFeedback implements FeedbackService {
  @override
  Future<void> play(FeedbackCue cue) async {}
  @override
  Future<void> warmUp() async {}
  @override
  Future<void> dispose() async {}
}

class _SilentTts extends TtsService {
  @override
  Future<void> speak(String text) async {}
  @override
  Future<void> warmUp() async {}
  @override
  Future<void> stop() async {}
}

bool _hasClickCursor(WidgetTester tester, Finder scope) {
  return tester
      .widgetList<MouseRegion>(
        find.descendant(of: scope, matching: find.byType(MouseRegion)),
      )
      .any((region) => region.cursor == SystemMouseCursors.click);
}

Future<ProviderContainer> _pumpTapActivity(WidgetTester tester) async {
  tester.view.physicalSize = const Size(1170, 2532);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  tester.platformDispatcher.accessibilityFeaturesTestValue =
      const FakeAccessibilityFeatures(disableAnimations: true);
  addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);

  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  final container = ProviderContainer(
    overrides: [
      sharedPreferencesProvider.overrideWithValue(prefs),
      ttsServiceProvider.overrideWithValue(_SilentTts()),
      feedbackServiceProvider.overrideWithValue(_SilentFeedback()),
    ],
  );
  addTearDown(container.dispose);
  expect(await container.read(lessonSessionProvider).start(), isTrue);

  Widget stub(String name) => Scaffold(body: Center(child: Text('@$name')));
  final router = GoRouter(
    initialLocation: '/lesson/tap',
    routes: [
      GoRoute(
        path: '/lesson',
        name: AppRoutes.lessonIntro,
        builder: (_, _) => stub('lessonIntro'),
        routes: [
          GoRoute(
            path: 'tap',
            name: AppRoutes.activityTap,
            builder: (_, _) => const TapActivityScreen(),
          ),
          GoRoute(
            path: 'match',
            name: AppRoutes.activityMatch,
            builder: (_, _) => stub('match'),
          ),
          GoRoute(
            path: 'trace',
            name: AppRoutes.activityTrace,
            builder: (_, _) => stub('trace'),
          ),
          GoRoute(
            path: 'listen',
            name: AppRoutes.activityListen,
            builder: (_, _) => stub('listen'),
          ),
          GoRoute(
            path: 'story',
            name: AppRoutes.activityStory,
            builder: (_, _) => stub('story'),
          ),
        ],
      ),
      GoRoute(
        path: '/reward',
        name: AppRoutes.reward,
        builder: (_, _) => stub('reward'),
      ),
      GoRoute(
        path: '/child',
        name: AppRoutes.childHome,
        builder: (_, _) => stub('childHome'),
      ),
    ],
  );
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp.router(theme: AppTheme.light, routerConfig: router),
    ),
  );
  await tester.pumpAndSettle();
  return container;
}

void main() {
  testWidgets(
    'LeleButton is reachable by Tab and activates on Enter and Space',
    (tester) async {
      var taps = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: LeleButton(label: 'Testar', onPressed: () => taps++),
            ),
          ),
        ),
      );
      await tester.pump();

      final button = find.byType(LeleButton);
      expect(_hasClickCursor(tester, button), isTrue);

      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      expect(FocusManager.instance.primaryFocus, isNotNull);

      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      expect(taps, 1);

      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await tester.pump();
      expect(taps, 2);
    },
  );

  testWidgets('disabled LeleButton is skipped by Tab and never activates', (
    tester,
  ) async {
    var taps = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: LeleButton(
              label: 'Testar',
              enabled: false,
              onPressed: () => taps++,
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    final button = find.byType(LeleButton);
    expect(_hasClickCursor(tester, button), isFalse);

    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pump();
    expect(taps, 0);
  });

  testWidgets(
    'tappable LeleCard works with Tab, Enter, Space and click cursor',
    (tester) async {
      var taps = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: LeleCard(
                onTap: () => taps++,
                semanticLabel: 'Cartão de teste',
                child: const Text('Cartão de teste'),
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      final card = find.byType(LeleCard);
      expect(_hasClickCursor(tester, card), isTrue);

      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      expect(taps, 1);

      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await tester.pump();
      expect(taps, 2);
    },
  );

  testWidgets(
    'activity letter card activates by keyboard and shows pointer cursor',
    (tester) async {
      final handle = tester.ensureSemantics();
      final container = await _pumpTapActivity(tester);

      // The demo lesson's tap target is D.
      final card = find.bySemanticsLabel('Letra D');
      expect(card, findsOneWidget);
      expect(_hasClickCursor(tester, card), isTrue);

      final text = find.descendant(of: card, matching: find.text('D'));
      final node = Focus.of(tester.element(text));
      node.requestFocus();
      await tester.pump();

      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      expect(container.read(lessonStatsProvider).correctAnswers, 1);
      expect(find.text('Muito bem! ★'), findsOneWidget);

      // Let the post-answer navigation timer finish before the test ends.
      await tester.pump(const Duration(milliseconds: 1200));
      await tester.pumpAndSettle();
      handle.dispose();
    },
  );
}
