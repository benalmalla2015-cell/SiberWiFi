import 'package:flutter/material.dart';
import '../../../../core/theme/app_theme.dart';

/// Input bar: text field + send + tap-to-toggle mic + receipt reader.
/// While recording the mic button pulses red and the field is disabled —
/// a second tap sends the voice note (easier than hold-to-talk when the
/// owner is busy with the network, PLAN §4).
class AssistantComposer extends StatelessWidget {
  final TextEditingController controller;
  final bool sending;
  final bool recording;
  final VoidCallback onSend;
  final VoidCallback onMicTap;
  final VoidCallback onCancelRecording;
  final VoidCallback onReceiptTap;

  const AssistantComposer({
    super.key,
    required this.controller,
    required this.sending,
    required this.recording,
    required this.onSend,
    required this.onMicTap,
    required this.onCancelRecording,
    required this.onReceiptTap,
  });

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: Colors.white,
          boxShadow: [
            BoxShadow(color: Colors.black.withValues(alpha: 0.06), blurRadius: 8),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (recording)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: _RecordingBanner(onCancel: onCancelRecording),
              ),
            Row(
              children: [
                _RoundAction(
                  icon: Icons.receipt_long_outlined,
                  tooltip: 'قراءة إيصال',
                  color: AppColors.lightBlue,
                  onTap: sending || recording ? null : onReceiptTap,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: TextField(
                    controller: controller,
                    enabled: !recording,
                    minLines: 1,
                    maxLines: 4,
                    textDirection: TextDirection.rtl,
                    textInputAction: TextInputAction.send,
                    onSubmitted: (_) => onSend(),
                    decoration: InputDecoration(
                      hintText: recording
                          ? 'جارٍ التسجيل…'
                          : 'اسأل عن شبكتك، الكروت، المبيعات…',
                      contentPadding: const EdgeInsets.symmetric(
                          horizontal: 16, vertical: 12),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                _MicButton(recording: recording, onTap: onMicTap),
                const SizedBox(width: 8),
                SizedBox(
                  width: 48,
                  height: 48,
                  child: ElevatedButton(
                    onPressed: sending || recording ? null : onSend,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.primary,
                      foregroundColor: Colors.white,
                      padding: EdgeInsets.zero,
                      shape: const CircleBorder(),
                    ),
                    child: sending
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                                color: Colors.white, strokeWidth: 2),
                          )
                        : const Icon(Icons.send_rounded),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _RecordingBanner extends StatelessWidget {
  final VoidCallback onCancel;
  const _RecordingBanner({required this.onCancel});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: AppColors.accent.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        children: [
          const Icon(Icons.fiber_manual_record, color: AppColors.accent, size: 14),
          const SizedBox(width: 8),
          const Expanded(
            child: Text(
              'جارٍ التسجيل — اضغط 🎤 مرة أخرى للإرسال',
              style: TextStyle(fontSize: 12, color: AppColors.accent),
            ),
          ),
          InkWell(
            onTap: onCancel,
            child: const Padding(
              padding: EdgeInsets.all(4),
              child: Text('إلغاء',
                  style: TextStyle(fontSize: 12, color: AppColors.textGray)),
            ),
          ),
        ],
      ),
    );
  }
}

class _MicButton extends StatelessWidget {
  final bool recording;
  final VoidCallback onTap;
  const _MicButton({required this.recording, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 48,
      height: 48,
      child: IconButton(
        onPressed: onTap,
        tooltip: recording ? 'إرسال التسجيل' : 'رسالة صوتية',
        style: IconButton.styleFrom(
          backgroundColor: recording
              ? AppColors.accent
              : AppColors.primary.withValues(alpha: 0.1),
          foregroundColor: recording ? Colors.white : AppColors.primary,
        ),
        icon: Icon(recording ? Icons.stop_rounded : Icons.mic_rounded),
      ),
    );
  }
}

class _RoundAction extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final Color color;
  final VoidCallback? onTap;

  const _RoundAction({
    required this.icon,
    required this.tooltip,
    required this.color,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 48,
      height: 48,
      child: IconButton(
        onPressed: onTap,
        tooltip: tooltip,
        style: IconButton.styleFrom(
          backgroundColor: color.withValues(alpha: 0.1),
          foregroundColor: color,
        ),
        icon: Icon(icon),
      ),
    );
  }
}
