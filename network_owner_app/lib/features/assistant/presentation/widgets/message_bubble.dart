import 'package:flutter/material.dart';
import '../../../../core/theme/app_theme.dart';
import '../../data/assistant_service.dart';
import '../providers/assistant_provider.dart';
import 'persona_header.dart';
import 'voice_pulse.dart';

/// Assistant bubbles are navy (carrying the persona's name), user bubbles
/// are light gray — per the PLAN §7 design spec. Error replies render as a
/// soft red-tinted card so "unavailable" never looks like a crash.
class AssistantMessageBubble extends StatelessWidget {
  final AssistantMessage message;
  final AssistantPersona persona;
  final bool speaking;
  final VoidCallback? onStopSpeaking;

  const AssistantMessageBubble({
    super.key,
    required this.message,
    required this.persona,
    this.speaking = false,
    this.onStopSpeaking,
  });

  @override
  Widget build(BuildContext context) {
    if (message.isError) return _ErrorBubble(text: message.text);
    return message.fromUser
        ? _UserBubble(text: message.text)
        : _AiBubble(
            message: message,
            persona: persona,
            speaking: speaking,
            onStopSpeaking: onStopSpeaking,
          );
  }
}

class _AiBubble extends StatelessWidget {
  final AssistantMessage message;
  final AssistantPersona persona;
  final bool speaking;
  final VoidCallback? onStopSpeaking;

  const _AiBubble({
    required this.message,
    required this.persona,
    this.speaking = false,
    this.onStopSpeaking,
  });

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.centerLeft,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          PersonaAvatar(persona: persona, radius: 15),
          const SizedBox(width: 8),
          Flexible(
            child: Container(
              constraints: const BoxConstraints(maxWidth: 300),
              margin: const EdgeInsets.only(bottom: 10),
              padding: const EdgeInsets.all(12),
              decoration: const BoxDecoration(
                color: AppColors.primary,
                borderRadius: BorderRadius.only(
                  topLeft: Radius.circular(16),
                  topRight: Radius.circular(16),
                  bottomRight: Radius.circular(16),
                  bottomLeft: Radius.circular(4),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (persona.name.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 4),
                      child: Text(
                        persona.name,
                        style: const TextStyle(
                          color: Colors.white70,
                          fontSize: 10,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  speaking
                      ? Padding(
                          padding: const EdgeInsets.symmetric(vertical: 6),
                          child: VoicePulse(
                            personaName: '',
                            onTap: onStopSpeaking,
                          ),
                        )
                      : Text(
                          message.text,
                          textDirection: TextDirection.rtl,
                          style: const TextStyle(
                              color: Colors.white, fontSize: 14, height: 1.5),
                        ),
                  const SizedBox(height: 4),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      _hhmm(message.time),
                      style: const TextStyle(color: Colors.white60, fontSize: 9),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _UserBubble extends StatelessWidget {
  final String text;
  const _UserBubble({required this.text});

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.centerRight,
      child: Container(
        constraints: const BoxConstraints(maxWidth: 300),
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: const BoxDecoration(
          color: AppColors.inputBg,
          borderRadius: BorderRadius.only(
            topLeft: Radius.circular(16),
            topRight: Radius.circular(16),
            bottomLeft: Radius.circular(16),
            bottomRight: Radius.circular(4),
          ),
        ),
        child: Text(
          text,
          textDirection: TextDirection.rtl,
          style: const TextStyle(color: AppColors.textDark, fontSize: 14, height: 1.5),
        ),
      ),
    );
  }
}

class _ErrorBubble extends StatelessWidget {
  final String text;
  const _ErrorBubble({required this.text});

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.centerLeft,
      child: Container(
        constraints: const BoxConstraints(maxWidth: 300),
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: AppColors.accent.withValues(alpha: 0.07),
          border: Border.all(color: AppColors.accent.withValues(alpha: 0.25)),
          borderRadius: BorderRadius.circular(14),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.cloud_off_outlined, size: 16, color: AppColors.accent),
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                text,
                textDirection: TextDirection.rtl,
                style: const TextStyle(color: AppColors.textDark, fontSize: 13),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

String _hhmm(DateTime t) =>
    '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
