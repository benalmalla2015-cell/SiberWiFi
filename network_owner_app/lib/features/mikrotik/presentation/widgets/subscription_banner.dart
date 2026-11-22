import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/theme/app_theme.dart';
import '../../data/entitlement_service.dart';
import '../providers/entitlement_provider.dart';

/// Trial / expired / active banner — rendered wherever the owner needs
/// a subscription entry point (devices list, router dashboard).
/// Only rendered once the backend answers; invisible during the
/// allow-all rollout phase so a fake "expired" never shows.
class SubscriptionBanner extends ConsumerWidget {
  const SubscriptionBanner({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Hidden until the server answers — never show a fake "expired".
    if (!ref.watch(entitlementLoadedProvider)) {
      return const SizedBox.shrink();
    }
    final daysLeft = ref.watch(trialDaysLeftProvider);
    final svc = EntitlementService.instance;
    final paid = svc.hasPaidAccess;

    // Active paid plan still shows (as a green status) so the owner
    // always has an entry point to manage the subscription.
    final (color, text) = svc.isActiveSub
        ? (const Color(0xFF16A34A), 'اشتراك نشط — ${svc.plan}')
        : paid
            ? (
                const Color(0xFFF59E0B),
                'فترة تجريبية — بقي ${daysLeft ?? 0} يوم'
              )
            : (
                AppColors.accent,
                'انتهت صلاحية الاشتراك — رقِّ حسابك لاستعادة كل الميزات'
              );

    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Material(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: () => context.push('/mikrotik/subscription'),
          child: Padding(
            padding: const EdgeInsets.symmetric(
                horizontal: 14, vertical: 12),
            child: Row(
              children: [
                Icon(
                  !paid
                      ? Icons.error_outline
                      : Icons.workspace_premium_outlined,
                  color: color,
                  size: 20,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(text,
                      style: TextStyle(
                          color: color,
                          fontWeight: FontWeight.w600,
                          fontSize: 12.5)),
                ),
                Text('الاشتراك',
                    style: TextStyle(
                        color: color,
                        fontWeight: FontWeight.bold,
                        fontSize: 12)),
                const Icon(Icons.arrow_forward_ios,
                    size: 12, color: AppColors.textLight),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
