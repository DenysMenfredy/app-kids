import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/config/app_config.dart';
import '../../core/firebase/firebase_providers.dart';
import '../../features/assessment/presentation/assessment_intro_screen.dart';
import '../../features/assessment/presentation/assessment_question_screen.dart';
import '../../features/assessment/presentation/assessment_result_screen.dart';
import '../../features/auth/presentation/email_verification_screen.dart';
import '../../features/auth/presentation/login_screen.dart';
import '../../features/auth/presentation/register_screen.dart';
import '../../features/books/presentation/book_reader_screen.dart';
import '../../features/books/presentation/books_screen.dart';
import '../../features/child_home/presentation/child_home_screen.dart';
import '../../features/child_profile/presentation/profile_setup_screen.dart';
import '../../features/dashboard/presentation/dashboard_screen.dart';
import '../../features/legal/domain/legal_document.dart';
import '../../features/legal/presentation/legal_document_screen.dart';
import '../../features/lesson/presentation/activities/listen_activity_screen.dart';
import '../../features/lesson/presentation/activities/match_activity_screen.dart';
import '../../features/lesson/presentation/activities/story_activity_screen.dart';
import '../../features/lesson/presentation/activities/tap_activity_screen.dart';
import '../../features/lesson/presentation/activities/trace_activity_screen.dart';
import '../../features/lesson/presentation/lesson_intro_screen.dart';
import '../../features/notifications/presentation/notification_settings_screen.dart';
import '../../features/onboarding/presentation/splash_screen.dart';
import '../../features/onboarding/presentation/try_activity_screen.dart';
import '../../features/onboarding/presentation/welcome_screen.dart';
import '../../features/parental_gate/application/parental_gate.dart';
import '../../features/parental_gate/presentation/parental_gate_screen.dart';
import '../../features/paywall/presentation/paywall_screen.dart';
import '../../features/reward/presentation/reward_screen.dart';
import '../../features/session/presentation/child_profile_gate.dart';
import '../../features/settings/presentation/account_settings_screen.dart';

/// Route names — use these with `context.goNamed` so paths can change freely.
abstract final class AppRoutes {
  static const splash = 'splash';
  static const tryIt = 'tryIt';
  static const welcome = 'welcome';
  static const login = 'login';
  static const register = 'register';
  static const emailVerification = 'emailVerification';
  static const profileSetup = 'profileSetup';
  static const assessmentIntro = 'assessmentIntro';
  static const assessmentQuestions = 'assessmentQuestions';
  static const assessmentResult = 'assessmentResult';
  static const parentalGate = 'parentalGate';
  static const dashboard = 'dashboard';
  static const notifications = 'notifications';
  static const accountSettings = 'accountSettings';
  static const paywall = 'paywall';
  static const childHome = 'childHome';
  static const lessonIntro = 'lessonIntro';
  static const activityTap = 'activityTap';
  static const activityMatch = 'activityMatch';
  static const activityTrace = 'activityTrace';
  static const activityListen = 'activityListen';
  static const activityStory = 'activityStory';
  static const reward = 'reward';
  static const books = 'books';
  static const bookReader = 'bookReader';
  static const terms = 'terms';
  static const privacy = 'privacy';
}

/// Screens a signed-out visitor is allowed to see.
const _publicRoutes = {
  '/',
  '/try',
  '/welcome',
  '/login',
  '/register',
  '/termos',
  '/privacidade',
};

/// Keeps the parent on the right side of the sign-in boundary.
///
/// Reaching a protected screen without an account used to leave the app
/// showing generic failures, because every Firestore read behind it was
/// denied. Demo mode has no accounts, so no gating applies there.
String? _authRedirect(FirebaseAuth auth, GoRouterState state) {
  return authRedirectFor(
    signedIn: auth.currentUser != null,
    requiresEmailVerification: _requiresEmailVerification(auth),
    location: state.matchedLocation,
    queryParameters: state.uri.queryParameters,
  );
}

/// Pure form of the auth boundary, kept testable without Firebase.
String? authRedirectFor({
  required bool signedIn,
  required bool requiresEmailVerification,
  required String location,
  Map<String, String> queryParameters = const {},
}) {
  if (!signedIn) {
    return _publicRoutes.contains(location) ? null : '/login';
  }
  if (location == '/profile-setup' && requiresEmailVerification) {
    final next = queryParameters['edit'] == 'true'
        ? 'edit-child'
        : queryParameters['new'] == 'true'
        ? 'add-child'
        : 'new-child';
    return Uri(
      path: '/verify-email',
      queryParameters: {'next': next},
    ).toString();
  }
  if (location == '/verify-email') {
    return null;
  }
  // Registration and login complete their own post-auth routing. In
  // particular, provider sign-in may need to ask a new Apple identity
  // whether the parent already has an account before onboarding starts.
  if (location == '/') return '/dashboard';
  return null;
}

