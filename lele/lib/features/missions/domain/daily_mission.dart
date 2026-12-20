/// Server-owned daily mission for one child and one local calendar day.
///
/// Mirrors the serialized response of the `ensureDailyMission` callable
/// (ADR 0027). The app never writes this document directly; Firestore Rules
/// keep it read-only for the parent.
class DailyMission {
  const DailyMission({
    required this.localDate,
    required this.lessonId,
    required this.timezone,
    required this.status,
    required this.preferredTime,
    this.sendAt,
    this.windowEndsAt,
  });

  final String localDate;
  final String lessonId;
  final String timezone;
  final String status;
  final String preferredTime;
  final DateTime? sendAt;
  final DateTime? windowEndsAt;

  bool get isActive => status == 'pending' || status == 'in_progress';

  /// Parses `{ mission: {...} | null }`; malformed payloads yield null so a
  /// broken reminder pipeline never breaks the dashboard.
  static DailyMission? fromCallableResponse(Object? data) {
    if (data is! Map) return null;
    final raw = data['mission'];
    if (raw == null) return null;
    if (raw is! Map) return null;

    final localDate = raw['localDate'];
    final lessonId = raw['lessonId'];
    final timezone = raw['timezone'];
    final status = raw['status'];
    final preferredTime = raw['preferredTime'];
    if (localDate is! String ||
        localDate.isEmpty ||
        lessonId is! String ||
        lessonId.isEmpty ||
        timezone is! String ||
        timezone.isEmpty ||
        status is! String ||
        status.isEmpty ||
        preferredTime is! String ||
        preferredTime.isEmpty) {
      return null;
    }

    return DailyMission(
      localDate: localDate,
      lessonId: lessonId,
      timezone: timezone,
      status: status,
      preferredTime: preferredTime,
      sendAt: _parseDate(raw['sendAt']),
      windowEndsAt: _parseDate(raw['windowEndsAt']),
    );
  }

  static DateTime? _parseDate(Object? value) =>
      value is String ? DateTime.tryParse(value) : null;
}
