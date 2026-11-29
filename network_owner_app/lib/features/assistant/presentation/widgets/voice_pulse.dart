import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../../../core/theme/app_theme.dart';

/// Voice pulse indicator — Siri/Alexa-style waveform shown while the
/// assistant speaks, in the brand colours (navy ↔ red alternating bars).
/// Tapping it stops playback (same action as the mute icon).
class VoicePulse extends StatefulWidget {
  final String personaName;
  final VoidCallback? onTap;

  const VoicePulse({super.key, this.personaName = '', this.onTap});

  @override
  State<VoicePulse> createState() => _VoicePulseState();
}

class _VoicePulseState extends State<VoicePulse>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1400),
  )..repeat();

  // Per-bar heights oscillate with a phase offset → travelling wave.
  static const _heights = [10.0, 22.0, 34.0, 22.0, 10.0, 24.0, 14.0];
  // Light-enough tones — the pulse sits inside the navy persona bubble.
  static const _colors = [
    AppColors.lightBlue,
    AppColors.accent,
    Colors.white,
    AppColors.accent,
    Colors.white,
    AppColors.lightBlue,
    AppColors.accent,
  ];

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: widget.onTap,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          AnimatedBuilder(
            animation: _c,
            builder: (_, __) => Row(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                for (var i = 0; i < _heights.length; i++)
                  _bar(i),
              ],
            ),
          ),
          if (widget.personaName.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              widget.personaName,
              style: const TextStyle(
                color: Colors.white70,
                fontSize: 10,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _bar(int i) {
    // Sine wave travelling across bars — smooth Siri-like pulse.
    final wave = (1 + math.sin(_c.value * 2 * math.pi + i * 0.9)) / 2;
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 2.5),
      width: 5,
      height: _heights[i] * (0.3 + 0.7 * wave),
      decoration: BoxDecoration(
        color: _colors[i],
        borderRadius: BorderRadius.circular(3),
      ),
    );
  }
}
