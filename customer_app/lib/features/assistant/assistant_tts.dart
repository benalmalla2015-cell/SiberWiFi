import 'package:flutter_tts/flutter_tts.dart';

import 'assistant_models.dart';

/// Device-side TTS for assistant replies. Each persona gets a distinct
/// pitch so «سارة» and «أحمد» sound different. Fully fail-safe: a device
/// without an Arabic voice simply stays silent.
class AssistantTts {
  FlutterTts? _tts;
  bool _initialized = false;
  bool speaking = false;

  Future<void> _ensure() async {
    if (_initialized) return;
    _initialized = true;
    try {
      final tts = FlutterTts();
      await tts.setLanguage('ar');
      // Keep speak() awaited for the whole utterance so `speaking` stays
      // true and the stop button actually works while audio plays.
      await tts.awaitSpeakCompletion(true);
      await tts.setSpeechRate(0.48);
      await tts.setVolume(1.0);
      tts.setCompletionHandler(() => speaking = false);
      tts.setCancelHandler(() => speaking = false);
      tts.setErrorHandler((_) => speaking = false);
      _tts = tts;
    } catch (_) {
      _tts = null;
    }
  }

  Future<void> speak(String text, {AssistantPersona? persona}) async {
    if (text.trim().isEmpty) return;
    try {
      await _ensure();
      final tts = _tts;
      if (tts == null) return;
      await tts.stop();
      final (pitch, rate) = _voiceFor(persona);
      await tts.setPitch(pitch);
      await tts.setSpeechRate(rate);
      speaking = true;
      await tts.speak(text);
    } catch (_) {
      speaking = false;
    }
  }

  /// Deterministic voice signature per persona — each team member keeps
  /// their own pitch/rate across visits, so «سارة» never sounds like
  /// «ياسمين» and no two male personas share a voice.
  (double pitch, double rate) _voiceFor(AssistantPersona? persona) {
    var h = 0x811c9dc5;
    for (final unit in (persona?.name ?? '').codeUnits) {
      h = (h ^ unit) * 0x01000193 & 0xffffffff;
    }
    final t = (h % 1000) / 1000.0; // 0.0–1.0
    if (persona?.isFemale == true) {
      return (1.10 + t * 0.20, 0.44 + t * 0.10);
    }
    if (persona == null) {
      return (0.95 + t * 0.10, 0.44 + t * 0.06);
    }
    return (0.78 + t * 0.20, 0.40 + t * 0.09);
  }

  Future<void> stop() async {
    try {
      await _tts?.stop();
    } catch (_) {}
    speaking = false;
  }
}
