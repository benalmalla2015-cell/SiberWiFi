import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/theme/app_theme.dart';
import '../../data/assistant_service.dart';
import '../../data/voice_service.dart';
import '../providers/assistant_provider.dart';
import '../widgets/assistant_composer.dart';
import '../widgets/message_bubble.dart';
import '../widgets/ocr_assist_sheet.dart';
import '../widgets/persona_header.dart';
import '../widgets/typing_dots.dart';

/// «مساعد سايبر» — chat with the owner-support team (PLAN §4 + §6).
/// Fully additive feature: talks only to /api/ai/* with the owner token,
/// degrades to friendly Arabic states when the feature flag or the server
/// is down — never crashes the screen.
class AssistantScreen extends ConsumerStatefulWidget {
  const AssistantScreen({super.key});

  @override
  ConsumerState<AssistantScreen> createState() => _AssistantScreenState();
}

class _AssistantScreenState extends ConsumerState<AssistantScreen>
    with WidgetsBindingObserver {
  final _input = TextEditingController();
  final _scroll = ScrollController();
  // Captured while ref is still valid — `ref.read` throws inside
  // dispose(), which silently skipped the voice-stop call and let
  // playback keep running after leaving the screen.
  late final AssistantController _controller;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _controller = ref.read(assistantProvider.notifier);
    // Entering the screen re-arms speech — a prior leave may have
    // suppressed it.
    Future.microtask(_controller.unsilence);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    // Voice must not keep playing after the user leaves the screen — and a
    // late reply must not start speaking into an empty room.
    debugPrint('[SaiberVoice] dispose -> stopSpeaking');
    _controller.stopSpeaking();
    _input.dispose();
    _scroll.dispose();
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
      ref.read(assistantProvider.notifier).stopSpeaking();
    }
  }

  void _scrollToEnd() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) {
        _scroll.animateTo(
          _scroll.position.maxScrollExtent,
          duration: const Duration(milliseconds: 250),
          curve: Curves.easeOut,
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final enabled = ref.watch(assistantEnabledProvider);
    final state = ref.watch(assistantProvider);
    ref.listen(assistantProvider.select((s) => s.messages.length),
        (_, _) => _scrollToEnd());

    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        titleSpacing: 0,
        title: PersonaHeader(persona: state.persona),
        actions: [
          if (state.speaking)
            IconButton(
              onPressed: () =>
                  ref.read(assistantProvider.notifier).stopSpeaking(),
              icon: const Icon(Icons.volume_off_outlined),
              tooltip: 'إيقاف الصوت',
            )
          else
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 4),
              child: Icon(Icons.volume_up_outlined, color: Colors.white54),
            ),
          const SizedBox(width: 4),
        ],
      ),
      body: enabled.when(
        loading: () => const Center(
          child: CircularProgressIndicator(color: AppColors.primary),
        ),
        error: (_, _) => _UnavailableState(
          onRetry: () => ref.invalidate(assistantEnabledProvider),
        ),
        data: (isEnabled) => !isEnabled
            ? _UnavailableState(
                onRetry: () => ref.invalidate(assistantEnabledProvider),
              )
            : Column(
                children: [
                  Expanded(
                    child: state.messages.isEmpty
                        ? _EmptyState(persona: state.persona)
                        : ListView.builder(
                            controller: _scroll,
                            padding: const EdgeInsets.all(16),
                            itemCount:
                                state.messages.length + (state.sending ? 1 : 0),
                            itemBuilder: (_, i) {
                              if (i == state.messages.length) {
                                return const TypingDots();
                              }
                              // While the assistant speaks, its latest
                              // bubble shows the brand pulse instead of
                              // the text (Siri-style voice indicator).
                              final isSpeakingBubble = state.speaking &&
                                  i == _lastAssistantIndex(state.messages);
                              return AssistantMessageBubble(
                                message: state.messages[i],
                                persona: state.persona,
                                speaking: isSpeakingBubble,
                                onStopSpeaking: () => ref
                                    .read(assistantProvider.notifier)
                                    .stopSpeaking(),
                              );
                            },
                          ),
                  ),
                  AssistantComposer(
                    controller: _input,
                    sending: state.sending,
                    recording: state.recording,
                    onSend: () {
                      ref
                          .read(assistantProvider.notifier)
                          .send(_input.text);
                      _input.clear();
                    },
                    onMicTap: () => ref
                        .read(assistantProvider.notifier)
                        .toggleRecording(),
                    onCancelRecording: () => ref
                        .read(assistantProvider.notifier)
                        .cancelRecording(),
                    onReceiptTap: () => OcrAssistSheet.show(context),
                  ),
                ],
              ),
      ),
    );
  }
}

int _lastAssistantIndex(List<AssistantMessage> messages) {
  for (var i = messages.length - 1; i >= 0; i--) {
    if (!messages[i].fromUser && !messages[i].isError) return i;
  }
  return -1;
}

class _EmptyState extends StatelessWidget {
  final AssistantPersona persona;
  const _EmptyState({required this.persona});

  @override
  Widget build(BuildContext context) {
    final name = persona.name.isEmpty ? 'سايبر' : persona.name;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            PersonaAvatar(persona: persona, radius: 34),
            const SizedBox(height: 16),
            Text(
              'مرحباً! أنا $name من فريق سايبر',
              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
            const Text(
              'اسألني عن شبكاتك، الكروت، المبيعات، أو أجهزة MikroTik — أو اضغط 🎤 وتكلّم مباشرة',
              style: TextStyle(color: AppColors.textGray, fontSize: 13, height: 1.6),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }
}

class _UnavailableState extends StatelessWidget {
  final VoidCallback onRetry;
  const _UnavailableState({required this.onRetry});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: AppColors.primary.withValues(alpha: 0.07),
              ),
              child: const Icon(Icons.auto_awesome,
                  size: 40, color: AppColors.primary),
            ),
            const SizedBox(height: 16),
            const Text(
              'مساعد سايبر غير متاح حالياً',
              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
            ),
            const SizedBox(height: 6),
            const Text(
              'سيعود للعمل قريباً — يمكنك متابعة عملك بشكل طبيعي',
              style: TextStyle(color: AppColors.textGray, fontSize: 13),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 20),
            OutlinedButton.icon(
              onPressed: onRetry,
              icon: const Icon(Icons.refresh, size: 18),
              label: const Text('إعادة المحاولة'),
            ),
          ],
        ),
      ),
    );
  }
}
