import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lele/core/platform/platform_providers.dart';
import 'package:lele/core/storage/local_storage.dart';
import 'package:lele/features/auth/application/auth_controller.dart';
import 'package:lele/features/auth/data/auth_repository.dart';
import 'package:lele/features/auth/domain/sign_in_outcome.dart';
import 'package:lele/features/notifications/application/notification_controller.dart';
import 'package:lele/features/notifications/domain/notification_ports.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _SilentNotificationPlatform implements NotificationPlatform {
  @override
  bool get supported => true;

  @override
  String get platform => 'test';

  @override
  Future<bool> allowed() async => true;

  @override
  Future<void> clear() async {}

  @override
  void dispose() {}

  @override
  Future<void> initialize({
    required void Function() onOpen,
    required void Function() onTokenRefresh,
  }) async {}

  @override
  Future<bool> requestPermission() async => true;

  @override
  Future<void> showDemo() async {}

  @override
  Future<void> stopRemote() async {}

  @override
  Future<String?> token() async => null;
}

class _RecordingAuth implements AuthRepository {
  _RecordingAuth(this.currentUserId);

  @override
  String? currentUserId;
  SharedPreferences? prefs;
  int signOutCalls = 0;
  bool? leavingUidClearedBeforeSignOut;

  @override
  Future<void> signIn({
    required String email,
    required String password,
  }) async {}

  @override
  Future<void> signUp({
    required String name,
    required String email,
    required String password,
  }) async {}

  @override
  Future<SignInOutcome> signInWithGoogle() async => SignInOutcome.returning;

  @override
  Future<SignInOutcome> signInWithApple() async => SignInOutcome.returning;

  @override
  Future<void> sendPasswordReset(String email) async {}

  @override
  Future<void> sendEmailVerification() async {}

  @override
  Future<bool> refreshEmailVerification() async => true;

  @override
  String? get currentUserEmail => null;

  @override
  bool get requiresEmailVerification => false;

  @override
  Future<void> signOut() async {
    signOutCalls++;
    final prefs = this.prefs;
    if (prefs != null) {
      leavingUidClearedBeforeSignOut =
          !prefs.containsKey('session.uid-a.childName') &&
          !prefs.containsKey('lesson.pending.v1.uid-a.child-a') &&
          !prefs.containsKey('books.uid-a.child-a.book-1') &&
          !prefs.containsKey('notifications.enabled.uid-a');
    }
    currentUserId = null;
  }
}

const _seed = <String, Object>{
  'session.uid-a.parentName': 'Mãe A',
  'session.uid-a.childName': 'Lia',
  'session.uid-a.childAge': 5,
  'session.uid-a.childId': 'child-a',
  'lesson.pending.v1.uid-a.child-a': '{}',
  'books.uid-a.child-a.book-1': '{"pageIndex":2,"contentVersion":1}',
  'notifications.enabled.uid-a': true,
  'session.uid-b.parentName': 'Pai B',
  'session.uid-b.childName': 'Caio',
  'lesson.pending.v1.uid-b.child-b': '{}',
  'books.uid-b.child-b.book-1': '{"pageIndex":1,"contentVersion":1}',
  'notifications.enabled.uid-b': true,
  'notifications.installation': 'installation-device',
  'notifications.secret': 'secret-device',
  'session.parentName': 'Demo',
  'session.childName': 'Sofia',
  'books.demo.child-demo.book-1': '{"pageIndex":0,"contentVersion":1}',
  'demo.xp': 120,
  'pwa.shell.marker': 'do-not-touch',
};

Future<
  ({ProviderContainer container, _RecordingAuth auth, SharedPreferences prefs})
