import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/config/app_config.dart';
import '../../../core/firebase/firebase_providers.dart';
import '../data/daily_mission_repository.dart';
import '../domain/daily_mission.dart';

/// Whether the reminder pipeline talks to Firebase; overridable in tests.
final dailyMissionSyncEnabledProvider = Provider<bool>(
  (ref) => AppConfig.useFirebase,
);

/// Signed-in parent UID, or null when Firebase mode is off.
final dailyMissionUidProvider = Provider<String?>((ref) {
  if (!ref.watch(dailyMissionSyncEnabledProvider)) return null;
  return ref.watch(firebaseAuthUserProvider).value?.uid;
});

final dailyMissionRepositoryProvider = Provider<DailyMissionRepository>((ref) {
  if (!ref.watch(dailyMissionSyncEnabledProvider)) {
    return const NoopDailyMissionRepository();
  }
  final auth = ref.watch(firebaseAuthProvider);
  final functions = ref.watch(functionsProvider);
  return FirebaseDailyMissionRepository(
    currentUid: () => auth.currentUser?.uid,
    transport: (payload) async {
      final result = await functions
          .httpsCallable('ensureDailyMission')
          .call<dynamic>(payload);
      return result.data;
    },
  );
});

/// Ensures the server-owned daily mission for one child while the dashboard
/// is mounted. Failures stay local to reminders: the dashboard remains usable,
/// and the server revalidates mission, access and consent before any send.
final ensureDailyMissionProvider = FutureProvider.autoDispose
    .family<DailyMission?, String>((ref, childId) async {
      final uid = ref.watch(dailyMissionUidProvider);
      if (uid == null) return null;
      final repository = ref.watch(dailyMissionRepositoryProvider);
      try {
        return await repository.ensureToday(childId);
      } catch (error) {
        if (kDebugMode) {
          debugPrint('daily mission unavailable: ${error.runtimeType}');
        }
        return null;
      }
    });
