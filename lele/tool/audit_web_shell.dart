import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

/// Audits the checked-in web/PWA shell and, when given a build directory, the
/// generated Flutter web output. Run directly:
///
///   dart tool/audit_web_shell.dart --source=web
///   dart tool/audit_web_shell.dart --source=web --build=build/web
///
/// Every failure is a [FormatException] with a single actionable message.
void main(List<String> args) {
  String? option(String name) {
    for (final arg in args) {
      if (arg.startsWith('$name=')) return arg.substring(name.length + 1);
    }
    return null;
  }

  try {
    final source = Directory(option('--source') ?? 'web');
    auditWebShell(source);
    final build = option('--build');
    if (build != null) auditBuiltWebShell(Directory(build));
    stdout.writeln(
      'Web shell audit OK: manifest, index, service worker and offline fallback'
      '${build == null ? ' (source)' : ' (source + $build)'}.',
    );
  } on FormatException catch (error) {
    stderr.writeln('Web shell: ${error.message}');
    exitCode = 1;
  }
}

const templateMarkers = [
  'A new Flutter project',
  'Flutter Demo',
  '#0175C2',
  'portrait-primary',
];

const brandThemeColor = '#FF7A45';
const brandBackgroundColor = '#FDF6EC';

Map<String, dynamic> decodeManifest(String source) {
  final decoded = jsonDecode(source);
  if (decoded is! Map<String, dynamic>) {
    throw const FormatException('manifest.json precisa ser um objeto JSON.');
  }
  return decoded;
}

void auditWebShell(Directory directory) {
  if (!directory.existsSync()) {
    throw FormatException('Diretório web ausente: ${directory.path}.');
  }
  final manifest = _read(directory, 'manifest.json');
  final index = _read(directory, 'index.html');
  final bootstrap = _read(directory, 'flutter_bootstrap.js');
  final serviceWorker = _read(directory, 'sw.js');
  final pwa = _read(directory, 'pwa.js');
  final offline = _read(directory, 'offline.html');
  _read(directory, 'pwa.css');

  verifyManifest(decodeManifest(manifest), webDirectory: directory);
  verifyIndexHtml(index);
  verifyBootstrap(bootstrap);
  verifyServiceWorker(serviceWorker);
  verifyPwaScript(pwa);
  verifyOfflineHtml(offline);
}

/// Audits source files and the generated `build/web` output together.
void auditBuiltWebShell(Directory buildDirectory) {
  if (!buildDirectory.existsSync()) {
    throw FormatException('Build web ausente: ${buildDirectory.path}.');
  }
  for (final required in [
    'index.html',
    'manifest.json',
    'flutter_bootstrap.js',
    'flutter.js',
    'main.dart.js',
    'sw.js',
    'pwa.js',
    'offline.html',
    'pwa.css',
    'favicon.png',
  ]) {
    if (!File(_join(buildDirectory, required)).existsSync()) {
      throw FormatException('Build web sem $required.');
    }
  }
  verifyIndexHtml(_read(buildDirectory, 'index.html'));
  verifyManifest(
    decodeManifest(_read(buildDirectory, 'manifest.json')),
    webDirectory: buildDirectory,
  );
  final bootstrap = _read(buildDirectory, 'flutter_bootstrap.js');
  verifyBootstrap(bootstrap);
  if (!bootstrap.contains('_flutter.buildConfig')) {
    throw const FormatException(
      'flutter_bootstrap.js do build sem _flutter.buildConfig.',
    );
  }
  final serviceWorker = _read(buildDirectory, 'sw.js');
  verifyServiceWorker(serviceWorker);
  verifyPwaScript(_read(buildDirectory, 'pwa.js'));
  verifyOfflineHtml(_read(buildDirectory, 'offline.html'));

  for (final entry in coreShellEntries(serviceWorker)) {
    final path = entry == './' ? 'index.html' : entry;
    if (!File(_join(buildDirectory, path)).existsSync()) {
      throw FormatException('Build web sem o arquivo precacheado $entry.');
    }
  }
  for (final entry in shellAssetEntries(serviceWorker)) {
    if (!File(_join(buildDirectory, entry)).existsSync()) {
      throw FormatException(
        'Build web sem o asset precacheado $entry. Gere com '
        '--no-web-resources-cdn para incluir CanvasKit local.',
      );
    }
  }
}

String _join(Directory directory, String name) =>
    '${directory.path}${Platform.pathSeparator}$name';

String _read(Directory directory, String name) {
  final file = File(_join(directory, name));
  if (!file.existsSync()) {
    throw FormatException('Arquivo web ausente: ${file.path}.');
  }
  return file.readAsStringSync();
}

