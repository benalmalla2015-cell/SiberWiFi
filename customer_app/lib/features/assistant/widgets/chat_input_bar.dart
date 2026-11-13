import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';

import '../../../core/theme/app_theme.dart';

/// Input bar: text field + send + mic. The mic toggles m4a recording;
/// a second tap stops and hands the file to [onVoice].
class ChatInputBar extends StatefulWidget {
  final bool sending;
  final void Function(String text) onSend;
  final void Function(File audio) onVoice;

  const ChatInputBar({
    super.key,
    required this.sending,
    required this.onSend,
    required this.onVoice,
  });

  @override
  State<ChatInputBar> createState() => _ChatInputBarState();
}

class _ChatInputBarState extends State<ChatInputBar> {
  final _ctrl = TextEditingController();
  final AudioRecorder _recorder = AudioRecorder();
  bool _recording = false;

  @override
  void dispose() {
    _ctrl.dispose();
    _recorder.dispose();
    super.dispose();
  }

  void _send() {
    final text = _ctrl.text.trim();
    if (text.isEmpty || widget.sending) return;
    _ctrl.clear();
    widget.onSend(text);
  }

  Future<void> _toggleRecording() async {
    if (_recording) {
      try {
        final path = await _recorder.stop();
        if (!mounted) return;
        setState(() => _recording = false);
        if (path != null && File(path).existsSync()) {
          widget.onVoice(File(path));
        }
      } catch (_) {
        if (mounted) setState(() => _recording = false);
      }
      return;
    }

    try {
      final granted = await _recorder.hasPermission();
      if (!granted) {
        _toast('اسمح للتطبيق باستخدام المايكروفون');
        return;
      }
      final dir = await getTemporaryDirectory();
      final path =
          '${dir.path}/saiber_voice_${DateTime.now().millisecondsSinceEpoch}.m4a';
      await _recorder.start(
        const RecordConfig(encoder: AudioEncoder.aacLc),
        path: path,
      );
      if (mounted) setState(() => _recording = true);
    } catch (_) {
      _toast('تعذر بدء التسجيل');
    }
  }

  Future<void> _cancelRecording() async {
    try {
      await _recorder.cancel();
    } catch (_) {}
    if (mounted) setState(() => _recording = false);
  }

  void _toast(String msg) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg, style: const TextStyle(fontFamily: 'Cairo')),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_recording) {
      return SafeArea(
        top: false,
        child: Container(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
          decoration: const BoxDecoration(
            color: Colors.white,
            border: Border(top: BorderSide(color: AppColors.divider)),
          ),
          child: Row(
            children: [
              IconButton(
                onPressed: _cancelRecording,
                icon: const Icon(Icons.close_rounded, color: AppColors.textGray),
                tooltip: 'إلغاء',
              ),
              const SizedBox(width: 8),
              const Expanded(
                child: Row(
                  children: [
                    _PulseDot(),
                    SizedBox(width: 8),
                    Text(
                      'جارِ التسجيل… اضغط الإرسال',
                      style: TextStyle(
                        fontFamily: 'Cairo',
                        fontSize: 13,
                        color: AppColors.textDark,
                      ),
                    ),
                  ],
                ),
              ),
              _RoundButton(
                icon: Icons.send_rounded,
                color: AppColors.accent,
                onTap: _toggleRecording,
              ),
            ],
          ),
        ),
      );
    }

    return SafeArea(
      top: false,
      child: Container(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
        decoration: const BoxDecoration(
          color: Colors.white,
          border: Border(top: BorderSide(color: AppColors.divider)),
        ),
        child: Row(
          children: [
            _RoundButton(
              icon: Icons.mic_rounded,
              color: AppColors.primary,
              onTap: widget.sending ? () {} : _toggleRecording,
              dimmed: widget.sending,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: TextField(
                controller: _ctrl,
                textInputAction: TextInputAction.send,
                onSubmitted: (_) => _send(),
                maxLines: 3,
                minLines: 1,
                decoration: const InputDecoration(
                  hintText: 'اكتب سؤالك هنا…',
                  contentPadding:
                      EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                ),
              ),
            ),
            const SizedBox(width: 8),
            _RoundButton(
              icon: Icons.send_rounded,
              color: AppColors.accent,
              onTap: _send,
              dimmed: widget.sending,
            ),
          ],
        ),
      ),
    );
  }
}

class _RoundButton extends StatelessWidget {
  final IconData icon;
  final Color color;
  final VoidCallback onTap;
  final bool dimmed;

  const _RoundButton({
    required this.icon,
    required this.color,
    required this.onTap,
    this.dimmed = false,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: dimmed ? color.withValues(alpha: 0.4) : color,
      shape: const CircleBorder(),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: dimmed ? null : onTap,
        child: SizedBox(
          width: 44,
          height: 44,
          child: Icon(icon, color: Colors.white, size: 20),
        ),
      ),
    );
  }
}

class _PulseDot extends StatefulWidget {
  const _PulseDot();

  @override
  State<_PulseDot> createState() => _PulseDotState();
}

class _PulseDotState extends State<_PulseDot>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 800),
  )..repeat(reverse: true);

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return FadeTransition(
      opacity: Tween(begin: 0.3, end: 1.0).animate(_ctrl),
      child: const Icon(Icons.fiber_manual_record,
          color: AppColors.accent, size: 14),
    );
  }
}
