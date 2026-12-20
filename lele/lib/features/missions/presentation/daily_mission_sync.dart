import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../session/application/child_provider.dart';
import '../application/daily_mission_providers.dart';

/// Ensures today's server-owned mission for every child on dashboard load.
///
/// The callable is idempotent; Riverpod keeps one request per child alive
/// while the dashboard is mounted instead of repeating it on every snapshot.
class DailyMissionSync extends ConsumerWidget {
  const DailyMissionSync({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final children = ref.watch(remoteChildrenProvider).value ?? const [];
    for (final child in children) {
      ref.watch(ensureDailyMissionProvider(child.id));
    }
    return const SizedBox.shrink();
  }
}
