import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../tool/verify_build_version.dart' as version;

void main() {
  group('build version', () {
    test('pubspec +N drives versionName and versionCode', () {
      expect(version.pubspecBuildVersion('version: 0.1.0+1\n').name, '0.1.0');
      expect(version.pubspecBuildVersion('version: 0.1.0+12\n').code, 12);
      expect(version.pubspecBuildVersion('version: "2.3.4+7"\n').name, '2.3.4');
    });

    test('missing, malformed, zero or non-positive build number fails', () {
      for (final raw in [
        'version: 0.1.0\n',
        'version: 0.1.0+\n',
        'version: 0.1.0+0\n',
        'version: 0.1.0-1\n',
        'version: v0.1.0+1\n',
        'version: 0.1+1\n',
        'name: lele\n',
        'version: 0.1.0+1\nversion: 0.2.0+2\n',
        'version: 0.1.0+2100000001\n',
      ]) {
        expect(
          () => version.pubspecBuildVersion(raw),
          throwsFormatException,
          reason: raw,
        );
      }
    });

    test('Gradle values must match pubspec across every environment', () {
      const yaml = 'version: 0.1.0+4\n';
      final parsed = version.verifyBuildVersion(
        pubspecYaml: yaml,
        buildName: '0.1.0',
        buildCode: '4',
      );
      expect(parsed.name, '0.1.0');
      expect(parsed.code, 4);
      for (final values in [
        ('0.1.0', '3'),
        ('0.1.0', '0'),
        ('0.1.0', 'abc'),
        ('0.2.0', '4'),
        ('0.1.0-beta', '4'),
      ]) {
        expect(
          () => version.verifyBuildVersion(
            pubspecYaml: yaml,
            buildName: values.$1,
            buildCode: values.$2,
          ),
          throwsFormatException,
          reason: values.toString(),
        );
      }
    });

    test('repository pubspec.yaml carries an explicit +N', () {
      final parsed = version.pubspecBuildVersion(
        File('pubspec.yaml').readAsStringSync(),
      );
      expect(parsed.name, matches(RegExp(r'^[0-9]+\.[0-9]+\.[0-9]+$')));
      expect(parsed.code, greaterThanOrEqualTo(1));
    });
  });
}