>
_build({required String? uid, required bool isWeb}) async {
  SharedPreferences.setMockInitialValues(Map<String, Object>.from(_seed));
  final prefs = await SharedPreferences.getInstance();
  final auth = _RecordingAuth(uid)..prefs = prefs;
  final notifications = NotificationController(
    platform: _SilentNotificationPlatform(),
    prefs: prefs,
    currentUid: () => auth.currentUserId,
    remoteEnabled: false,
  );
  addTearDown(notifications.dispose);
  final container = ProviderContainer(
    overrides: [
      sharedPreferencesProvider.overrideWithValue(prefs),
      authRepositoryProvider.overrideWithValue(auth),
      isWebProvider.overrideWithValue(isWeb),
      notificationControllerProvider.overrideWithValue(notifications),
    ],
  );
  addTearDown(container.dispose);
  return (container: container, auth: auth, prefs: prefs);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('web sign-out clears the leaving UID before signing out', () async {
    final fixture = await _build(uid: 'uid-a', isWeb: true);

    await fixture.container.read(authControllerProvider).signOut();

    final prefs = fixture.prefs;
    for (final key in [
      'session.uid-a.parentName',
      'session.uid-a.childName',
      'session.uid-a.childAge',
      'session.uid-a.childId',
      'lesson.pending.v1.uid-a.child-a',
      'books.uid-a.child-a.book-1',
      'notifications.enabled.uid-a',
      'notifications.installation',
      'notifications.secret',
    ]) {
      expect(prefs.containsKey(key), isFalse, reason: key);
    }
    // Another parent on the same browser keeps their own cache.
    expect(prefs.getString('session.uid-b.parentName'), 'Pai B');
    expect(prefs.getString('session.uid-b.childName'), 'Caio');
    expect(prefs.getString('lesson.pending.v1.uid-b.child-b'), '{}');
    expect(
      prefs.getString('books.uid-b.child-b.book-1'),
      '{"pageIndex":1,"contentVersion":1}',
    );
    expect(prefs.getBool('notifications.enabled.uid-b'), isTrue);
    // Demo mode and anything else on the origin (PWA shell) stay untouched.
    expect(prefs.getString('session.parentName'), 'Demo');
    expect(prefs.getString('session.childName'), 'Sofia');
    expect(
      prefs.getString('books.demo.child-demo.book-1'),
      '{"pageIndex":0,"contentVersion":1}',
    );
    expect(prefs.getInt('demo.xp'), 120);
    expect(prefs.getString('pwa.shell.marker'), 'do-not-touch');

    expect(fixture.auth.signOutCalls, 1);
    expect(fixture.auth.leavingUidClearedBeforeSignOut, isTrue);
    expect(fixture.auth.currentUserId, isNull);
  });

  test('mobile sign-out keeps the offline session cache', () async {
    final fixture = await _build(uid: 'uid-a', isWeb: false);

    await fixture.container.read(authControllerProvider).signOut();

    final prefs = fixture.prefs;
    expect(prefs.getString('session.uid-a.parentName'), 'Mãe A');
    expect(prefs.getString('session.uid-a.childName'), 'Lia');
    expect(prefs.getInt('session.uid-a.childAge'), 5);
    expect(prefs.getString('session.uid-a.childId'), 'child-a');
    expect(prefs.getString('lesson.pending.v1.uid-a.child-a'), '{}');
    expect(
      prefs.getString('books.uid-a.child-a.book-1'),
      '{"pageIndex":2,"contentVersion":1}',
    );
    expect(prefs.getBool('notifications.enabled.uid-a'), isTrue);
    expect(
      prefs.getString('notifications.installation'),
      'installation-device',
    );
    expect(prefs.getString('notifications.secret'), 'secret-device');
    expect(fixture.auth.signOutCalls, 1);
    expect(fixture.auth.leavingUidClearedBeforeSignOut, isFalse);
  });

  test('web sign-out without an authenticated UID clears nothing', () async {
    final fixture = await _build(uid: null, isWeb: true);

    await fixture.container.read(authControllerProvider).signOut();

    expect(fixture.prefs.getString('session.uid-a.childName'), 'Lia');
    expect(fixture.prefs.getString('session.uid-b.childName'), 'Caio');
    expect(
      fixture.prefs.getString('books.uid-a.child-a.book-1'),
      '{"pageIndex":2,"contentVersion":1}',
    );
    expect(
      fixture.prefs.getString('notifications.installation'),
      'installation-device',
    );
    expect(fixture.prefs.getString('notifications.secret'), 'secret-device');
    expect(fixture.auth.signOutCalls, 1);
  });
}
