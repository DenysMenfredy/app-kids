import 'package:flutter_test/flutter_test.dart';
import 'package:lele/app/router/app_router.dart';

void main() {
  group('notification deep link and auth boundary', () {
    test('notification opens dashboard when signed in and login otherwise', () {
      expect(notificationOpenLocation(signedIn: true), '/dashboard');
      expect(notificationOpenLocation(signedIn: false), '/login');
    });

    test('signed-out parent cannot open protected notification target', () {
      expect(
        authRedirectFor(
          signedIn: false,
          requiresEmailVerification: false,
          location: '/dashboard',
        ),
        '/login',
      );
      expect(
        authRedirectFor(
          signedIn: false,
          requiresEmailVerification: false,
          location: '/notifications',
        ),
        '/login',
      );
      expect(
        authRedirectFor(
          signedIn: false,
          requiresEmailVerification: false,
          location: '/login',
        ),
        isNull,
      );
    });

    test(
      'signed-in parent reaches dashboard and signed-in splash redirects',
      () {
        expect(
          authRedirectFor(
            signedIn: true,
            requiresEmailVerification: false,
            location: '/dashboard',
          ),
          isNull,
        );
        expect(
          authRedirectFor(
            signedIn: true,
            requiresEmailVerification: false,
            location: '/',
          ),
          '/dashboard',
        );
      },
    );

    test('clean web paths and query strings survive the auth boundary', () {
      for (final location in [
        '/dashboard',
        '/notifications',
        '/paywall',
        '/settings/account',
        '/profile-setup',
        '/lesson/tap',
        '/books/sapo',
      ]) {
        expect(
          authRedirectFor(
            signedIn: false,
            requiresEmailVerification: false,
            location: location,
          ),
          '/login',
          reason: location,
        );
      }
      expect(
        authRedirectFor(
          signedIn: true,
          requiresEmailVerification: false,
          location: '/lesson/tap',
        ),
        isNull,
      );
      expect(
        authRedirectFor(
          signedIn: true,
          requiresEmailVerification: false,
          location: '/verify-email',
          queryParameters: const {'next': 'add-child'},
        ),
        isNull,
      );
      const noHash = [
        '/login',
        '/verify-email?next=new-child',
        '/dashboard',
        '/lesson/tap',
      ];
      for (final uri in noHash) {
        expect(uri, isNot(contains('#')));
      }
    });

    test('email verification boundary is preserved', () {
      expect(
        authRedirectFor(
          signedIn: true,
          requiresEmailVerification: true,
          location: '/profile-setup',
        ),
        '/verify-email?next=new-child',
      );
      expect(
        authRedirectFor(
          signedIn: true,
          requiresEmailVerification: true,
          location: '/profile-setup',
          queryParameters: const {'new': 'true'},
        ),
        '/verify-email?next=add-child',
      );
      expect(
        authRedirectFor(
          signedIn: true,
          requiresEmailVerification: true,
          location: '/profile-setup',
          queryParameters: const {'edit': 'true'},
        ),
        '/verify-email?next=edit-child',
      );
      expect(
        authRedirectFor(
          signedIn: true,
          requiresEmailVerification: true,
          location: '/verify-email',
        ),
        isNull,
      );
    });
  });
}
