import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lele/core/storage/account_local_state.dart';
import 'package:lele/core/storage/local_storage.dart';
import 'package:lele/core/theme/app_theme.dart';
import 'package:lele/features/session/application/child_provider.dart';
import 'package:lele/features/session/application/session_controller.dart';
import 'package:lele/features/session/domain/child_profile.dart';
import 'package:lele/features/session/domain/child_record.dart';
import 'package:lele/features/settings/data/account_deletion_service.dart';
import 'package:lele/features/settings/data/child_deletion_service.dart';
import 'package:lele/features/settings/domain/account_deletion.dart';
import 'package:lele/features/settings/domain/child_deletion.dart';
import 'package:lele/features/settings/presentation/account_settings_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _lia = ChildRecord(
  id: 'child-a',
  profile: ChildProfile(name: 'Lia', age: 5, avatar: ChildAvatar.teal),
);
const _caio = ChildRecord(
  id: 'child-b',
  profile: ChildProfile(name: 'Caio', age: 4, avatar: ChildAvatar.orange),
);

class _FakeAccount implements AccountDeletionService {
  bool wrongPassword = false;
  int accountRequests = 0;

  @override
  bool get supported => true;
  @override
  bool get isPasswordProvider => true;
  @override
  String? get email => 'synthetic@example.com';
  @override
  String? get providerId => 'password';

  @override
  Future<void> reauthenticateWithPassword(String password) async {
    if (wrongPassword) {
      throw const AccountDeletionFailure(
        AccountDeletionFailureCode.reauthRequired,
        'Senha incorreta.',
      );
    }
  }

  @override
  Future<void> reauthenticateWithProvider() async {}
  @override
  Future<AccountDeletionResult> request(String requestId) async {
    accountRequests++;
    throw StateError('must not delete the account');
  }

  @override
  Future<void> clearLocalState() async {}
}

class _FakeChildren implements ChildDeletionService {
  final deleted = <String>[];

  @override
  Future<ChildDeletionStatus> delete(String childId) async {
    deleted.add(childId);
    return ChildDeletionStatus.completed;
  }
}

void main() {
  test('only the deleted child loses its cached state', () async {
    SharedPreferences.setMockInitialValues({
      'lesson.pending.v1.uid.a': '{}',
      'lesson.pending.v1.uid.ab': '{}',
      'books.uid.a.book': 'x',
      'books.uid.ab.book': 'x',
      'books.other.a.book': 'x',
    });
    final prefs = await SharedPreferences.getInstance();
    await clearChildLocalState(prefs, 'uid', 'a');
    expect(prefs.getKeys(), {
      'lesson.pending.v1.uid.ab',
      'books.uid.ab.book',
      'books.other.a.book',
    });
  });

  test('server answers map to the states and messages of one profile', () {
    expect(
      childDeletionStatusFrom({'status': 'processing'}),
      ChildDeletionStatus.processing,
    );
    expect(
      () => childDeletionStatusFrom({'status': 'other'}),
      throwsA(isA<AccountDeletionFailure>()),
    );
    expect(
      childDeletionFailureFrom(
        code: 'failed-precondition',
        details: {'code': 'reauth_required'},
      ).message,
      isNot(contains('conta')),
    );
  });

  testWidgets('deletes the chosen child after the password and nothing else', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(400, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({'session.childId': _lia.id});
    final prefs = await SharedPreferences.getInstance();
    final account = _FakeAccount()..wrongPassword = true;
    final children = _FakeChildren();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          accountDeletionServiceProvider.overrideWithValue(account),
          childDeletionServiceProvider.overrideWithValue(children),
          remoteChildrenProvider.overrideWithValue(
            const AsyncData([_lia, _caio]),
          ),
        ],
        child: MaterialApp(
          theme: AppTheme.light,
          home: AccountSettingsScreen(signOutOverride: () async {}),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final container = ProviderScope.containerOf(
      tester.element(find.byType(AccountSettingsScreen)),
    );
    expect(container.read(sessionProvider).childId, _lia.id);

    await tester.tap(find.text('Excluir perfil').first);
    await tester.pumpAndSettle();
    expect(find.text('Excluir o perfil de Lia?'), findsOneWidget);
    final confirm = find.descendant(
      of: find.byType(AlertDialog),
      matching: find.text('Excluir perfil'),
    );

    await tester.tap(confirm);
    await tester.pumpAndSettle();
    expect(find.text('Informe sua senha para continuar.'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'Senha12345');
    await tester.tap(confirm);
    await tester.pumpAndSettle();
    expect(find.text('Senha incorreta.'), findsOneWidget);
    expect(children.deleted, isEmpty);

    account.wrongPassword = false;
    await tester.tap(confirm);
    await tester.pumpAndSettle();
    expect(children.deleted, [_lia.id]);
    expect(account.accountRequests, 0);
    expect(find.text('O perfil de Lia foi excluído.'), findsOneWidget);
    expect(container.read(sessionProvider).childId, isNot(_lia.id));
  });
}