/// Screens only an adult should operate.
const _parentAreas = {
  '/dashboard',
  '/notifications',
  '/settings',
  '/paywall',
  '/profile-setup',
  '/assessment',
};

/// Screens the child uses. Opening one locks the parent area again.
const _childAreas = {'/child', '/lesson', '/reward', '/books'};

bool _isWithin(Set<String> areas, String location) =>
    areas.any((area) => location == area || location.startsWith('$area/'));

/// Keeps the child out of the parent area (ADR 0030).
///
/// It lives in the router, not on the buttons, so a notification tap, a web
/// address or a screen added later cannot walk around it.
String? parentalRedirectFor({
  required ParentalGate gate,
  required bool signedIn,
  required Uri uri,
}) {
  final location = uri.path;
  if (_isWithin(_childAreas, location)) {
    gate.lock();
    return null;
  }
  // Whoever is about to type the account's credentials is the parent. The
  // splash screen does not count: a restored session may still be loading.
  if (!signedIn && (location == '/login' || location == '/register')) {
    gate.unlock();
    return null;
  }
  if (gate.unlocked || !_isWithin(_parentAreas, location)) return null;
  return Uri(
    path: '/parental-gate',
    queryParameters: {'from': uri.toString()},
  ).toString();
}

/// The gate's destination, limited to the parent area: on the web `from` is
/// something anyone can type.
String parentalGateDestination(String? from) {
  final uri = from == null ? null : Uri.tryParse(from);
  return uri != null &&
          !uri.hasScheme &&
          !uri.hasAuthority &&
          _isWithin(_parentAreas, uri.path)
      ? uri.toString()
      : '/dashboard';
}

/// Where a notification tap should land. A signed-out parent goes through
/// login first; after authentication the login flow opens the dashboard.
String notificationOpenLocation({required bool signedIn}) =>
    signedIn ? '/dashboard' : '/login';

bool _requiresEmailVerification(FirebaseAuth auth) {
  final user = auth.currentUser;
  return user != null &&
      user.providerData.any((provider) => provider.providerId == 'password') &&
      !user.emailVerified;
}

/// Bridges the auth stream to something GoRouter can listen to, so the
/// redirect re-runs the moment someone signs in or out.
class _AuthRefresh extends ChangeNotifier {
  _AuthRefresh(Stream<User?> stream) {
    _subscription = stream.listen((_) => notifyListeners());
  }

  late final StreamSubscription<User?> _subscription;

  @override
  void dispose() {
    _subscription.cancel();
    super.dispose();
  }
}

