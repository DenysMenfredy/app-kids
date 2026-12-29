import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:lele/app/router/app_router.dart';
import 'package:lele/core/consent/parent_consent.dart';
import 'package:lele/core/theme/app_theme.dart';
import 'package:lele/features/auth/presentation/parent_consent_gate.dart';
import 'package:lele/features/auth/presentation/register_screen.dart';
import 'package:lele/features/legal/domain/legal_document.dart';
import 'package:lele/features/legal/presentation/legal_document_screen.dart';
import 'package:lele/features/settings/presentation/account_settings_screen.dart';

import '../tool/build_legal_pages.dart' as pages;

class _ConsentRequired implements ParentConsentService {
  @override
  Future<ParentConsentResult> record({Map<String, bool>? purposes}) async =>
      const ParentConsentResult(
        changed: true,
        textVersion: currentConsentTextVersion,
      );

  @override
  Future<ParentConsentStatus> status() async =>
      const ParentConsentStatus(required: true);
}

GoRouter _router(Widget home) => GoRouter(
  routes: [
    GoRoute(path: '/', builder: (_, _) => home),
    for (final document in [LegalDocument.terms, LegalDocument.privacy])
      GoRoute(
        path: '/${document.slug}',
        builder: (_, _) => LegalDocumentScreen(document: document),
      ),
  ],
);

Future<void> _pump(WidgetTester tester, Widget home) async {
  tester.view.physicalSize = const Size(400, 1800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      child: MaterialApp.router(
        theme: AppTheme.light,
        routerConfig: _router(home),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _open(WidgetTester tester, String link) async {
  await tester.ensureVisible(find.text(link));
  await tester.tap(find.text(link));
  await tester.pumpAndSettle();
}

void main() {
  // The bundle caches futures from the previous test's fake clock.
  setUp(rootBundle.clear);

  test('public pages match the texts shown in the app', () {
    for (final document in LegalDocument.values) {
      expect(
        pages.legalPageFile(document).readAsStringSync(),
        pages.legalPageHtml(document),
        reason: 'Rode: dart tool/build_legal_pages.dart',
      );
    }
  });

  test('a draft says so, stays out of search and cannot reach production', () {
    // When the texts are approved this test changes with them, on purpose.
    expect(legalTextsApproved, isFalse);
    expect(pages.legalReleaseProblems(), isNotEmpty);
    for (final document in LegalDocument.values) {
      final html = pages.legalPageHtml(document);
      expect(html, contains(legalDraftNotice));
      expect(html, contains('<meta name="robots" content="noindex">'));
    }
  });

  test('parser covers the subset and rejects anything else', () {
    final blocks = parseLegalMarkdown(
      '# T\n\nOi **forte** [vazio].\n\n- a\n- b\n\n> q\n\n'
      '| A | B |\n| --- | --- |\n| 1 | 2 |',
    );
    expect(blocks.map((b) => b.runtimeType), [
      LegalHeading,
      LegalParagraph,
      LegalList,
      LegalQuote,
      LegalTable,
    ]);
    final spans = (blocks[1] as LegalParagraph).text;
    expect(spans[1].bold, isTrue);
    expect(spans[3].pending, isTrue);
    for (final bad in ['#### x', 'a\nb', '- a\nb', '| A |\n| - |\n| 1 | 2 |']) {
      expect(() => parseLegalMarkdown(bad), throwsFormatException);
    }
  });

  test('a signed-out visitor may read the texts', () {
    for (final location in ['/termos', '/privacidade']) {
      expect(
        authRedirectFor(
          signedIn: false,
          requiresEmailVerification: false,
          location: location,
        ),
        isNull,
      );
    }
  });

  testWidgets('sign-up opens both texts and keeps what was typed', (
    tester,
  ) async {
    await _pump(tester, const RegisterScreen());
    await tester.enterText(find.byType(TextField).first, 'Pessoa Teste');
    await _open(tester, 'Ler os Termos de Uso');
    expect(find.text('Termos de Uso do Letrando'), findsOneWidget);
    expect(find.text(legalDraftNotice), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('Voltar'));
    await tester.pumpAndSettle();
    expect(find.text('Pessoa Teste'), findsOneWidget);
    await _open(tester, 'Ler a Política de Privacidade');
    expect(find.text('Política de Privacidade do Letrando'), findsOneWidget);
  });

  testWidgets('settings link to the texts', (tester) async {
    await _pump(tester, const AccountSettingsScreen());
    await _open(tester, 'Ler a Política de Privacidade');
    expect(find.text('Política de Privacidade do Letrando'), findsOneWidget);
  });

  testWidgets('the consent gate opens a text without a router and returns', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(400, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    // Mounted the way app.dart does it: above the navigator.
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          parentConsentStatusProvider.overrideWith(
            (ref) async => const ParentConsentStatus(required: true),
          ),
          parentConsentServiceProvider.overrideWithValue(_ConsentRequired()),
        ],
        child: MaterialApp.router(
          theme: AppTheme.light,
          routerConfig: _router(const SizedBox()),
          builder: (_, child) => ParentConsentGate(child: child!),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await _open(tester, 'Ler os Termos de Uso');
    expect(find.text('Termos de Uso do Letrando'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('Voltar'));
    await tester.pumpAndSettle();
    expect(find.text('Precisamos do seu aceite'), findsOneWidget);
  });

  testWidgets('the consent dialog opens a text on top and stays open', (
    tester,
  ) async {
    await _pump(
      tester,
      Consumer(
        builder: (context, ref, _) => TextButton(
          onPressed: () => showParentConsentDialog(context, ref),
          child: const Text('abrir'),
        ),
      ),
    );
    await _open(tester, 'abrir');
    await _open(tester, 'Ler os Termos de Uso');
    expect(
      find.text('Termos de Uso do Letrando').hitTestable(),
      findsOneWidget,
    );
    await tester.tap(find.bySemanticsLabel('Voltar'));
    await tester.pumpAndSettle();
    expect(find.text('Aceite os termos atuais').hitTestable(), findsOneWidget);
  });
}
