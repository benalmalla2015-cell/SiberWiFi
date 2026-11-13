import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../../core/theme/app_theme.dart';
import '../../data/topup_models.dart';
import '../providers/topup_provider.dart';

/// Instant top-up order history with live status refresh for pending items.
class TopupOrdersScreen extends ConsumerWidget {
  const TopupOrdersScreen({super.key});

  static const _serviceNames = {
    'yem': 'يمن موبايل', 'mtn': 'MTN / YOU', 'saba': 'سبأفون', 'sbay': 'سبأي',
    'yem4g': 'يمن 4G', 'adenet': 'عدن نت', 'post': 'هاتف ثابت/ADSL',
    'elect': 'كهرباء', 'water': 'ماء', 'games': 'ألعاب',
    'sabagomla': 'جملة سبأفون', 'mtngomla': 'جملة MTN', 'mobilegomla': 'جملة يمن موبايل',
  };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ordersAsync = ref.watch(topupOrdersProvider);
    final fmt = NumberFormat('#,##0.##', 'ar');

    return Scaffold(
      backgroundColor: const Color(0xFFF6F7FB),
      appBar: AppBar(
        title: const Text('سجل عمليات الشحن الفوري'),
        backgroundColor: AppColors.primary,
        foregroundColor: Colors.white,
        elevation: 0,
      ),
      body: ordersAsync.when(
        loading: () => const Center(
          child: CircularProgressIndicator(color: AppColors.primary),
        ),
        error: (_, __) => Center(
          child: TextButton.icon(
            onPressed: () => ref.invalidate(topupOrdersProvider),
            icon: const Icon(Icons.refresh_rounded),
            label: const Text('إعادة المحاولة', style: TextStyle(fontFamily: 'Cairo')),
          ),
        ),
        data: (orders) {
          if (orders.isEmpty) {
            return const Center(
              child: Text('لا توجد عمليات بعد',
                  style: TextStyle(fontFamily: 'Cairo', color: AppColors.textGray)),
            );
          }
          return RefreshIndicator(
            color: AppColors.primary,
            onRefresh: () async => ref.invalidate(topupOrdersProvider),
            child: ListView.separated(
              padding: const EdgeInsets.all(16),
              itemCount: orders.length,
              separatorBuilder: (_, __) => const SizedBox(height: 10),
              itemBuilder: (_, i) => _orderCard(context, ref, orders[i], fmt),
            ),
          );
        },
      ),
    );
  }

  (Color, IconData, String) _statusMeta(TopupOrder o) => switch (o.status) {
        'done' => (AppColors.success, Icons.check_circle_rounded, 'مكتملة'),
        'pending' => (AppColors.accent, Icons.hourglass_top_rounded, 'قيد المعالجة'),
        'banned' => (AppColors.error, Icons.block_rounded, 'محظورة — تم الاسترداد'),
        _ => (AppColors.error, Icons.error_rounded, 'فشلت — تم الاسترداد'),
      };

  Widget _orderCard(
      BuildContext context, WidgetRef ref, TopupOrder o, NumberFormat fmt) {
    final (color, icon, label) = _statusMeta(o);
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.divider),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, color: color, size: 22),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  '${_serviceNames[o.serviceCode] ?? o.serviceCode} — ${o.target}',
                  style: const TextStyle(
                      fontFamily: 'Cairo',
                      fontSize: 13.5,
                      fontWeight: FontWeight.bold),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(label,
                    style: TextStyle(
                        fontFamily: 'Cairo',
                        fontSize: 11,
                        color: color,
                        fontWeight: FontWeight.bold)),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text('المبلغ: ${fmt.format(o.amount)} ر.ي',
                  style: const TextStyle(
                      fontFamily: 'Cairo', fontSize: 12, color: AppColors.textGray)),
              Text('الخصم: ${fmt.format(o.totalCharged)} ر.ي',
                  style: const TextStyle(
                      fontFamily: 'Cairo',
                      fontSize: 12,
                      fontWeight: FontWeight.w600)),
            ],
          ),
          if (o.resultDesc != null && o.resultDesc!.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(o.resultDesc!,
                  style: const TextStyle(
                      fontFamily: 'Cairo', fontSize: 11.5, color: AppColors.textGray)),
            ),
          if (o.isPending) ...[
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: () async {
                  try {
                    await ref.read(topupProvider.notifier).refreshStatus(o.id);
                  } catch (_) {}
                },
                icon: const Icon(Icons.refresh_rounded, size: 18),
                label: const Text('تحديث الحالة',
                    style: TextStyle(fontFamily: 'Cairo', fontSize: 12)),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
