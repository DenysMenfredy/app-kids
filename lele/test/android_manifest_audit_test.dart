import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../tool/audit_android_manifest.dart' as audit;

String manifestFixture({
  Iterable<String> extraPermissions = const [],
  bool allowBackup = false,
  bool cleartext = false,
  bool debugNetworkConfig = false,
  bool debuggable = false,
  String analytics = 'false',
  String crashlytics = 'false',
  String messaging = 'false',
}) {
  final permissions = [
    ...audit.allowedPermissions,
    ...extraPermissions,
  ].map((name) => '<uses-permission android:name="$name" />').join('\n');
  return '''
<manifest xmlns:android="http://schemas.android.com/apk/res/android"
    package="br.com.lele.lele">
    $permissions
    <application
        android:allowBackup="$allowBackup"
        android:usesCleartextTraffic="$cleartext"
        ${debugNetworkConfig ? 'android:networkSecurityConfig="@xml/firebase_emulator_network_security_config"' : ''}
        ${debuggable ? 'android:debuggable="true"' : ''}
        android:label="Letrando">
        <meta-data android:name="firebase_messaging_auto_init_enabled" android:value="$messaging" />
        <meta-data android:name="firebase_analytics_collection_enabled" android:value="$analytics" />
        <meta-data android:name="firebase_crashlytics_collection_enabled" android:value="$crashlytics" />
    </application>
</manifest>
''';
}

void main() {
  group('merged manifest audit', () {
    test('accepts the audited allowlist with collection flags off', () {
      final result = audit.auditManifest(manifestFixture(), release: true);
      expect(result.permissions, audit.allowedPermissions.toList()..sort());
      for (final removed in [
        'android.permission.USE_BIOMETRIC',
        'android.permission.USE_FINGERPRINT',
      ]) {
        expect(result.permissions, isNot(contains(removed)));
      }
    });

    test('rejects sensitive or unallowlisted permissions', () {
      for (final permission in [
        'com.google.android.gms.permission.AD_ID',
        'android.permission.CAMERA',
        'android.permission.RECORD_AUDIO',
        'android.permission.ACCESS_FINE_LOCATION',
        'android.permission.READ_CONTACTS',
        'android.permission.NEW_UNREVIEWED_PERMISSION',
        'android.permission.USE_BIOMETRIC',
        'android.permission.USE_FINGERPRINT',
      ]) {
        expect(
          () => audit.auditManifest(
            manifestFixture(extraPermissions: [permission]),
            release: true,
          ),
          throwsFormatException,
          reason: permission,
        );
      }
    });

    test('rejects analytics, Crashlytics or messaging auto-init left on', () {
      for (final fixture in [
        manifestFixture(analytics: 'true'),
        manifestFixture(crashlytics: 'true'),
        manifestFixture(messaging: 'true'),
        manifestFixture(analytics: ''),
      ]) {
        expect(
          () => audit.auditManifest(fixture, release: true),
          throwsFormatException,
        );
      }
    });

    test(
      'release rejects cleartext policy, debug network config and backup',
      () {
        expect(
          () => audit.auditManifest(
            manifestFixture(cleartext: true),
            release: true,
          ),
          throwsFormatException,
        );
        expect(
          () => audit.auditManifest(
            manifestFixture(debugNetworkConfig: true),
            release: true,
          ),
          throwsFormatException,
        );
        expect(
          () => audit.auditManifest(
            manifestFixture(debuggable: true),
            release: true,
          ),
          throwsFormatException,
        );
        expect(
          () => audit.auditManifest(
            manifestFixture(allowBackup: true),
            release: true,
          ),
          throwsFormatException,
        );
      },
    );

    test('debug build may carry the emulator network policy only in debug', () {
      final debug = manifestFixture(debugNetworkConfig: true, debuggable: true);
      expect(audit.auditManifest(debug, release: false).release, isFalse);
      expect(
        () => audit.auditManifest(debug, release: true),
        throwsFormatException,
      );
    });
  });

  group('source manifests', () {
    test('main manifest pins privacy flags and removes biometric perms', () {
      final main = File(
        'android/app/src/main/AndroidManifest.xml',
      ).readAsStringSync();
      expect(main, contains('android:allowBackup="false"'));
      expect(main, contains('android:usesCleartextTraffic="false"'));
      expect(main, contains('firebase_messaging_auto_init_enabled'));
      expect(main, contains('firebase_analytics_collection_enabled'));
      expect(main, contains('firebase_crashlytics_collection_enabled'));
      expect(main, contains('android.permission.USE_BIOMETRIC'));
      expect(main, contains('android.permission.USE_FINGERPRINT'));
      expect(RegExp('tools:node="remove"').allMatches(main).length, 2);
      expect(main, isNot(contains('networkSecurityConfig')));
      expect(main, isNot(contains('usesCleartextTraffic="true"')));
    });

    test('emulator cleartext policy stays in debug and profile only', () {
      for (final source in ['debug', 'profile']) {
        final xml = File(
          'android/app/src/$source/AndroidManifest.xml',
        ).readAsStringSync();
        expect(xml, contains('firebase_emulator_network_security_config'));
      }
    });
  });
}
