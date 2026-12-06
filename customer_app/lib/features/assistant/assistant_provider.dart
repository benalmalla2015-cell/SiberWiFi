import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/api_client.dart';
import 'assistant_models.dart';
import 'assistant_service.dart';
import 'assistant_tts.dart';

final assistantServiceProvider = Provider<AssistantService>(
  (ref) => AssistantService(ref.read(apiClientProvider)),
);

final assistantTtsProvider = Provider<AssistantTts>((ref) => AssistantTts());

class AssistantState {
  final List<AssistantMessage> messages;
  final bool sending;
  final AssistantPersona persona;
  final bool? enabled; // null = not checked yet
  final bool speaking;

  const AssistantState({
    this.messages = const [],
    this.sending = false,
    this.persona = const AssistantPersona(),
    this.enabled,
    this.speaking = false,
  });

  AssistantState copyWith({
    List<AssistantMessage>? messages,
    bool? sending,
    AssistantPersona? persona,
    bool? Function()? enabled,
    bool? speaking,
  }) {
    return AssistantState(
      messages: messages ?? this.messages,
      sending: sending ?? this.sending,
      persona: persona ?? this.persona,
      enabled: enabled != null ? enabled() : this.enabled,
      speaking: speaking ?? this.speaking,
    );
  }
}

class AssistantNotifier extends StateNotifier<AssistantState> {
  final AssistantService _service;
  final AssistantTts _tts;
  bool _autoSpeak = true;

  AssistantNotifier(this._service, this._tts) : super(const AssistantState());

  bool get autoSpeak => _autoSpeak;

  void toggleAutoSpeak() {
    _autoSpeak = !_autoSpeak;
    if (!_autoSpeak) stopSpeaking();
  }

  Future<void> checkHealth() async {
    if (state.enabled != null) return;
    try {
      final h = await _service.health();
      state = state.copyWith(
        enabled: () => h.enabled,
        persona: h.persona ?? state.persona,
      );
    } on AssistantUnavailableException {
      state = state.copyWith(enabled: () => true);
    }
  }

  String greeting() {
    final p = state.persona;
    if (p.name == 'سايبر' && p.role == 'فريق الدعم') {
      return 'مرحباً! أنا مساعد سايبر — اسألني عن رصيدك، باقاتك، أو أي مشكلة تواجهك';
    }
    return 'مرحباً! أنا ${p.name} — ${p.role} في فريق سايبر. اسألني عن رصيدك، باقاتك، أو أي مشكلة تواجهك';
  }

  Future<void> sendText(String text) async {
    final msg = text.trim();
    if (msg.isEmpty || state.sending) return;
    _append(AssistantMessage(text: msg, isUser: true));
    await _request(() => _service.chat(msg));
  }

  Future<void> sendVoice(File audio) async {
    if (state.sending) return;
    await _request(() => _service.voice(audio), voice: true);
  }

  Future<void> _request(
    Future<AssistantReply> Function() call, {
    bool voice = false,
  }) async {
    // A new question means the user moved on — stop the previous reply
    // and unsilence (they're back at the screen).
    _suppressSpeak = false;
    unawaited(_tts.stop());
    state = state.copyWith(sending: true, speaking: false);
    try {
      final reply = await call();
      final msgs = [...state.messages];
      if (voice && (reply.transcript?.isNotEmpty ?? false)) {
        msgs.add(AssistantMessage(
          text: reply.transcript!,
          isUser: true,
          isVoice: true,
        ));
      }
      msgs.add(AssistantMessage(text: reply.reply, isUser: false));
      state = state.copyWith(
        messages: msgs,
        sending: false,
        persona: reply.persona ?? state.persona,
      );
      if (_autoSpeak && !_suppressSpeak) unawaited(_speak(reply));
    } on AssistantUnavailableException catch (e) {
      _append(AssistantMessage(text: e.message, isUser: false, isError: true));
      state = state.copyWith(sending: false);
    } catch (_) {
      _append(const AssistantMessage(
        text: 'المساعد غير متاح حالياً',
        isUser: false,
        isError: true,
      ));
      state = state.copyWith(sending: false);
    }
  }

  void _append(AssistantMessage m) {
    state = state.copyWith(messages: [...state.messages, m]);
  }

  /// Speaks the reply — the server's short `spoken` line through the
  /// Gemini-rendered `audio_url` when present, on-device TTS otherwise.
  Future<void> _speak(AssistantReply reply) async {
    state = state.copyWith(speaking: true);
    final spoken = reply.spoken != null && reply.spoken!.isNotEmpty
        ? reply.spoken!
        : reply.reply;
    Future<void> deviceTts() {
      // Suppressed (user left the screen) — never start a fresh utterance.
      if (_suppressSpeak) return Future.value();
      return _tts.speak(spoken, persona: state.persona);
    }
    if (reply.audioUrl != null && reply.audioUrl!.isNotEmpty) {
      await _tts.speakUrl(reply.audioUrl!, fallback: deviceTts);
    } else {
      await deviceTts();
    }
    state = state.copyWith(speaking: false);
  }

  Future<void> stopSpeaking() async {
    _suppressSpeak = true;
    await _tts.stop();
    state = state.copyWith(speaking: false);
  }

  /// Called when the assistant screen becomes visible — re-arms speech
  /// after a previous leave suppressed it.
  void unsilence() {
    _suppressSpeak = false;
  }

  /// Set when the user leaves the assistant screen — a reply that lands
  /// afterwards must NOT start speaking into an empty room. Cleared on
  /// screen entry and the next time the user sends a question.
  bool _suppressSpeak = false;
}

final assistantProvider =
    StateNotifierProvider<AssistantNotifier, AssistantState>((ref) {
  return AssistantNotifier(
    ref.read(assistantServiceProvider),
    ref.read(assistantTtsProvider),
  );
});
