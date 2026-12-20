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
