'use strict';

// Registers the app's versioned service worker and wires the "new version"
// banner. Flutter's own service worker is not used (see flutter_bootstrap.js).
(function () {
  if (!('serviceWorker' in navigator)) return;

  var banner = document.getElementById('pwa-update');
  var reloadButton = document.getElementById('pwa-update-reload');
  var dismissButton = document.getElementById('pwa-update-dismiss');
  var waitingWorker = null;
  var reloadWhenActivated = false;
  var hadController = !!navigator.serviceWorker.controller;
  var dismissed = false;
  var lastUpdateCheck = 0;
  var UPDATE_CHECK_INTERVAL_MS = 30 * 60 * 1000;

  function showUpdateBanner() {
    if (!banner || dismissed) return;
    banner.hidden = false;
  }

  function hideUpdateBanner() {
    if (banner) banner.hidden = true;
  }

  if (dismissButton) {
    dismissButton.addEventListener('click', function () {
      dismissed = true;
      hideUpdateBanner();
    });
  }

  if (reloadButton) {
    reloadButton.addEventListener('click', function () {
      reloadWhenActivated = true;
      if (waitingWorker) {
        waitingWorker.postMessage({ type: 'SKIP_WAITING' });
      } else {
        window.location.reload();
      }
    });
  }

  navigator.serviceWorker.addEventListener('controllerchange', function () {
    if (reloadWhenActivated) {
      window.location.reload();
      return;
    }
    // The first install claims this page; that is not an update to announce.
    if (!hadController) {
      hadController = true;
      return;
    }
    showUpdateBanner();
  });

  window.addEventListener('load', function () {
    var swUrl = new URL('sw.js', document.baseURI);
    var scope = new URL('./', document.baseURI);
    navigator.serviceWorker
      .register(swUrl.href, { scope: scope.href })
      .then(function (registration) {
        function trackInstalling(worker) {
          if (!worker) return;
          worker.addEventListener('statechange', function () {
            if (
              worker.state === 'installed' &&
              navigator.serviceWorker.controller
            ) {
              waitingWorker = worker;
              showUpdateBanner();
            }
          });
        }

        if (registration.waiting && navigator.serviceWorker.controller) {
          waitingWorker = registration.waiting;
          showUpdateBanner();
        }

        registration.addEventListener('updatefound', function () {
          trackInstalling(registration.installing);
        });

        registration.update().catch(function () {});
        lastUpdateCheck = Date.now();

        document.addEventListener('visibilitychange', function () {
          if (document.visibilityState !== 'visible') return;
          if (Date.now() - lastUpdateCheck < UPDATE_CHECK_INTERVAL_MS) return;
          lastUpdateCheck = Date.now();
          registration.update().catch(function () {});
        });
      })
      .catch(function (error) {
        console.warn('Service worker registration failed:', error);
      });
  });
})();
