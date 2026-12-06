import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../data/assistant_service.dart';
import '../../data/voice_service.dart';

final assistantEnabledProvider = FutureProvider<bool>(
  (ref) => ref.read(assistantServiceProvider).isEnabled(),
);

class AssistantMessage {
  final String text;
  final bool fromUser;
  final bool isError;
  final DateTime time;

  AssistantMessage({
    required this.text,
    required this.fromUser,
    this.isError = false,
    DateTime? time,
  }) : time = time ?? DateTime.now();
}

class AssistantState {
  final List<AssistantMessage> messages;
  final AssistantPersona persona;
  final bool sending;
  final bool recording;
  final bool speaking;

  const AssistantState({
    this.messages = const [],
    this.persona = AssistantPersona.fallback,
    this.sending = false,
    this.recording = false,
    this.speaking = false,
  });

  AssistantState copyWith({
    List<AssistantMessage>? messages,
    AssistantPersona? persona,
    bool? sending,
    bool? recording,
    bool? speaking,
  }) =>
      AssistantState(
        messages: messages ?? this.messages,
        persona: persona ?? this.persona,
        sending: sending ?? this.sending,
        recording: recording ?? this.recording,
        speaking: speaking ?? this.speaking,
      );
}

final assistantProvider =
    NotifierProvider<AssistantController, AssistantState>(
  AssistantController.new,
);

class AssistantController extends Notifier<AssistantState> {
  AssistantService get _service => ref.read(assistantServiceProvider);
  AssistantVoiceService get _voice => ref.read(voiceServiceProvider);

  /// Set when the user leaves the assistant screen — a reply that lands
  /// afterwards must NOT start speaking into an empty room. Cleared the
  /// next time the user actually sends a question.
  bool _suppressSpeak = false;

  @override
  AssistantState build() => const AssistantState();

  void _append(AssistantMessage message) {
    state = state.copyWith(messages: [...state.messages, message]);
  }

  void _applyReply(AssistantReply reply) {
    final persona = reply.persona != null && reply.persona!.name.isNotEmpty
        ? reply.persona!
        : state.persona;
    state = state.copyWith(persona: persona);
    if (reply.reply.isNotEmpty) {
      _append(AssistantMessage(text: reply.reply, fromUser: false));
      unawaitedSpeak(reply, persona);
    }
  }

  /// Speaks the reply — the server's short `spoken` line through the
  /// Gemini-rendered `audio_url` when present, on-device TTS otherwise.
  void unawaitedSpeak(AssistantReply reply, AssistantPersona persona) {
    if (_suppressSpeak) return;
    state = state.copyWith(speaking: true);
    final spoken = reply.spoken != null && reply.spoken!.isNotEmpty
        ? reply.spoken!
        : reply.reply;
    Future<void> deviceTts() {
      // Suppressed (user left the screen) — never start a fresh utterance.
      if (_suppressSpeak) return Future.value();
      return _voice.speak(spoken, gender: persona.gender, persona: persona.name);
    }
    final future = reply.audioUrl != null && reply.audioUrl!.isNotEmpty
        ? _voice.speakUrl(reply.audioUrl!, fallback: deviceTts)
        : deviceTts();
    future.whenComplete(() => state = state.copyWith(speaking: false));
  }

  Future<void> stopSpeaking() async {
    debugPrint('[SaiberVoice] provider.stopSpeaking speaking=${state.speaking} sending=${state.sending}');
    _suppressSpeak = true;
    await _voice.stopSpeaking();
    state = state.copyWith(speaking: false);
  }

  /// Called when the assistant screen becomes visible — re-arms speech
  /// after a previous leave suppressed it.
  void unsilence() {
    _suppressSpeak = false;
  }

  Future<void> send(String text) async {
    final message = text.trim();
    if (message.isEmpty || state.sending || state.recording) return;
    // Asking again means the user is back at the screen — unsilence.
    _suppressSpeak = false;
    // A new question means the user moved on — stop the previous reply.
    unawaited(_voice.stopSpeaking());
    state = state.copyWith(speaking: false);
    _append(AssistantMessage(text: message, fromUser: true));
    state = state.copyWith(sending: true);
    try {
      _applyReply(await _service.chat(message));
    } catch (e) {
      _append(AssistantMessage(
        text: _friendly(e),
        fromUser: false,
        isError: true,
      ));
    } finally {
      state = state.copyWith(sending: false);
    }
  }

  /// Tap-to-toggle recording: first tap starts, second tap stops and sends.
  Future<void> toggleRecording() async {
    if (state.sending) return;
    if (!state.recording) {
      final started = await _voice.start();
      state = state.copyWith(recording: started);
      return;
    }
    state = state.copyWith(recording: false, sending: true);
    try {
      // Sending a voice question means the user is at the screen — unsilence.
      _suppressSpeak = false;
      unawaited(_voice.stopSpeaking());
      state = state.copyWith(speaking: false);
      final path = await _voice.stop();
      if (path == null) {
        _append(AssistantMessage(
          text: 'لم يصلني صوت واضح — حاول مرة أخرى أو اكتب رسالتك',
          fromUser: false,
          isError: true,
        ));
        return;
      }
      _append(AssistantMessage(text: '🎤 رسالة صوتية', fromUser: true));
      final reply = await _service.voice(path);
      final transcript = reply.transcript;
      if (transcript != null && transcript.isNotEmpty) {
        final messages = [...state.messages];
        messages[messages.length - 1] = AssistantMessage(
          text: '🎤 $transcript',
          fromUser: true,
        );
        state = state.copyWith(messages: messages);
      }
      _applyReply(reply);
    } catch (e) {
      _append(AssistantMessage(
        text: _friendly(e),
        fromUser: false,
        isError: true,
      ));
    } finally {
      state = state.copyWith(sending: false);
    }
  }

  Future<void> cancelRecording() async {
    await _voice.cancel();
    state = state.copyWith(recording: false);
  }

  String _friendly(Object e) {
    if (e is AssistantDisabledException) {
      return 'مساعد سايبر غير متاح حالياً — جرّب لاحقاً';
    }
    final text = e.toString();
    return text.isEmpty ? 'مساعد سايبر غير متاح حالياً — حاول بعد قليل' : text;
  }
}
