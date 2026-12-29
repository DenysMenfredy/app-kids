import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../core/config/app_config.dart';
import '../core/consent/parent_consent.dart';
import '../core/crash_reporting/crash_reporting.dart';
import '../core/firebase/firebase_providers.dart';
import '../core/layout/adaptive_page.dart';
import '../core/theme/app_theme.dart';
import '../features/auth/presentation/parent_consent_gate.dart';
import '../features/dashboard/application/weekly_learning_provider.dart';
import '../features/lesson/application/lesson_session_controller.dart';
import '../features/missions/application/daily_mission_providers.dart';
import '../features/notifications/application/notification_controller.dart';
import 'router/app_router.dart';

class LeleApp extends ConsumerStatefulWidget {
  const LeleApp({super.key});
  @override
  ConsumerState<LeleApp> createState() => _LeleAppState();
}

class _LeleAppState extends ConsumerState<LeleApp> with WidgetsBindingObserver {
  late final GoRouter _router;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (ref.read(crashReportingSupportedProvider)) {
      installCrashReportingErrorHandlers(
        ref.read(crashReportingControllerProvider),
      );
    }
    _router = ref.read(appRouterProvider);
    _router.routeInformationProvider.addListener(_routeChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final notifications = ref.read(notificationControllerProvider);
      notifications.onOpen = _openNotificationDestination;
      notifications.refresh();
    });
  }

  void _openNotificationDestination() {
    final signedIn =
        !AppConfig.useFirebase ||
        ref.read(firebaseAuthProvider).currentUser != null;
    _router.go(notificationOpenLocation(signedIn: signedIn));
  }

  void _routeChanged() {
    if (!_router.routeInformationProvider.value.uri.path.startsWith(
      '/lesson',
    )) {
      ref.read(lessonSessionProvider).leave();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    ref
        .read(lessonSessionProvider)
        .setForeground(state == AppLifecycleState.resumed);
    if (state == AppLifecycleState.resumed) {
      ref.invalidate(parentConsentStatusProvider);
      ref.invalidate(weeklyLearningQueryProvider);
      ref.invalidate(ensureDailyMissionProvider);
      ref.read(notificationControllerProvider).refresh();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _router.routeInformationProvider.removeListener(_routeChanged);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(crashReportingGateProvider);
    final router = ref.watch(appRouterProvider);
    return MaterialApp.router(
      title: 'Letrando',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(
          context,
        ).copyWith(textScaler: adaptiveTextScaler(context)),
        child: ParentConsentGate(child: child!),
      ),
      routerConfig: router,
      // The app is pt-BR only, but declaring the locale without these
      // delegates left Flutter's own chrome — the text selection menu, the
      // semantics vocabulary a screen reader reads out — falling back to
      // English, so a Brazilian parent long-pressing the e-mail field was
      // offered "Paste" rather than "Colar".
      locale: const Locale('pt', 'BR'),
      supportedLocales: const [Locale('pt', 'BR')],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
    );
  }
}
