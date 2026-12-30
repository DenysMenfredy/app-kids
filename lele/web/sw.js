'use strict';

// Versioned service worker for the Letrando web/PWA shell.
//
// SW_VERSION is replaced after every build with a hash of the published files
// (backend/scripts/web_build_version.mjs); do not bump it by hand.
// Old cache buckets are removed in `activate`. The worker only handles
// same-origin GET requests for the app shell and static assets; Auth,
// Firestore, Functions and the Firebase JS SDK (cross-origin Google hosts)
// pass straight through untouched.
const SW_VERSION = 'lele-web-dev';
const CACHE_PREFIX = 'lele-web';
const SHELL_CACHE = `${CACHE_PREFIX}-shell-${SW_VERSION}`;
const RUNTIME_CACHE = `${CACHE_PREFIX}-runtime-${SW_VERSION}`;
const NAVIGATION_TIMEOUT_MS = 4000;

const scopeUrl = (path) => new URL(path, self.registration.scope).href;
const INDEX_URL = scopeUrl('index.html');
const ROOT_URL = scopeUrl('./');
const OFFLINE_URL = scopeUrl('offline.html');

// Must all exist in a valid web build. If any is missing the install fails
// instead of silently shipping a broken offline shell.
const CORE_SHELL = [
  './',
  'index.html',
  'offline.html',
  'manifest.json',
  'pwa.css',
  'pwa.js',
  'favicon.png',
  'icons/Icon-192.png',
  'icons/Icon-512.png',
  'icons/Icon-maskable-192.png',
  'icons/Icon-maskable-512.png',
  'flutter_bootstrap.js',
  'flutter.js',
  'main.dart.js',
];

// Build outputs Flutter emits for the JS/CanvasKit app. Precache is
// best-effort here so a future asset rename cannot break installation; any
// missed file is cached on first online fetch by the runtime handler.
const SHELL_ASSETS = [
  'assets/AssetManifest.bin',
  'assets/AssetManifest.bin.json',
  'assets/FontManifest.json',
  'assets/NOTICES',
  'assets/fonts/MaterialIcons-Regular.otf',
  'assets/fonts/fallback/Roboto-Regular.ttf',
  'assets/assets/fonts/Baloo2-Bold.ttf',
  'assets/assets/fonts/Baloo2-ExtraBold.ttf',
  'assets/assets/fonts/Baloo2-Medium.ttf',
  'assets/assets/fonts/Baloo2-SemiBold.ttf',
  'assets/assets/fonts/Nunito-Bold.ttf',
  'assets/assets/fonts/Nunito-ExtraBold.ttf',
  'assets/assets/fonts/Nunito-Regular.ttf',
  'assets/assets/fonts/Nunito-SemiBold.ttf',
  'assets/assets/images/google/g_logo.png',
  'assets/assets/images/google/2.0x/g_logo.png',
  'assets/assets/images/google/3.0x/g_logo.png',
  'assets/assets/images/onboarding/letter_blocks.png',
  'assets/assets/images/onboarding/mascot_reading.png',
  'assets/assets/images/onboarding/reading_together.png',
  'assets/shaders/ink_sparkle.frag',
  'assets/shaders/stretch_effect.frag',
  'canvaskit/canvaskit.js',
  'canvaskit/canvaskit.wasm',
  'canvaskit/chromium/canvaskit.js',
  'canvaskit/chromium/canvaskit.wasm',
];

const STATIC_EXTENSIONS =
  /\.(?:js|css|json|png|jpe?g|webp|svg|ico|ttf|otf|woff2?|wasm|frag|bin|symbols)$/i;

// Static public pages. They are documents of their own: caching one as the
// app shell would open the legal text instead of the app when offline.
const STATIC_PAGES = ['termos', 'privacidade', 'excluir-conta'].map(
  (path) => new URL(scopeUrl(path)).pathname,
);

function isStaticPage(pathname) {
  return STATIC_PAGES.includes(pathname.replace(/\/(?:index\.html)?$/, ''));
}

function isFirebaseReserved(pathname) {
  // Firebase Hosting reserves /__/* for Auth handlers, App Check and other
  // Firebase-managed endpoints. Never cache or intercept them.
  return pathname.startsWith('/__/');
}

