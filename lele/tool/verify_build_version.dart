import 'dart:io';

/// Google Play rejects versionCode above this value.
const maxPlayVersionCode = 2100000000;

class BuildVersion {
  const BuildVersion({required this.name, required this.code});

  final String name;
  final int code;
}

final _versionPattern = RegExp(
  r'^([0-9]+)\.([0-9]+)\.([0-9]+)\+([1-9][0-9]*)$',
);

String _pubspecVersion(String yaml) {
  final matches = RegExp(
    r'^version:\s*(.+?)\s*$',
    multiLine: true,
  ).allMatches(yaml).toList();
  if (matches.length != 1) {
    throw const FormatException(
      'pubspec.yaml deve ter uma única linha version: MAJOR.MINOR.PATCH+BUILD.',
    );
  }
  return matches.single
      .group(1)!
      .replaceAll('"', '')
      .replaceAll("'", '')
      .trim();
}

BuildVersion parseBuildVersion(String raw) {
  final match = _versionPattern.firstMatch(raw);
  if (match == null) {
    throw FormatException(
      'Versão inválida "$raw". Use MAJOR.MINOR.PATCH+BUILD com BUILD inteiro '
      'positivo; exemplo: 0.1.0+1.',
    );
  }
  final code = int.parse(match.group(4)!);
  if (code > maxPlayVersionCode) {
    throw FormatException(
      'versionCode $code excede o máximo do Google Play '
      '($maxPlayVersionCode).',
    );
  }
  return BuildVersion(
    name: '${match.group(1)}.${match.group(2)}.${match.group(3)}',
    code: code,
  );
}

BuildVersion pubspecBuildVersion(String yaml) =>
    parseBuildVersion(_pubspecVersion(yaml));

BuildVersion verifyBuildVersion({
  required String pubspecYaml,
  required String buildName,
  required String buildCode,
}) {
  final expected = pubspecBuildVersion(pubspecYaml);
  if (int.tryParse(buildCode) == null) {
    throw FormatException('versionCode recebido "$buildCode" não é inteiro.');
  }
  final actual = parseBuildVersion('$buildName+$buildCode');
  if (actual.name != expected.name || actual.code != expected.code) {
    throw FormatException(
      'Versão incoerente: pubspec.yaml declara '
      '${expected.name}+${expected.code}, mas o build recebeu '
      '${actual.name}+${actual.code}. Edite pubspec.yaml para mudar a versão '
      'e não sobrescreva --build-name/--build-number em um ambiente só.',
    );
  }
  return expected;
}

String? _option(List<String> args, String name) {
  for (final arg in args) {
    if (arg.startsWith('$name=')) return arg.substring(name.length + 1);
  }
  return null;
}

void main(List<String> args) {
  try {
    final pubspecPath = _option(args, '--pubspec') ?? 'pubspec.yaml';
    final name = _option(args, '--name');
    final code = _option(args, '--code');
    if (name == null || code == null) {
      throw const FormatException(
        'Use --name=... e --code=... com os valores de '
        'flutter.versionName e flutter.versionCode.',
      );
    }
    final file = File(pubspecPath);
    if (!file.existsSync()) {
      throw FormatException('pubspec.yaml não encontrado: $pubspecPath');
    }
    final version = verifyBuildVersion(
      pubspecYaml: file.readAsStringSync(),
      buildName: name,
      buildCode: code,
    );
    final tag = _option(args, '--tag');
    if (tag != null) {
      final expectedTag = 'v${version.name}';
      if (tag != expectedTag) {
        throw FormatException(
          'Tag "$tag" não corresponde ao versionName ${version.name} em '
          'pubspec.yaml (esperado $expectedTag).',
        );
      }
    }
    stdout.writeln(
      'Versão validada: ${version.name} (versionCode ${version.code}).',
    );
  } on FormatException catch (error) {
    stderr.writeln('Versão do build: ${error.message}');
    exitCode = 1;
  } on FileSystemException {
    stderr.writeln('Versão do build: não foi possível ler pubspec.yaml.');
    exitCode = 1;
  }
}
