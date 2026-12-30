import 'package:shared_preferences/shared_preferences.dart';

/// Removes the locally cached state owned by one parent UID.
///
/// Used when the account is deleted and, on the web, when the parent signs
/// out of a shared browser. Only keys namespaced by [uid] belong to that
/// parent (`session.<uid>.*`, `lesson.pending.v1.<uid>.*`, `books.<uid>.*`);
/// the anonymous demo cache, other UIDs' keys and the PWA shell cache
/// (service worker / CacheStorage) are left untouched.
///
/// The notification installation keys are device-scoped rather than
/// UID-scoped. They are cleared too so a deleted or signed-out family does not
/// keep an installation bound to the previous identity. The web build does
/// not enable browser notifications yet, so the next web sign-in can recreate
/// them safely.
Future<void> clearAccountLocalState(SharedPreferences prefs, String uid) async {
  final prefixes = ['session.$uid.', 'lesson.pending.v1.$uid.', 'books.$uid.'];
  for (final key in prefs.getKeys().toList()) {
    if (prefixes.any(key.startsWith)) {
      await prefs.remove(key);
    }
  }
  await prefs.remove('notifications.enabled.$uid');
  await prefs.remove('notifications.installation');
  await prefs.remove('notifications.secret');
}

/// Removes what this device cached about one child of [uid]: an unfinished
/// lesson and the page of each book. Siblings and other parents are untouched.
Future<void> clearChildLocalState(
  SharedPreferences prefs,
  String uid,
  String childId,
) async {
  await prefs.remove('lesson.pending.v1.$uid.$childId');
  for (final key in prefs.getKeys().toList()) {
    if (key.startsWith('books.$uid.$childId.')) await prefs.remove(key);
  }
}
