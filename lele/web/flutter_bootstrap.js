{{flutter_js}}
{{flutter_build_config}}

// The app registers its own versioned service worker in pwa.js. Do not pass
// serviceWorkerSettings here: Flutter's bundled flutter_service_worker.js
// self-unregisters in Flutter 3.47 and would replace the real worker.
_flutter.loader.load();