void verifyManifest(
  Map<String, dynamic> manifest, {
  required Directory webDirectory,
}) {
  String text(String key) {
    final value = manifest[key];
    if (value is! String || value.trim().isEmpty) {
      throw FormatException('manifest.json sem "$key".');
    }
    return value;
  }

  final name = text('name');
  final shortName = text('short_name');
  final description = text('description');
  if (!name.contains('Letrando') || shortName != 'Letrando') {
    throw const FormatException(
      'manifest.json precisa usar a marca Letrando em name/short_name.',
    );
  }
  if (description == 'A new Flutter project.') {
    throw const FormatException(
      'manifest.json ainda tem descrição de template.',
    );
  }
  if (text('lang') != 'pt-BR') {
    throw const FormatException('manifest.json precisa de lang pt-BR.');
  }
  if (text('display') != 'standalone') {
    throw const FormatException('manifest.json precisa de display standalone.');
  }
  if (text('orientation') != 'any') {
    throw const FormatException(
      'manifest.json precisa de orientation any para permitir paisagem.',
    );
  }
  if (text('start_url') != '/' || text('scope') != '/') {
    throw const FormatException(
      'manifest.json precisa de start_url e scope na raiz (/).',
    );
  }
  if (text('theme_color').toUpperCase() != brandThemeColor ||
      text('background_color').toUpperCase() != brandBackgroundColor) {
    throw const FormatException(
      'manifest.json precisa das cores da marca ($brandThemeColor / '
      '$brandBackgroundColor).',
    );
  }
  for (final marker in templateMarkers) {
    if (name.contains(marker) ||
        shortName.contains(marker) ||
        description.contains(marker)) {
      throw FormatException('manifest.json ainda contém "$marker".');
    }
  }

  final icons = manifest['icons'];
  if (icons is! List || icons.isEmpty) {
    throw const FormatException('manifest.json sem ícones.');
  }
  final seen = <String>{};
  for (final entry in icons) {
    if (entry is! Map<String, dynamic>) {
      throw const FormatException('Ícone inválido no manifest.json.');
    }
    final src = entry['src'];
    final sizes = entry['sizes'];
    final type = entry['type'];
    final purpose = entry['purpose'] ?? 'any';
    if (src is! String || sizes is! String || type != 'image/png') {
      throw const FormatException('Ícone do manifest.json incompleto.');
    }
    if (sizes != '192x192' && sizes != '512x512') {
      throw FormatException('Ícone $src com tamanho não conferido: $sizes.');
    }
    final purposeOk =
        purpose is String &&
        purpose.split(RegExp(r'\s+')).any((p) => p == 'any' || p == 'maskable');
    if (!purposeOk) {
      throw FormatException('Ícone $src com purpose inválido: $purpose.');
    }
    final file = File(_join(webDirectory, src));
    if (!file.existsSync()) {
      throw FormatException('Ícone listado no manifest não existe: $src.');
    }
    final (width, height) = pngDimensions(file.readAsBytesSync());
    final expected = int.parse(sizes.split('x').first);
    if (width != expected || height != expected) {
      throw FormatException(
        'Ícone $src mede ${width}x$height, manifest declara $sizes.',
      );
    }
    seen.add('$purpose:$sizes');
  }
  for (final required in [
    'any:192x192',
    'any:512x512',
    'maskable:192x192',
    'maskable:512x512',
  ]) {
    if (!seen.contains(required)) {
      throw FormatException('manifest.json sem ícone $required.');
    }
  }
}

(int, int) pngDimensions(Uint8List bytes) {
  const signature = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A];
  if (bytes.length < 24) {
    throw const FormatException('Ícone PNG truncado.');
  }
  for (var i = 0; i < signature.length; i++) {
    if (bytes[i] != signature[i]) {
      throw const FormatException('Ícone não é um PNG válido.');
    }
  }
  final data = ByteData.sublistView(bytes);
  return (data.getUint32(16), data.getUint32(20));
}

void verifyIndexHtml(String source) {
  if (!RegExp(
    '<html[^>]*\\blang="pt-BR"',
    caseSensitive: false,
  ).hasMatch(source)) {
    throw const FormatException('index.html precisa de <html lang="pt-BR">.');
  }
  final title = RegExp(
    '<title>([^<]*)</title>',
    caseSensitive: false,
  ).firstMatch(source)?.group(1)?.trim();
  if (title == null || !title.contains('Letrando')) {
    throw const FormatException('index.html precisa do título da marca Letrando.');
  }
  if (title.toLowerCase() == 'lele') {
    throw const FormatException('index.html ainda usa o título de template.');
  }
  if (!RegExp(
    '<meta[^>]*name="description"[^>]*content="([^"]+)"',
  ).hasMatch(source)) {
    throw const FormatException('index.html sem meta description.');
  }
  for (final marker in templateMarkers) {
    if (source.contains(marker)) {
      throw FormatException('index.html ainda contém "$marker".');
    }
  }
  for (final required in [
    'name="theme-color"',
    'content="$brandThemeColor"',
    'rel="manifest"',
    'href="manifest.json"',
    'rel="apple-touch-icon"',
    'name="apple-mobile-web-app-title"',
    'content="Letrando"',
    'src="flutter_bootstrap.js"',
    'src="pwa.js"',
    'id="pwa-update"',
    'id="pwa-update-reload"',
    'id="pwa-update-dismiss"',
    '<noscript>',
  ]) {
    if (!source.contains(required)) {
      throw FormatException('index.html sem "$required".');
    }
  }
  if (RegExp(
    r'user-scalable\s*=\s*no',
    caseSensitive: false,
  ).hasMatch(source)) {
    throw const FormatException(
      'index.html não pode bloquear zoom (user-scalable=no).',
    );
  }
  if (source.contains('flutter_service_worker.js')) {
    throw const FormatException(
      'index.html não deve registrar o service worker padrão do Flutter.',
    );
  }
}

