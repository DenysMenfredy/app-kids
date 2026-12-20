import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lele/features/missions/application/daily_mission_providers.dart';
import 'package:lele/features/missions/data/daily_mission_repository.dart';
import 'package:lele/features/missions/domain/daily_mission.dart';
import 'package:lele/features/missions/presentation/daily_mission_sync.dart';
import 'package:lele/features/session/application/child_provider.dart';
import 'package:lele/features/session/domain/child_profile.dart';
import 'package:lele/features/session/domain/child_record.dart';

class _FakeDailyMissionRepository implements DailyMissionRepository {
  final calls = <String>[];
  final failures = <String>{};
  DailyMission? result;

  @override
  Future<DailyMission?> ensureToday(String childId) async {
    calls.add(childId);
    if (failures.contains(childId)) throw StateError('offline');
    return result;
  }
}

Map<String, Object?> _missionPayload() => {
  'mission': {
    'localDate': '2027-01-15',
    'lessonId': 'lesson_free_t18',
    'timezone': 'America/Sao_Paulo',
    'status': 'pending',
    'preferredTime': '18:00',
    'sendAt': '2027-01-15T21:00:00.000Z',
    'windowEndsAt': '2027-01-15T22:00:00.000Z',
  },
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('DailyMission', () {
    test('parses the callable success response and ignores null mission', () {
      final mission = DailyMission.fromCallableResponse(_missionPayload());
      expect(mission, isNotNull);
      expect(mission!.localDate, '2027-01-15');
      expect(mission.lessonId, 'lesson_free_t18');
      expect(mission.timezone, 'America/Sao_Paulo');
      expect(mission.status, 'pending');
      expect(mission.preferredTime, '18:00');
      expect(mission.isActive, isTrue);
      expect(mission.sendAt, DateTime.utc(2027, 1, 15, 21));
      expect(mission.windowEndsAt, DateTime.utc(2027, 1, 15, 22));

      expect(DailyMission.fromCallableResponse({'mission': null}), isNull);
    });

    test('malformed payloads never throw', () {
      for (final payload in [
        null,
        'nope',
        {'mission': 'nope'},
        {'mission': <String, Object?>{}},
        {
          'mission': {
            ..._missionPayload()['mission']! as Map<String, Object?>,
            'lessonId': '',
          },
        },
      ]) {
        expect(DailyMission.fromCallableResponse(payload), isNull);
      }
    });
  });

  group('FirebaseDailyMissionRepository', () {
    test('calls ensureDailyMission with childId and parses mission', () async {
      final payloads = <Map<String, Object?>>[];
      final repository = FirebaseDailyMissionRepository(
        currentUid: () => 'parent-1',
        transport: (payload) async {
          payloads.add(payload);
          return _missionPayload();
        },
      );

      final mission = await repository.ensureToday('child-1');

      expect(payloads, [
        {'childId': 'child-1'},
      ]);
      expect(mission?.lessonId, 'lesson_free_t18');
    });

    test('signed-out parent sends no callable request', () async {
      var called = false;
      final repository = FirebaseDailyMissionRepository(
        currentUid: () => null,
        transport: (_) async {
          called = true;
          return _missionPayload();
        },
      );
      expect(await repository.ensureToday('child-1'), isNull);
      expect(called, isFalse);
    });

    test('late response after account switch is discarded', () async {
      var uid = 'parent-1';
      final repository = FirebaseDailyMissionRepository(
        currentUid: () => uid,
        transport: (_) async {
          uid = 'parent-2';
          return _missionPayload();
        },
      );
      expect(await repository.ensureToday('child-1'), isNull);
    });
  });

  group('ensureDailyMissionProvider', () {
    test('ensures the mission for the requested child', () async {
      final repository = _FakeDailyMissionRepository();
      final container = ProviderContainer(
        overrides: [
          dailyMissionSyncEnabledProvider.overrideWithValue(true),
          dailyMissionUidProvider.overrideWithValue('parent-1'),
          dailyMissionRepositoryProvider.overrideWithValue(repository),
        ],
      );
      addTearDown(container.dispose);
      final provider = ensureDailyMissionProvider('child-1');
      final subscription = container.listen(provider, (_, _) {});
      addTearDown(subscription.close);

      await container.read(provider.future);

      expect(repository.calls, ['child-1']);
    });

    test('failures stay local and do not break the dashboard', () async {
      final repository = _FakeDailyMissionRepository()..failures.add('child-1');
      final container = ProviderContainer(
        overrides: [
          dailyMissionSyncEnabledProvider.overrideWithValue(true),
          dailyMissionUidProvider.overrideWithValue('parent-1'),
          dailyMissionRepositoryProvider.overrideWithValue(repository),
        ],
      );
      addTearDown(container.dispose);
      final provider = ensureDailyMissionProvider('child-1');
      final subscription = container.listen(provider, (_, _) {});
      addTearDown(subscription.close);

      expect(await container.read(provider.future), isNull);
      expect(repository.calls, ['child-1']);
    });

    test('signed-out parent does not call the repository', () async {
      final repository = _FakeDailyMissionRepository();
      final container = ProviderContainer(
        overrides: [
          dailyMissionSyncEnabledProvider.overrideWithValue(true),
          dailyMissionUidProvider.overrideWithValue(null),
          dailyMissionRepositoryProvider.overrideWithValue(repository),
        ],
      );
      addTearDown(container.dispose);
      final provider = ensureDailyMissionProvider('child-1');
      final subscription = container.listen(provider, (_, _) {});
      addTearDown(subscription.close);

      expect(await container.read(provider.future), isNull);
      expect(repository.calls, isEmpty);
    });
  });

  testWidgets('dashboard sync ensures one mission per child on load', (
    tester,
  ) async {
    final repository = _FakeDailyMissionRepository();
    final children = [
      const ChildRecord(
        id: 'child-1',
        profile: ChildProfile(name: 'Lia', age: 4, avatar: ChildAvatar.teal),
      ),
      const ChildRecord(
        id: 'child-2',
        profile: ChildProfile(name: 'Bia', age: 5, avatar: ChildAvatar.orange),
      ),
    ];
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          remoteChildrenProvider.overrideWithValue(AsyncData(children)),
          dailyMissionSyncEnabledProvider.overrideWithValue(true),
          dailyMissionUidProvider.overrideWithValue('parent-1'),
          dailyMissionRepositoryProvider.overrideWithValue(repository),
        ],
        child: const MaterialApp(home: Scaffold(body: DailyMissionSync())),
      ),
    );
    await tester.pumpAndSettle();

    expect(repository.calls, ['child-1', 'child-2']);

    await tester.pump();
    expect(repository.calls, ['child-1', 'child-2']);
  });
}