final appRouterProvider = Provider<GoRouter>((ref) {
  final auth = AppConfig.useFirebase ? ref.watch(firebaseAuthProvider) : null;
  final refresh = auth == null ? null : _AuthRefresh(auth.userChanges());
  ref.onDispose(() => refresh?.dispose());
  final gate = ref.watch(parentalGateProvider);

  return GoRouter(
    initialLocation: '/',
    refreshListenable: refresh,
    redirect: (context, state) =>
        (auth == null ? null : _authRedirect(auth, state)) ??
        parentalRedirectFor(
          gate: gate,
          signedIn: auth?.currentUser != null,
          uri: state.uri,
        ),
    routes: [
      GoRoute(
        path: '/',
        name: AppRoutes.splash,
        builder: (context, state) => const SplashScreen(),
      ),
      GoRoute(
        path: '/try',
        name: AppRoutes.tryIt,
        builder: (context, state) => const TryActivityScreen(),
      ),
      GoRoute(
        path: '/welcome',
        name: AppRoutes.welcome,
        builder: (context, state) => const WelcomeScreen(),
      ),
      GoRoute(
        path: '/login',
        name: AppRoutes.login,
        builder: (context, state) => const LoginScreen(),
      ),
      GoRoute(
        path: '/register',
        name: AppRoutes.register,
        builder: (context, state) => const RegisterScreen(),
      ),
      // Same paths as the static public pages, so reloading on the web shows
      // the same text.
      GoRoute(
        path: '/termos',
        name: AppRoutes.terms,
        builder: (context, state) =>
            const LegalDocumentScreen(document: LegalDocument.terms),
      ),
      GoRoute(
        path: '/privacidade',
        name: AppRoutes.privacy,
        builder: (context, state) =>
            const LegalDocumentScreen(document: LegalDocument.privacy),
      ),
      GoRoute(
        path: '/verify-email',
        name: AppRoutes.emailVerification,
        builder: (context, state) => EmailVerificationScreen(
          nextStep: state.uri.queryParameters['next'] ?? 'dashboard',
          sendOnOpen: state.uri.queryParameters['send'] == 'true',
        ),
      ),
      GoRoute(
        path: '/profile-setup',
        name: AppRoutes.profileSetup,
        builder: (context, state) {
          final edit = state.uri.queryParameters['edit'] == 'true';
          final screen = ProfileSetupScreen(
            createNew: state.uri.queryParameters['new'] == 'true',
            editExisting: edit,
          );
          return edit ? ChildProfileGate(child: screen) : screen;
        },
      ),
      GoRoute(
        path: '/assessment',
        name: AppRoutes.assessmentIntro,
        builder: (context, state) =>
            const ChildProfileGate(child: AssessmentIntroScreen()),
        routes: [
          GoRoute(
            path: 'questions',
            name: AppRoutes.assessmentQuestions,
            builder: (context, state) =>
                const ChildProfileGate(child: AssessmentQuestionScreen()),
          ),
          GoRoute(
            path: 'result',
            name: AppRoutes.assessmentResult,
            builder: (context, state) =>
                const ChildProfileGate(child: AssessmentResultScreen()),
          ),
        ],
      ),
      GoRoute(
        path: '/parental-gate',
        name: AppRoutes.parentalGate,
        builder: (context, state) => ParentalGateScreen(
          destination: parentalGateDestination(
            state.uri.queryParameters['from'],
          ),
        ),
      ),
      GoRoute(
        path: '/dashboard',
        name: AppRoutes.dashboard,
        builder: (context, state) => const DashboardScreen(),
      ),
      GoRoute(
        path: '/notifications',
        name: AppRoutes.notifications,
        builder: (context, state) => const NotificationSettingsScreen(),
      ),
      GoRoute(
        path: '/settings/account',
        name: AppRoutes.accountSettings,
        builder: (context, state) => const AccountSettingsScreen(),
      ),
      GoRoute(
        path: '/paywall',
        name: AppRoutes.paywall,
        builder: (context, state) => const PaywallScreen(),
      ),
      GoRoute(
        path: '/child',
        name: AppRoutes.childHome,
        builder: (context, state) =>
            const ChildProfileGate(child: ChildHomeScreen()),
      ),
      GoRoute(
        path: '/lesson',
        name: AppRoutes.lessonIntro,
        builder: (context, state) =>
            const ChildProfileGate(child: LessonIntroScreen()),
        routes: [
          GoRoute(
            path: 'tap',
            name: AppRoutes.activityTap,
            builder: (context, state) =>
                const ChildProfileGate(child: TapActivityScreen()),
          ),
          GoRoute(
            path: 'match',
            name: AppRoutes.activityMatch,
            builder: (context, state) =>
                const ChildProfileGate(child: MatchActivityScreen()),
          ),
          GoRoute(
            path: 'trace',
            name: AppRoutes.activityTrace,
            builder: (context, state) =>
                const ChildProfileGate(child: TraceActivityScreen()),
          ),
          GoRoute(
            path: 'listen',
            name: AppRoutes.activityListen,
            builder: (context, state) =>
                const ChildProfileGate(child: ListenActivityScreen()),
          ),
          GoRoute(
            path: 'story',
            name: AppRoutes.activityStory,
            builder: (context, state) =>
                const ChildProfileGate(child: StoryActivityScreen()),
          ),
        ],
      ),
      GoRoute(
        path: '/reward',
        name: AppRoutes.reward,
        builder: (context, state) =>
            const ChildProfileGate(child: RewardScreen()),
      ),
      GoRoute(
        path: '/books',
        name: AppRoutes.books,
        builder: (context, state) => const BooksScreen(),
        routes: [
          GoRoute(
            path: ':bookId',
            name: AppRoutes.bookReader,
            builder: (context, state) => ChildProfileGate(
              child: BookReaderScreen(bookId: state.pathParameters['bookId']!),
            ),
          ),
        ],
      ),
    ],
  );
});