void verifyBootstrap(String source) {
  // In a built file the bundled flutter.js loader precedes buildConfig and
  // mentions serviceWorkerSettings in its own implementation. Only our
  // template/call after buildConfig decides whether the Flutter worker is
  // requested.
  final marker = source.lastIndexOf('_flutter.buildConfig');
  final callSection = marker == -1 ? source : source.substring(marker);
  final withoutComments = callSection
      .replaceAll(RegExp(r'/\*[\s\S]*?\*/'), '')
      .replaceAll(RegExp(r'^\s*//.*$', multiLine: true), '');
  if (withoutComments.contains('serviceWorkerSettings')) {
    throw const FormatException(
      'flutter_bootstrap.js não pode passar serviceWorkerSettings: o worker '
      'do Flutter se auto-desregistra e substituiria o sw.js.',
    );
  }
  if (!RegExp(
    r'_flutter\.loader\.load\s*\(\s*\)\s*;',
  ).hasMatch(withoutComments)) {
    throw const FormatException(
      'flutter_bootstrap.js precisa chamar _flutter.loader.load() sem config '
      'de service worker do Flutter.',
    );
  }
}

List<String> coreShellEntries(String serviceWorker) =>
    _quotedEntries(serviceWorker, 'CORE_SHELL').toList();

List<String> shellAssetEntries(String serviceWorker) =>
    _quotedEntries(serviceWorker, 'SHELL_ASSETS').toList();

Iterable<String> _quotedEntries(String source, String constant) sync* {
  final match = RegExp(
    'const\\s+$constant\\s*=\\s*\\[([\\s\\S]*?)\\];',
  ).firstMatch(source);
  if (match == null) {
    throw FormatException('sw.js sem a lista $constant.');
  }
  for (final entry in RegExp("'([^']+)'").allMatches(match.group(1)!)) {
    yield entry.group(1)!;
  }
}

void verifyServiceWorker(String source) {
  final version = RegExp(
    "const SW_VERSION = '([^']+)'",
  ).firstMatch(source)?.group(1);
  if (version == null || version.trim().length < 4) {
    throw const FormatException('sw.js sem SW_VERSION versionado.');
  }
  for (final required in [
    'CACHE_PREFIX',
    'SHELL_CACHE',
    'RUNTIME_CACHE',
    r'${SW_VERSION}',
    "self.addEventListener('install'",
    "self.addEventListener('activate'",
    "self.addEventListener('fetch'",
    "self.addEventListener('message'",
    'SKIP_WAITING',
    'self.skipWaiting()',
    'self.clients.claim()',
    'caches.delete',
    'request.mode === \'navigate\'',
    'fallbackNavigation',
    'OFFLINE_URL',
    'url.origin !== self.location.origin',
    'request.method !== \'GET\'',
    "pathname.startsWith('/__/')",
  ]) {
    if (!source.contains(required)) {
      throw FormatException('sw.js sem "$required".');
    }
  }
  final core = coreShellEntries(source).toList();
  for (final required in [
    'index.html',
    'offline.html',
    'manifest.json',
    'flutter_bootstrap.js',
    'main.dart.js',
  ]) {
    if (!core.contains(required)) {
      throw FormatException('sw.js não precacheia $required.');
    }
  }
  for (final forbidden in [
    'firestore.googleapis.com',
    'identitytoolkit.googleapis.com',
    'cloudfunctions.net',
    'securetoken.googleapis.com',
    'firebaseio.com',
  ]) {
    if (source.contains(forbidden)) {
      throw FormatException('sw.js não deve referenciar $forbidden.');
    }
  }
}

void verifyPwaScript(String source) {
  for (final required in [
    "new URL('sw.js', document.baseURI)",
    'navigator.serviceWorker',
    '.register(',
    'registration.update()',
    "postMessage({ type: 'SKIP_WAITING' })",
    "addEventListener('controllerchange'",
    "addEventListener('updatefound'",
    "getElementById('pwa-update')",
  ]) {
    if (!source.contains(required)) {
      throw FormatException('pwa.js sem "$required".');
    }
  }
  if (source.contains('flutter_service_worker.js')) {
    throw const FormatException(
      'pwa.js não deve registrar o worker padrão do Flutter.',
    );
  }
}

void verifyOfflineHtml(String source) {
  if (!source.contains('lang="pt-BR"') ||
      !source.contains('offline') ||
      !source.contains('pwa.css') ||
      !source.contains('href="/"')) {
    throw const FormatException(
      'offline.html precisa ser pt-BR, estilizado e ter link de retorno.',
    );
  }
}