function isSameOriginStaticAsset(url) {
  if (url.origin !== self.location.origin) return false;
  if (isFirebaseReserved(url.pathname)) return false;
  return STATIC_EXTENSIONS.test(url.pathname);
}

self.addEventListener('install', (event) => {
  event.waitUntil(
    (async () => {
      const cache = await caches.open(SHELL_CACHE);
      await cache.addAll(CORE_SHELL.map(scopeUrl));
      await Promise.allSettled(
        SHELL_ASSETS.map(async (path) => {
          const url = scopeUrl(path);
          if (await cache.match(url)) return;
          const response = await fetch(new Request(url, { cache: 'reload' }));
          if (!response.ok) throw new Error(`precache failed: ${path}`);
          await cache.put(url, response);
        }),
      );
      // Do not skipWaiting on install: pwa.js shows the update banner and
      // sends SKIP_WAITING when the person chooses to update.
    })(),
  );
});

self.addEventListener('activate', (event) => {
  event.waitUntil(
    (async () => {
      const current = new Set([SHELL_CACHE, RUNTIME_CACHE]);
      const keys = await caches.keys();
      await Promise.all(
        keys
          .filter(
            (key) => key.startsWith(`${CACHE_PREFIX}-`) && !current.has(key),
          )
          .map((key) => caches.delete(key)),
      );
      await self.clients.claim();
    })(),
  );
});

self.addEventListener('message', (event) => {
  if (event.data && event.data.type === 'SKIP_WAITING') {
    self.skipWaiting();
  }
});

async function fetchWithTimeout(request, timeoutMs) {
  let timer;
  try {
    return await Promise.race([
      fetch(request),
      new Promise((_, reject) => {
        timer = setTimeout(
          () => reject(new Error('navigation timeout')),
          timeoutMs,
        );
      }),
    ]);
  } finally {
    clearTimeout(timer);
  }
}

async function fallbackNavigation() {
  const cache = await caches.open(SHELL_CACHE);
  const cachedIndex =
    (await cache.match(INDEX_URL)) || (await cache.match(ROOT_URL));
  if (cachedIndex) return cachedIndex;
  const offline = await caches.match(OFFLINE_URL);
  if (offline) return offline;
  return new Response(
    '<!DOCTYPE html><html lang="pt-BR"><meta charset="utf-8">' +
      '<title>Letrando — Offline</title><p>Você está offline.</p></html>',
    {
      status: 503,
      headers: { 'Content-Type': 'text/html; charset=utf-8' },
    },
  );
}

async function staticPageNavigation(request) {
  try {
    return await fetch(request);
  } catch (_) {
    return (await caches.match(OFFLINE_URL)) || Response.error();
  }
}

async function networkFirstNavigation(request) {
  const cache = await caches.open(SHELL_CACHE);
  try {
    const response = await fetchWithTimeout(request, NAVIGATION_TIMEOUT_MS);
    if (response && response.ok) {
      cache.put(INDEX_URL, response.clone()).catch(() => {});
      return response;
    }
  } catch (_) {
    // Offline, DNS failure or slow network: serve the cached app shell.
  }
  return fallbackNavigation();
}

async function cacheFirst(request) {
  const shell = await caches.open(SHELL_CACHE);
  const runtime = await caches.open(RUNTIME_CACHE);
  const cached = (await shell.match(request)) || (await runtime.match(request));
  if (cached) return cached;
  try {
    const response = await fetch(request);
    if (response && response.ok) {
      runtime.put(request, response.clone()).catch(() => {});
    }
    return response;
  } catch (_) {
    return new Response('', { status: 504, statusText: 'Offline' });
  }
}

self.addEventListener('fetch', (event) => {
  const request = event.request;
  if (request.method !== 'GET') return;

  const url = new URL(request.url);
  // Only same-origin requests are handled. Auth, Firestore, Functions and
  // the Firebase JS SDK live on Google origins and are never intercepted.
  if (url.origin !== self.location.origin) return;
  if (isFirebaseReserved(url.pathname)) return;
  if (request.headers.has('range')) return;

  if (request.mode === 'navigate') {
    event.respondWith(
      isStaticPage(url.pathname)
        ? staticPageNavigation(request)
        : networkFirstNavigation(request),
    );
    return;
  }
  if (isSameOriginStaticAsset(url)) {
    event.respondWith(cacheFirst(request));
  }
});
