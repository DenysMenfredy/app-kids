import 'dart:io';

/// Permissions the app intentionally carries in its merged Android manifest.
/// Every entry needs a documented source and purpose in
/// docs/evidence/g2/release-hardening-2026-12-19.md. Any addition fails the
/// audit until it is reviewed.
const allowedPermissions = <String>{
  'android.permission.INTERNET',
  'android.permission.POST_NOTIFICATIONS',
  'android.permission.ACCESS_NETWORK_STATE',
  'android.permission.WAKE_LOCK',
  'android.permission.VIBRATE',
  'com.android.vending.BILLING',
  'com.google.android.c2dm.permission.RECEIVE',
  'com.google.android.providers.gsf.permission.READ_GSERVICES',
  'br.com.lele.lele.DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION',
};

const forbiddenPrivacyPermissions = <String>{
  'com.google.android.gms.permission.AD_ID',
  'android.permission.ACCESS_FINE_LOCATION',
  'android.permission.ACCESS_COARSE_LOCATION',
  'android.permission.ACCESS_BACKGROUND_LOCATION',
  'android.permission.CAMERA',
  'android.permission.RECORD_AUDIO',
  'android.permission.READ_CONTACTS',
  'android.permission.WRITE_CONTACTS',
  'android.permission.READ_CALL_LOG',
  'android.permission.READ_PHONE_STATE',
  'android.permission.READ_SMS',
  'android.permission.RECEIVE_SMS',
  'android.permission.SEND_SMS',
  'android.permission.READ_EXTERNAL_STORAGE',
  'android.permission.WRITE_EXTERNAL_STORAGE',
  'android.permission.READ_MEDIA_IMAGES',
  'android.permission.READ_MEDIA_VIDEO',
  'android.permission.READ_MEDIA_AUDIO',
  'android.permission.SYSTEM_ALERT_WINDOW',
  'android.permission.QUERY_ALL_PACKAGES',
  'android.permission.REQUEST_INSTALL_PACKAGES',
  'android.permission.GET_ACCOUNTS',
};

const requiredOffMetadata = <String>[
  'firebase_messaging_auto_init_enabled',
  'firebase_analytics_collection_enabled',
  'firebase_crashlytics_collection_enabled',
];

class ManifestAudit {
  const ManifestAudit({required this.permissions, required this.release});

  final List<String> permissions;
  final bool release;
}

String? _attribute(String tag, String attribute) {
  final match = RegExp('\\b$attribute="([^"]*)"').firstMatch(tag);
  return match?.group(1);
}

Map<String, String> _metadataValues(String xml) {
  final values = <String, String>{};
  for (final match in RegExp(
    r'<meta-data\b[^>]*>',
    multiLine: true,
  ).allMatches(xml)) {
    final tag = match.group(0)!;
    final name = _attribute(tag, 'android:name');
    if (name == null) continue;
    values[name] = _attribute(tag, 'android:value') ?? '';
  }
  return values;
}

ManifestAudit auditManifest(String xml, {required bool release}) {
  final permissions = RegExp(
    r'<uses-permission\b[^>]*\bandroid:name="([^"]+)"',
    multiLine: true,
  ).allMatches(xml).map((match) => match.group(1)!).toList()..sort();

  for (final permission in permissions) {
    if (forbiddenPrivacyPermissions.contains(permission)) {
      throw FormatException(
        'permissão sensível proibida no app infantil: $permission',
      );
    }
    if (!allowedPermissions.contains(permission)) {
      throw FormatException(
        'permissão nova fora da allowlist auditada: $permission '
        '(revise a origem, o uso e o Data Safety antes de permitir)',
      );
    }
  }

  final metadata = _metadataValues(xml);
  for (final name in requiredOffMetadata) {
    if (metadata[name] != 'false') {
      throw FormatException(
        'meta-data "$name" deve existir com android:value="false" '
        '(encontrado: ${metadata[name] ?? "ausente"}).',
      );
    }
  }

  final application = RegExp(
    r'<application\b[^>]*>',
    multiLine: true,
  ).firstMatch(xml)?.group(0);
  if (application == null) {
    throw const FormatException('tag <application> ausente no manifesto.');
  }
  if (_attribute(application, 'android:allowBackup') != 'false') {
    throw const FormatException(
      'android:allowBackup deve ser false no manifesto mesclado.',
    );
  }
  if (release) {
    if (_attribute(application, 'android:debuggable') == 'true') {
      throw const FormatException(
        'manifesto release não pode ter android:debuggable="true".',
      );
    }
    if (_attribute(application, 'android:usesCleartextTraffic') != 'false') {
      throw const FormatException(
        'manifesto release exige android:usesCleartextTraffic="false".',
      );
    }
    if (_attribute(application, 'android:networkSecurityConfig') != null) {
      throw const FormatException(
        'manifesto release não pode herdar networkSecurityConfig de emulador.',
      );
    }
  }
  return ManifestAudit(permissions: permissions, release: release);
}

String? _option(List<String> args, String name) {
  for (final arg in args) {
    if (arg.startsWith('$name=')) return arg.substring(name.length + 1);
  }
  return null;
}

void main(List<String> args) {
  try {
    final path = _option(args, '--manifest');
    if (path == null) {
      throw const FormatException(
        'Use --manifest=caminho/AndroidManifest.xml.',
      );
    }
    final file = File(path);
    if (!file.existsSync()) {
      throw FormatException('manifesto não encontrado: $path');
    }
    final release = args.contains('--release');
    final audit = auditManifest(file.readAsStringSync(), release: release);
    stdout.writeln(
      'Manifesto auditado (${release ? "release" : "debug"}): '
      '${audit.permissions.length} permissões permitidas, '
      '${requiredOffMetadata.length} flags de coleta desligadas, '
      'allowBackup=false${release ? ", cleartext=false, sem networkSecurityConfig" : ""}.',
    );
    for (final permission in audit.permissions) {
      stdout.writeln(' - $permission');
    }
  } on FormatException catch (error) {
    stderr.writeln('Manifesto Android: ${error.message}');
    exitCode = 1;
  } on FileSystemException {
    stderr.writeln('Manifesto Android: não foi possível ler o arquivo.');
    exitCode = 1;
  }
}
