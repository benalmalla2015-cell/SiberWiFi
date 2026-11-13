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
      await tts.setPitch(persona?.isFemale == true ? 1.18 : 0.85);
      await tts.setSpeechRate(persona?.isFemale == true ? 0.5 : 0.45);
      speaking = true;
      await tts.speak(text);
    } catch (_) {
      speaking = false;
    }
  }

  Future<void> stop() async {
    try {
      await _tts?.stop();
    } catch (_) {}
    speaking = false;
  }
}
