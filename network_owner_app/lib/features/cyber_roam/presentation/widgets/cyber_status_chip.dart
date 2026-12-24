import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/theme/app_theme.dart';
import '../providers/cyber_providers.dart';
import '../screens/earnings_screen.dart';
import '../screens/join_cyber_screen.dart';

/// Shows the CyberNet join state on a network card:
/// not joined → invite chip that opens the join flow; joined → green
/// «شبكتك منضمة» chip that opens the earnings screen.
class CyberStatusChip extends ConsumerWidget {
  final String networkKey;
  final String networkName;

  const CyberStatusChip({
    super.key,
    required this.networkKey,
    required this.networkName,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final joinAsync = ref.watch(cyberJoinProvider(networkKey));
    final joined = joinAsync.valueOrNull;

    final isJoined = joined != null;
    final color = isJoined ? AppColors.success : AppColors.primary;

    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: () async {
        await Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => isJoined
                ? CyberEarningsScreen(networkKey: networkKey)
                : JoinCyberScreen(
                    networkKey: networkKey, networkName: networkName),
          ),
        );
        ref.invalidate(cyberJoinProvider(networkKey));
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.07),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: color.withValues(alpha: 0.25)),
        ),
        child: Row(
          children: [
            Icon(
              isJoined ? Icons.verified : Icons.public,
              size: 15,
              color: color,
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                isJoined ? 'شبكتك منضمة لسايبرنت' : 'انضم لسايبرنت',
                style: TextStyle(
                  color: color,
                  fontSize: 12,
                  fontWeight: FontWeight.bold,
                ),
                overflow: TextOverflow.ellipsis,
              ),
            ),
            Icon(Icons.arrow_forward_ios, size: 11, color: color),
          ],
        ),
      ),
    );
  }
}
