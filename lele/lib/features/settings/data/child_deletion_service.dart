import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/config/app_config.dart';
import '../../../core/firebase/firebase_providers.dart';
import '../../../core/storage/account_local_state.dart';
import '../../../core/storage/local_storage.dart';
import '../domain/child_deletion.dart';

/// Asks the server to delete one child (ADR 0031). The server decides who the
/// parent is and whether they signed in recently enough.
abstract interface class ChildDeletionService {
  Future<ChildDeletionStatus> delete(String childId);
}

class UnsupportedChildDeletionService implements ChildDeletionService {
  const UnsupportedChildDeletionService();

  @override
  Future<ChildDeletionStatus> delete(String childId) async =>
      throw childDeletionFailureFrom(code: 'unimplemented');
}

class FirebaseChildDeletionService implements ChildDeletionService {
  FirebaseChildDeletionService(this._auth, this._functions, this._prefs);

  final FirebaseAuth _auth;
  final FirebaseFunctions _functions;
  final SharedPreferences _prefs;

  @override
  Future<ChildDeletionStatus> delete(String childId) async {
    final uid = _auth.currentUser?.uid;
    final ChildDeletionStatus status;
    try {
      final result = await _functions
          .httpsCallable('deleteChildProfile')
          .call<dynamic>({'childId': childId});
      status = childDeletionStatusFrom(result.data);
    } on FirebaseFunctionsException catch (error) {
      throw childDeletionFailureFrom(code: error.code, details: error.details);
    }
    if (uid != null) await clearChildLocalState(_prefs, uid, childId);
    return status;
  }
}

final childDeletionServiceProvider = Provider<ChildDeletionService>((ref) {
  if (!AppConfig.useFirebase) return const UnsupportedChildDeletionService();
  return FirebaseChildDeletionService(
    ref.watch(firebaseAuthProvider),
    ref.watch(functionsProvider),
    ref.watch(sharedPreferencesProvider),
  );
});
