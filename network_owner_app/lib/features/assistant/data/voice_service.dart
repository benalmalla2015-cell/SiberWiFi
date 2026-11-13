import 'dart:async';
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
  bool _recording = false;
  bool _speaking = false;
  String? _currentPath;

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

  /// Speaks [text] in the persona's tone: female personas get a slightly
  /// higher pitch (PLAN §6). Never throws — a device without Arabic TTS
  /// simply stays silent.
  Future<void> speak(String text, {String gender = ''}) async {
    if (text.trim().isEmpty) return;
    try {
      final tts = _tts ??= FlutterTts();
      await tts.setLanguage('ar');
      await tts.setSpeechRate(0.45);
      await tts.setPitch(gender == 'f' ? 1.15 : 0.95);
      _speaking = true;
      tts.setCompletionHandler(() => _speaking = false);
      tts.setErrorHandler((_) => _speaking = false);
      await tts.speak(text);
    } catch (_) {
      _speaking = false;
    }
  }

  Future<void> stopSpeaking() async {
    try {
      await _tts?.stop();
    } catch (_) {}
    _speaking = false;
  }

  void dispose() {
    _recorder.dispose();
    try {
      _tts?.stop();
    } catch (_) {}
  }
}
