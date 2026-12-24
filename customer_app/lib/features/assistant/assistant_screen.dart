import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/app_theme.dart';
import 'assistant_models.dart';
import 'assistant_provider.dart';
import 'widgets/chat_bubble.dart';
import 'widgets/chat_input_bar.dart';
import 'widgets/persona_avatar.dart';

class AssistantScreen extends ConsumerStatefulWidget {
  const AssistantScreen({super.key});

  @override
  ConsumerState<AssistantScreen> createState() => _AssistantScreenState();
}

class _AssistantScreenState extends ConsumerState<AssistantScreen>
    with WidgetsBindingObserver {
  final _scrollCtrl = ScrollController();
  // Captured in initState — calling ref.read() inside dispose() throws
  // silently in Riverpod 2.x, which is how the voice kept playing after
  // leaving the screen.
  late final AssistantNotifier _assistant;

  @override
  void initState() {
    super.initState();
    _assistant = ref.read(assistantProvider.notifier);
    WidgetsBinding.instance.addObserver(this);
    // Entering the screen re-arms speech — a prior leave may have
    // suppressed it.
    Future.microtask(() {
      _assistant.unsilence();
      _assistant.checkHealth();
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    // Voice must not keep playing after the user leaves the screen — and a
    // late reply must not start speaking into an empty room.
    _assistant.stopSpeaking();
    _scrollCtrl.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Only a real backgrounding silences TTS — `inactive` fires on
    // transient events (mic permission dialog, focus loss) and must not
    // kill an in-progress reply.
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.detached) {
      _assistant.stopSpeaking();
    }
  }

  void _scrollToEnd() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scrollCtrl.hasClients) return;
      _scrollCtrl.animateTo(
        _scrollCtrl.position.maxScrollExtent,
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeOut,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(assistantProvider);
    final notifier = ref.read(assistantProvider.notifier);
    ref.listen(assistantProvider, (prev, next) {
      if ((prev?.messages.length ?? 0) != next.messages.length || next.sending) {
        _scrollToEnd();
      }
    });

    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        backgroundColor: Colors.white,
        foregroundColor: AppColors.textDark,
        elevation: 0,
        titleSpacing: 0,
        title: Row(
          children: [
            PersonaAvatar(persona: state.persona, size: 36),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    state.persona.name,
                    style: const TextStyle(
                      fontFamily: 'Cairo',
                      fontSize: 15,
                      fontWeight: FontWeight.bold,
                      color: AppColors.textDark,
                    ),
                  ),
                  Text(
                    '${state.persona.role} — مساعد سايبر',
                    style: const TextStyle(
                      fontFamily: 'Cairo',
                      fontSize: 11,
                      color: AppColors.textGray,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        actions: [
          if (state.speaking)
            IconButton(
              tooltip: 'إيقاف النطق',
              icon: const Icon(Icons.stop_circle_outlined,
                  color: AppColors.accent),
              onPressed: notifier.stopSpeaking,
            )
          else
            IconButton(
              tooltip: notifier.autoSpeak
                  ? 'كتم الردود الصوتية'
                  : 'تفعيل الردود الصوتية',
              icon: Icon(
                notifier.autoSpeak
                    ? Icons.volume_up_rounded
                    : Icons.volume_off_rounded,
                color: AppColors.primary,
              ),
              onPressed: () => setState(notifier.toggleAutoSpeak),
            ),
        ],
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(1),
          child: Container(height: 1, color: AppColors.divider),
        ),
      ),
      body: Column(
        children: [
          Expanded(
            child: state.enabled == false
                ? _unavailable()
                : state.messages.isEmpty
                    ? _emptyState(state)
                    : _messageList(state),
          ),
          ChatInputBar(
            sending: state.sending,
            onSend: notifier.sendText,
            onVoice: notifier.sendVoice,
          ),
        ],
      ),
    );
  }

  int _lastAssistantIndex(List<AssistantMessage> messages) {
    for (var i = messages.length - 1; i >= 0; i--) {
      if (!messages[i].isUser && !messages[i].isError) return i;
    }
    return -1;
  }

  Widget _messageList(AssistantState state) {
    return ListView.builder(
      controller: _scrollCtrl,
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
      itemCount: state.messages.length + (state.sending ? 1 : 0),
      itemBuilder: (_, i) {
        if (i == state.messages.length) {
          return TypingDotsBubble(persona: state.persona);
        }
        // While the assistant speaks, its latest bubble shows the brand
        // pulse instead of the text (Siri-style voice indicator).
        final isSpeakingBubble = state.speaking &&
            i == _lastAssistantIndex(state.messages);
        return ChatBubble(
          message: state.messages[i],
          persona: state.persona,
          speaking: isSpeakingBubble,
          onStopSpeaking: () =>
              ref.read(assistantProvider.notifier).stopSpeaking(),
        );
      },
    );
  }

  Widget _emptyState(AssistantState state) {
    final notifier = ref.read(assistantProvider.notifier);
    return ListView(
      padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 48),
      children: [
        const SizedBox(height: 16),
        Center(child: PersonaAvatar(persona: state.persona, size: 88)),
        const SizedBox(height: 20),
        Text(
          notifier.greeting(),
          textAlign: TextAlign.center,
          style: const TextStyle(
            fontFamily: 'Cairo',
            fontSize: 16,
            fontWeight: FontWeight.w600,
            color: AppColors.textDark,
            height: 1.6,
          ),
        ),
        const SizedBox(height: 28),
        Wrap(
          alignment: WrapAlignment.center,
          spacing: 10,
          runSpacing: 10,
          children: [
            for (final q in const [
              'كم رصيدي الحالي؟',
              'كيف أشحن رصيدي؟',
              'ما هي الباقات المتاحة؟',
            ])
              _suggestionChip(q),
          ],
        ),
      ],
    );
  }

  Widget _suggestionChip(String text) {
    return ActionChip(
      label: Text(
        text,
        style: const TextStyle(
          fontFamily: 'Cairo',
          fontSize: 12,
          color: AppColors.primary,
        ),
      ),
      backgroundColor: AppColors.primary.withValues(alpha: 0.07),
      side: BorderSide(color: AppColors.primary.withValues(alpha: 0.25)),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      onPressed: () =>
          ref.read(assistantProvider.notifier).sendText(text),
    );
  }

  Widget _unavailable() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: AppColors.accent.withValues(alpha: 0.08),
                shape: BoxShape.circle,
              ),
              child: const Icon(
                Icons.cloud_off_rounded,
                size: 44,
                color: AppColors.accent,
              ),
            ),
            const SizedBox(height: 20),
            const Text(
              'المساعد غير متاح حالياً',
              style: TextStyle(
                fontFamily: 'Cairo',
                fontSize: 17,
                fontWeight: FontWeight.bold,
                color: AppColors.textDark,
              ),
            ),
            const SizedBox(height: 8),
            const Text(
              'فريق الدعم متواجد دائماً — جرّب مرة أخرى بعد قليل',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontFamily: 'Cairo',
                fontSize: 13,
                color: AppColors.textGray,
                height: 1.5,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
