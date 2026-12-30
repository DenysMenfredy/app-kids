import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lele/app/app.dart';
import 'package:lele/core/audio/feedback_cues.dart';
import 'package:lele/core/services/feedback_service.dart';
import 'package:lele/core/services/tts_service.dart';
import 'package:lele/core/storage/local_storage.dart';
import 'package:lele/core/widgets/lele_button.dart';
import 'package:lele/core/widgets/letter_card.dart';
import 'package:lele/core/widgets/motion.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/silent_audio.dart';

late SilentTts tts;
late RecordingFeedback feedback;

Future<void> pumpApp(WidgetTester tester) async {
  tts = SilentTts();
  feedback = RecordingFeedback();
  // Model a phone-sized viewport instead of the 800x600 default.
  tester.view.physicalSize = const Size(1170, 2532);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);

  // Looping mascot animations respect reduce-motion; disabling them lets
  // pumpAndSettle terminate.
  tester.platformDispatcher.accessibilityFeaturesTestValue =
      const FakeAccessibilityFeatures(disableAnimations: true);
  addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);

  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        ttsServiceProvider.overrideWithValue(tts),
        feedbackServiceProvider.overrideWithValue(feedback),
      ],
      child: const LeleApp(),
    ),
  );
  await tester.pump();
}

void main() {
  testWidgets('splash screen shows brand and CTA', (tester) async {
    await pumpApp(tester);
    expect(find.text('Letrando'), findsOneWidget);
    expect(find.text('Aprender a ler brincando'), findsOneWidget);
    expect(find.text('Brincar agora'), findsOneWidget);
  });

  testWidgets('a miss is recoverable and a second one earns a hint', (
    tester,
  ) async {
    await pumpApp(tester);
    await tester.tap(find.text('Brincar agora'));
    await tester.pumpAndSettle();

    for (final wrong in ['B', 'O']) {
      expect(find.byType(PulsingWidget), findsNothing);
      await tester.tap(find.widgetWithText(LetterCard, wrong));
      await tester.pump(const Duration(milliseconds: 700));
      expect(find.widgetWithText(LeleButton, 'Continuar'), findsNothing);
    }
    expect(feedback.cues, [FeedbackCue.wrong, FeedbackCue.wrong]);
    expect(
      find.ancestor(
        of: find.widgetWithText(LetterCard, 'A'),
        matching: find.byType(PulsingWidget),
      ),
      findsOneWidget,
    );

    await tester.tap(find.widgetWithText(LetterCard, 'A'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(LeleButton, 'Continuar'), findsOneWidget);
  });

  testWidgets('a parent can skip the activity, or sign in right away', (
    tester,
  ) async {
    await pumpApp(tester);
    await tester.tap(find.text('Brincar agora'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sou o responsável, pular'));
    await tester.pumpAndSettle();
    expect(find.text('Agora é com você'), findsOneWidget);

    await tester.tap(find.text('Já tenho conta'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(LeleButton, 'Entrar'), findsOneWidget);
  });

  testWidgets('parent completes onboarding to the dashboard', (tester) async {
    await pumpApp(tester);

    // Splash → a taste of the app → the pitch to the parent.
    await tester.tap(find.text('Brincar agora'));
    await tester.pumpAndSettle();
    expect(tts.spoken.single, contains('Toque na letra A'));
    await tester.tap(find.widgetWithText(LetterCard, 'A'));
    await tester.pumpAndSettle();
    expect(feedback.cues, [FeedbackCue.celebrate]);
    await tester.tap(find.widgetWithText(LeleButton, 'Continuar'));
    await tester.pumpAndSettle();
    expect(find.text('Agora é com você'), findsOneWidget);
    await tester.tap(find.widgetWithText(LeleButton, 'Criar conta'));
    await tester.pumpAndSettle();

    // Register (fake auth resolves after a short latency).
    expect(
      find.text('Conta para os pais — leva menos de 2 minutos.'),
      findsOneWidget,
    );
    // Every field is required now, so fill the form as a parent would.
    final registerFields = find.byType(TextField);
    await tester.enterText(registerFields.at(0), 'Camila');
    await tester.enterText(registerFields.at(1), 'camila@example.com');
    await tester.enterText(registerFields.at(2), 'segredo123');

    // Nothing is created until the parent ticks the box themselves.
    final terms = find.byType(CheckboxListTile);
    expect(tester.widget<CheckboxListTile>(terms).value, isFalse);
    await tester.ensureVisible(find.widgetWithText(LeleButton, 'Criar conta'));
    await tester.tap(find.widgetWithText(LeleButton, 'Criar conta'));
    await tester.pumpAndSettle();
    expect(find.text('Marque esta opção para criar a conta.'), findsOneWidget);
    await tester.ensureVisible(terms);
    await tester.tap(terms);
    await tester.pumpAndSettle();
    expect(find.text('Marque esta opção para criar a conta.'), findsNothing);
    await tester.ensureVisible(find.widgetWithText(LeleButton, 'Criar conta'));
    await tester.tap(find.widgetWithText(LeleButton, 'Criar conta'));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();

    // Child profile.
    expect(find.text('Quem vai aprender?'), findsOneWidget);
    await tester.tap(find.widgetWithText(LeleButton, 'Continuar'));
    await tester.pumpAndSettle();

    // Assessment intro + 3 questions.
    await tester.tap(find.widgetWithText(LeleButton, 'Vamos lá'));
    await tester.pumpAndSettle();
    const firstOptions = ['Ainda não', 'Ainda não', 'Raramente'];
    for (var i = 0; i < firstOptions.length; i++) {
      expect(find.text('PERGUNTA ${i + 1} DE 3'), findsOneWidget);
      await tester.tap(find.text(firstOptions[i]).first);
      await tester.pumpAndSettle();
    }

    // Result → dashboard.
    expect(find.text('Jornada pronta!'), findsOneWidget);
    await tester.tap(find.widgetWithText(LeleButton, 'Ir para o painel'));
    await tester.pumpAndSettle();
    expect(find.text('Olá, Camila'), findsOneWidget);
    expect(find.text('Entrar no modo criança'), findsOneWidget);
  });
}
