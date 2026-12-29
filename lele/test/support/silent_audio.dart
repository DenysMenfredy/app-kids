import 'package:lele/core/audio/feedback_cues.dart';
import 'package:lele/core/services/feedback_service.dart';
import 'package:lele/core/services/tts_service.dart';

/// Records speech instead of reaching for the platform engine, whose voice
/// lookup leaves timers running after a test ends.
class SilentTts extends TtsService {
  final spoken = <String>[];

  @override
  Future<void> speak(String text) async => spoken.add(text);

  @override
  Future<void> warmUp() async {}

  @override
  Future<void> stop() async {}
}

class RecordingFeedback implements FeedbackService {
  final cues = <FeedbackCue>[];

  @override
  Future<void> play(FeedbackCue cue) async => cues.add(cue);

  @override
  Future<void> warmUp() async {}

  @override
  Future<void> dispose() async {}
}
