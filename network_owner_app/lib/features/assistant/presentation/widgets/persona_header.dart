import 'package:flutter/material.dart';
import '../../../../core/theme/app_theme.dart';
import '../../data/assistant_service.dart';

/// Circular persona avatar with a colored ring (PLAN §6 design spec).
/// The icon/color derive from avatar_key/role/gender so each team member
/// looks distinct even before real photos are wired in.
class PersonaAvatar extends StatelessWidget {
  final AssistantPersona persona;
  final double radius;

  const PersonaAvatar({super.key, required this.persona, this.radius = 20});

  @override
  Widget build(BuildContext context) {
    final isFemale = persona.gender == 'f';
    final ring = isFemale ? AppColors.accent : AppColors.lightBlue;
    return Container(
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(color: ring, width: 2),
      ),
      child: CircleAvatar(
        radius: radius,
        backgroundColor:
            isFemale ? const Color(0xFFFBE9EA) : const Color(0xFFE8EEFB),
        child: Icon(
          _iconFor(persona),
          size: radius + 2,
          color: isFemale ? AppColors.accent : AppColors.primary,
        ),
      ),
    );
  }

  static IconData _iconFor(AssistantPersona p) {
    final key = '${p.avatarKey} ${p.role}'.toLowerCase();
    if (key.contains('engineer') || key.contains('مهندس')) {
      return Icons.engineering_outlined;
    }
    if (key.contains('sales') || key.contains('مبيع') || key.contains('محلل')) {
      return Icons.insights_outlined;
    }
    if (key.contains('support') || key.contains('دعم')) {
      return Icons.headset_mic_outlined;
    }
    if (p.gender == 'f') return Icons.face_3_outlined;
    if (p.gender == 'm') return Icons.person_outline;
    return Icons.smart_toy_outlined;
  }
}

/// Avatar + name + role line used in the app bar — the "you're talking to a
/// real team member" feel.
class PersonaHeader extends StatelessWidget {
  final AssistantPersona persona;

  const PersonaHeader({super.key, required this.persona});

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        PersonaAvatar(persona: persona),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                persona.name.isEmpty ? 'مساعد سايبر' : persona.name,
                style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
                overflow: TextOverflow.ellipsis,
              ),
              Text(
                persona.role.isEmpty ? 'فريق سايبر' : persona.role,
                style: const TextStyle(fontSize: 11, color: Colors.white70),
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
        ),
      ],
    );
  }
}
