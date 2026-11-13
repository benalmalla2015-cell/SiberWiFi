import 'package:flutter/material.dart';

import '../../../core/theme/app_theme.dart';
import '../assistant_models.dart';

/// Circular persona avatar — initials on a deterministic brand-palette
/// gradient derived from the persona's avatar_key so each support-team
/// member keeps a stable identity color.
class PersonaAvatar extends StatelessWidget {
  final AssistantPersona persona;
  final double size;

  const PersonaAvatar({super.key, required this.persona, this.size = 40});

  static const _palette = [
    [AppColors.primaryDark, AppColors.primary],
    [Color(0xFF8E2A3A), AppColors.accent],
    [Color(0xFF0E6B5C), Color(0xFF12A38B)],
    [Color(0xFF5B3FA8), Color(0xFF8E5AE2)],
    [Color(0xFF9A5B13), Color(0xFFE8963A)],
    [Color(0xFF1B4F8A), Color(0xFF3AB0E2)],
  ];

  @override
  Widget build(BuildContext context) {
    final idx = persona.avatarKey.isEmpty
        ? persona.name.hashCode.abs() % _palette.length
        : persona.avatarKey.hashCode.abs() % _palette.length;
    final colors = _palette[idx];
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: colors,
          begin: Alignment.topRight,
          end: Alignment.bottomLeft,
        ),
        shape: BoxShape.circle,
        border: Border.all(color: Colors.white, width: 2),
        boxShadow: [
          BoxShadow(
            color: colors.last.withValues(alpha: 0.35),
            blurRadius: 8,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      alignment: Alignment.center,
      child: Text(
        persona.name.isNotEmpty ? persona.name.characters.first : 'س',
        style: TextStyle(
          fontFamily: 'Cairo',
          fontSize: size * 0.42,
          fontWeight: FontWeight.bold,
          color: Colors.white,
          height: 1.1,
        ),
      ),
    );
  }
}
