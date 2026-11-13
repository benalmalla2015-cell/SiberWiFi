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
  final int? remainingToday;
  final bool? enabled; // null = not checked yet
  final bool speaking;

  const AssistantState({
    this.messages = const [],
    this.sending = false,
    this.persona = const AssistantPersona(),
    this.remainingToday,
    this.enabled,
    this.speaking = false,
  });

  AssistantState copyWith({
    List<AssistantMessage>? messages,
    bool? sending,
    AssistantPersona? persona,
    int? Function()? remainingToday,
    bool? Function()? enabled,
    bool? speaking,
  }) {
    return AssistantState(
      messages: messages ?? this.messages,
      sending: sending ?? this.sending,
      persona: persona ?? this.persona,
      remainingToday:
          remainingToday != null ? remainingToday() : this.remainingToday,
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
        remainingToday: () => h.remainingToday,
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
    state = state.copyWith(sending: true);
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
        remainingToday: () => reply.remainingToday,
      );
      if (_autoSpeak) _speak(reply.reply);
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

  Future<void> _speak(String text) async {
    state = state.copyWith(speaking: true);
    await _tts.speak(text, persona: state.persona);
    state = state.copyWith(speaking: false);
  }

  Future<void> stopSpeaking() async {
    await _tts.stop();
    state = state.copyWith(speaking: false);
  }
}

final assistantProvider =
    StateNotifierProvider<AssistantNotifier, AssistantState>((ref) {
  return AssistantNotifier(
    ref.read(assistantServiceProvider),
    ref.read(assistantTtsProvider),
  );
});
