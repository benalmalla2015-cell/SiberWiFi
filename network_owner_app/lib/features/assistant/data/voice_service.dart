import 'dart:async';
import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';

final voiceServiceProvider = Provider<AssistantVoiceService>(
  (ref) => AssistantVoiceService(),
);

/// Voice in/out for the assistant. Both sides are fail-safe (PLAN §6):
/// a missing mic permission or a device without Arabic TTS must degrade
/// silently to text, never break the screen.
class AssistantVoiceService {
  final AudioRecorder _recorder = AudioRecorder();
  FlutterTts? _tts;
  AudioPlayer? _player;
  Completer<void>? _playDone;
  bool _recording = false;
  bool _speaking = false;
  String? _currentPath;
  // Generation counter — incremented by stopSpeaking(). Any playback that
  // resolves *after* a stop (e.g. UrlSource still buffering when the user
  // left the screen) checks the counter and kills itself instead of
  // starting a ghost playback.
  int _gen = 0;

  bool get isRecording => _recording;
  bool get isSpeaking => _speaking;

  // ── Recording ────────────────────────────────────────────────

  /// Starts recording to a temp m4a file. Returns false when the mic is
  /// unavailable or permission was denied — caller keeps the text path.
  Future<bool> start() async {
    if (_recording) return true;
    try {
      if (!await _recorder.hasPermission()) return false;
      final dir = await getTemporaryDirectory();
      _currentPath =
          '${dir.path}/assistant_voice_${DateTime.now().millisecondsSinceEpoch}.m4a';
      await _recorder.start(
        const RecordConfig(encoder: AudioEncoder.aacLc),
        path: _currentPath!,
      );
      _recording = true;
      return true;
    } catch (_) {
      _recording = false;
      return false;
    }
  }

  /// Stops and returns the file path, or null when nothing was captured.
  Future<String?> stop() async {
    if (!_recording) return null;
    try {
      final path = await _recorder.stop();
      return (path != null && path.isNotEmpty) ? path : _currentPath;
    } catch (_) {
      return null;
    } finally {
      _recording = false;
    }
  }

  Future<void> cancel() async {
    try {
      await _recorder.stop();
    } catch (_) {}
    _recording = false;
  }

  // ── Text-to-speech ───────────────────────────────────────────

  // ── Cloud voice (Gemini TTS via backend) ───────────────────────

  /// Plays the server-rendered voice clip (WAV URL). Falls back to
  /// [fallback] (usually on-device TTS) when the stream can't play —
  /// never throws.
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
      _speaking = true;
      await player.play(UrlSource(url));
      debugPrint('[SaiberVoice] play resolved gen=$gen cur=$_gen');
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
      _speaking = false;
    }
  }

  /// Speaks [text] in the persona's own voice: a stable pitch/rate pair
  /// derived from [persona] inside its gender band, so «سارة» never
  /// sounds like «ريم» and «ريان» never like «رامي». Never throws — a
  /// device without Arabic TTS simply stays silent.
  Future<void> speak(String text,
      {String gender = '', String persona = ''}) async {
    if (text.trim().isEmpty) return;
    final gen = _gen;
    try {
      final tts = _tts ??= FlutterTts();
      final (pitch, rate) = _voiceFor(gender: gender, persona: persona);
      await tts.setLanguage('ar');
      // speak() must span the whole utterance — otherwise the stop button
      // disappears while the voice is still playing.
      await tts.awaitSpeakCompletion(true);
      // A new reply must cut the old one — speak() queues otherwise.
      await tts.stop();
      if (gen != _gen) return;
      await tts.setSpeechRate(rate);
      await tts.setPitch(pitch);
      _speaking = true;
      tts.setCompletionHandler(() => _speaking = false);
      tts.setCancelHandler(() => _speaking = false);
      tts.setErrorHandler((_) => _speaking = false);
      await tts.speak(text);
    } catch (_) {
      _speaking = false;
    }
  }

  /// Deterministic voice signature per persona name — same member keeps
  /// the same voice across visits, different members differ audibly.
  (double pitch, double rate) _voiceFor(
      {required String gender, required String persona}) {
    // FNV-1a 32-bit — cheap stable hash for a name seed.
    var h = 0x811c9dc5;
    for (final unit in persona.codeUnits) {
      h = (h ^ unit) * 0x01000193 & 0xffffffff;
    }
    final t = (h % 1000) / 1000.0; // 0.0–1.0
    return switch (gender) {
      'f' => (1.10 + t * 0.20, 0.44 + t * 0.10), // female band
      'm' => (0.78 + t * 0.20, 0.40 + t * 0.09), // male band
      _ => (0.95 + t * 0.10, 0.44 + t * 0.06),   // neutral band
    };
  }

  Future<void> stopSpeaking() async {
    _gen++;
    debugPrint('[SaiberVoice] voice.stopSpeaking gen=$_gen speaking=$_speaking');
    if (!(_playDone?.isCompleted ?? true)) _playDone?.complete();
    try {
      await _player?.stop();
    } catch (_) {}
    try {
      await _tts?.stop();
    } catch (_) {}
    _speaking = false;
  }

  void dispose() {
    _recorder.dispose();
    try {
      _player?.dispose();
    } catch (_) {}
    try {
      _tts?.stop();
    } catch (_) {}
  }
}
