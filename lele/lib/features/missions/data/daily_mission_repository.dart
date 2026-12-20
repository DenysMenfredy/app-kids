import '../domain/daily_mission.dart';

abstract interface class DailyMissionRepository {
  Future<DailyMission?> ensureToday(String childId);
}

class NoopDailyMissionRepository implements DailyMissionRepository {
  const NoopDailyMissionRepository();

  @override
  Future<DailyMission?> ensureToday(String childId) async => null;
}

typedef DailyMissionTransport =
    Future<Object?> Function(Map<String, Object?> payload);

class FirebaseDailyMissionRepository implements DailyMissionRepository {
  FirebaseDailyMissionRepository({
    required this.currentUid,
    required this.transport,
  });

  final String? Function() currentUid;
  final DailyMissionTransport transport;

  @override
  Future<DailyMission?> ensureToday(String childId) async {
    final uid = currentUid();
    if (uid == null) return null;
    final response = await transport({'childId': childId});
    // A late response belongs to the previous parent; never surface it under
    // a newly selected account.
    if (currentUid() != uid) return null;
    return DailyMission.fromCallableResponse(response);
  }
}
