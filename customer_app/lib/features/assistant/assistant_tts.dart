import 'dart:async';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter_tts/flutter_tts.dart';

import 'assistant_models.dart';

/// Device-side TTS for assistant replies. Each persona gets a distinct
/// pitch so «سارة» and «أحمد» sound different. Fully fail-safe: a device
/// without an Arabic voice simply stays silent.
class AssistantTts {
  FlutterTts? _tts;
  AudioPlayer? _player;
  Completer<void>? _playDone;
  bool _initialized = false;
  bool speaking = false;
  // Generation counter — incremented by stop(). Any playback that resolves
  // *after* a stop (e.g. UrlSource still buffering when the user left the
  // screen) checks the counter and kills itself instead of starting a
  // ghost playback.
  int _gen = 0;

  /// Plays the server-rendered voice clip (Gemini TTS WAV URL). Falls back
  /// to [fallback] (on-device TTS) when the stream can't play — never throws.
  Future<void> speakUrl(String url, {Future<void> Function()? fallback}) async {
    if (url.trim().isEmpty) {
      await fallback?.call();
      return;
    }
    final gen = _gen;
    try {
      final player = _player ??= AudioPlayer();
      await player.stop();
      if (gen != _gen) return;
      final done = Completer<void>();
      _playDone = done;
      final sub = player.onPlayerComplete.listen((_) {
        if (!done.isCompleted) done.complete();
      });
      speaking = true;
      await player.play(UrlSource(url));
      if (gen != _gen) {
        // A stop landed while play() was resolving — the clip must not
        // start now that the caller already moved on.
        try {
          await player.stop();
        } catch (_) {}
        await sub.cancel();
        return;
      }
      await done.future;
      await sub.cancel();
    } catch (_) {
      // A stop() that landed mid-flight bumps the generation — falling
      // back to device TTS here would resurrect audio after the user
      // already left the screen.
      if (gen != _gen) return;
      await fallback?.call();
    } finally {
      _playDone = null;
      speaking = false;
    }
  }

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
    final gen = _gen;
    try {
      await _ensure();
      final tts = _tts;
      if (tts == null) return;
      await tts.stop();
      if (gen != _gen) return;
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
    _gen++;
    if (!(_playDone?.isCompleted ?? true)) _playDone?.complete();
    try {
      await _player?.stop();
    } catch (_) {}
    try {
      await _tts?.stop();
    } catch (_) {}
    speaking = false;
  }
}
