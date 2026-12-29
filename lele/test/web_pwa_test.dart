import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../tool/audit_web_shell.dart' as audit;

void main() {
  group('web/PWA shell audit', () {
    test(
      'source web shell passes manifest, index, service worker and offline checks',
      () {
        audit.auditWebShell(Directory('web'));
      },
    );

    test('manifest is pt-BR, branded, installable and has checked icons', () {
      final manifest = audit.decodeManifest(
        File('web/manifest.json').readAsStringSync(),
      );
      expect(manifest['lang'], 'pt-BR');
      expect(manifest['name'], contains('Letrando'));
      expect(manifest['short_name'], 'Letrando');
      expect(manifest['description'], isNot(contains('Flutter')));
      expect(manifest['orientation'], 'any');
      expect(manifest['display'], 'standalone');
      expect(manifest['start_url'], '/');
      expect(manifest['scope'], '/');
      expect(manifest['theme_color'], '#FF7A45');
      expect(manifest['background_color'], '#FDF6EC');
      for (final icon in manifest['icons'] as List) {
        final map = icon as Map<String, dynamic>;
        final size = int.parse((map['sizes'] as String).split('x').first);
        final (width, height) = audit.pngDimensions(
          File('web/${map['src']}').readAsBytesSync(),
        );
        expect((width, height), (size, size), reason: map['src'] as String);
      }
    });

    test(
      'service worker is versioned, precaches the shell and bypasses Firebase',
      () {
        final source = File('web/sw.js').readAsStringSync();
        expect(RegExp("const SW_VERSION = '[^']+'").hasMatch(source), isTrue);
        final core = audit.coreShellEntries(source);
        expect(
          core,
          containsAll(['index.html', 'offline.html', 'main.dart.js']),
        );
        expect(source, contains("request.mode === 'navigate'"));
        expect(source, contains('url.origin !== self.location.origin'));
        expect(source, contains("pathname.startsWith('/__/')"));
        expect(source, contains('SKIP_WAITING'));
        expect(source, contains('caches.delete'));
        for (final host in [
          'firestore.googleapis.com',
          'identitytoolkit.googleapis.com',
          'cloudfunctions.net',
        ]) {
          expect(source, isNot(contains(host)));
        }
      },
    );

    test(
      'Flutter bootstrap does not register the deprecated Flutter worker',
      () {
        final source = File('web/flutter_bootstrap.js').readAsStringSync();
        expect(source, isNot(contains('serviceWorkerSettings:')));
        expect(source, isNot(contains("register('flutter_service_worker.js")));
        expect(source, contains('_flutter.loader.load();'));
      },
    );

    test('custom bootstrap with serviceWorkerSettings is rejected', () {
      expect(
        () => audit.verifyBootstrap(
          '{{flutter_js}}\n_flutter.loader.load({serviceWorkerSettings: {}});',
        ),
        throwsFormatException,
      );
    });

    test('template manifest or unversioned worker are rejected', () {
      final manifest = audit.decodeManifest(
        File('web/manifest.json').readAsStringSync(),
      );
      expect(
        () => audit.verifyManifest({
          ...manifest,
          'orientation': 'portrait-primary',
        }, webDirectory: Directory('web')),
        throwsFormatException,
      );
      expect(
        () => audit.verifyManifest({
          ...manifest,
          'description': 'A new Flutter project.',
        }, webDirectory: Directory('web')),
        throwsFormatException,
      );
      final sw = File('web/sw.js').readAsStringSync();
      expect(
        () => audit.verifyServiceWorker(sw.replaceAll('SW_VERSION', 'X')),
        throwsFormatException,
      );
      expect(
        () => audit.verifyServiceWorker(
          sw.replaceFirst(
            "self.addEventListener('message'",
            "self.addEventListener('messagex'",
          ),
        ),
        throwsFormatException,
      );
    });

    test(
      'shell resolves from the root base and falls back for clean routes',
      () {
        final index = File('web/index.html').readAsStringSync();
        expect(index, contains('<base href="\$FLUTTER_BASE_HREF">'));
        final sw = File('web/sw.js').readAsStringSync();
        expect(sw, contains("request.mode === 'navigate'"));
        expect(sw, contains('return fallbackNavigation();'));
        expect(sw, contains('cache.match(INDEX_URL)'));
        final pwa = File('web/pwa.js').readAsStringSync();
        expect(pwa, contains('document.baseURI'));
      },
    );

    test('index uses brand metadata and keeps browser zoom enabled', () {
      final source = File('web/index.html').readAsStringSync();
      expect(source, contains('<html lang="pt-BR">'));
      expect(source, isNot(contains('user-scalable=no')));
      expect(source, isNot(contains('A new Flutter project')));
      expect(source, contains('id="pwa-update"'));
      expect(File('web/offline.html').existsSync(), isTrue);
      expect(File('web/pwa.js').existsSync(), isTrue);
    });

    test('manifest JSON uses no template colour or title markers', () {
      final raw = File('web/manifest.json').readAsStringSync();
      final manifest = jsonDecode(raw) as Map<String, dynamic>;
      expect(manifest['name'], isNot('lele'));
      expect(raw, isNot(contains('#0175C2')));
      expect(raw, isNot(contains('portrait-primary')));
    });
  });
}
