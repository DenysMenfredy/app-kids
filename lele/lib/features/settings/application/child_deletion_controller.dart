import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../session/application/session_controller.dart';
import '../data/child_deletion_service.dart';
import '../domain/child_deletion.dart';

/// Deletes one child and forgets it on this device.
class ChildDeletionController {
  ChildDeletionController(this._ref);

  final Ref _ref;

  Future<ChildDeletionStatus> delete(String childId) async {
    final status = await _ref
        .read(childDeletionServiceProvider)
        .delete(childId);
    // The cached name goes too; the dashboard then selects a sibling, if any.
    if (_ref.read(sessionProvider).childId == childId) {
      _ref.read(sessionProvider.notifier).resetChildSelection();
    }
    return status;
  }
}

final childDeletionControllerProvider = Provider<ChildDeletionController>(
  ChildDeletionController.new,
);
