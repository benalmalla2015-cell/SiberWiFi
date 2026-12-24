import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../../core/theme/app_theme.dart';
import '../../data/cyber_api.dart';
import '../../data/cyber_join_state.dart';
import '../providers/cyber_providers.dart';

class CyberEarningsScreen extends ConsumerWidget {
  final String networkKey;

  const CyberEarningsScreen({super.key, required this.networkKey});

  static String fmtBytes(int bytes) {
    if (bytes >= 1024 * 1024 * 1024) {
      return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(1)} GB';
    }
    if (bytes >= 1024 * 1024) {
      return '${(bytes / (1024 * 1024)).toStringAsFixed(0)} MB';
    }
    return '${(bytes / 1024).toStringAsFixed(0)} KB';
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final joinAsync = ref.watch(cyberJoinProvider(networkKey));
    return Scaffold(
      appBar: AppBar(title: const Text('أرباح سايبرنت')),
      body: joinAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('خطأ: $e')),
        data: (state) {
          if (state == null) {
            return const Center(
              child: Padding(
                padding: EdgeInsets.all(32),
                child: Text(
                  'شبكتك غير منضمة لسايبرنت بعد — انضم أولاً من بطاقة الشبكة',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: AppColors.textGray),
                ),
              ),
            );
          }
          final earningsAsync =
              ref.watch(cyberEarningsProvider(state.cyberNetworkId));
          return earningsAsync.when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (e, _) => Center(child: Text('خطأ: $e')),
            data: (e) => _Body(state: state, earnings: e),
          );
        },
      ),
    );
  }
}

class _Body extends ConsumerWidget {
  final CyberJoinState state;
  final CyberEarnings earnings;

  const _Body({required this.state, required this.earnings});

  Future<void> _requestPayout(BuildContext context, WidgetRef ref) async {
    final ctrl =
        TextEditingController(text: earnings.payable.toString());
    final amount = await showDialog<int>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('طلب سحب'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('أدخل المبلغ المطلوب سحبه (ر.ي)',
                style: TextStyle(fontSize: 13, color: AppColors.textGray)),
            const SizedBox(height: 12),
            TextField(
              controller: ctrl,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              decoration: const InputDecoration(
                labelText: 'المبلغ',
                suffixText: 'ر.ي',
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('إلغاء')),
          ElevatedButton(
              onPressed: () =>
                  Navigator.pop(ctx, int.tryParse(ctrl.text.trim())),
              child: const Text('إرسال الطلب')),
        ],
      ),
    );
    if (amount == null || amount <= 0) return;
    if (!context.mounted) return;
    try {
      final msg = await ref
          .read(cyberApiProvider)
          .requestPayout(state.cyberNetworkId, amount);
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(msg),
        backgroundColor: AppColors.success,
      ));
    } catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text('فشل طلب السحب: $e'),
        backgroundColor: AppColors.error,
      ));
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return RefreshIndicator(
      onRefresh: () async =>
          ref.invalidate(cyberEarningsProvider(state.cyberNetworkId)),
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          _PayableCard(
            payable: earnings.payable,
            stub: earnings.stub,
            onPayout: () => _requestPayout(context, ref),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: _UsageCard(
                  label: 'استهلاك اليوم',
                  value: CyberEarningsScreen.fmtBytes(earnings.todayBytes),
                  icon: Icons.today_outlined,
                  color: AppColors.lightBlue,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _UsageCard(
                  label: 'استهلاك الأسبوع',
                  value: CyberEarningsScreen.fmtBytes(earnings.weekBytes),
                  icon: Icons.date_range_outlined,
                  color: AppColors.primary,
                ),
              ),
            ],
          ),
          const SizedBox(height: 20),
          Row(
            children: [
              const Icon(Icons.devices_other,
                  size: 18, color: AppColors.textGray),
              const SizedBox(width: 6),
              Text('جلسات المشتركين (${earnings.sessions.length})',
                  style: const TextStyle(
                      fontWeight: FontWeight.bold, fontSize: 14)),
            ],
          ),
          const SizedBox(height: 8),
          if (earnings.sessions.isEmpty)
            const Padding(
              padding: EdgeInsets.all(24),
              child: Center(
                child: Text('لا جلسات مسجلة بعد',
                    style: TextStyle(color: AppColors.textGray)),
              ),
            )
          else
            ...earnings.sessions.map((s) => _SessionRow(s: s)),
          const SizedBox(height: 16),
          Text(
            'معرف الشبكة: ${state.nasIdentifier}',
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 11, color: AppColors.textLight),
          ),
        ],
      ),
    );
  }
}

class _PayableCard extends StatelessWidget {
  final int payable;
  final bool stub;
  final VoidCallback onPayout;

  const _PayableCard({
    required this.payable,
    required this.stub,
    required this.onPayout,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFF16235F), Color(0xFF1E2D7D), Color(0xFF2A3A9A)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(18),
        boxShadow: [
          BoxShadow(
            color: AppColors.primary.withValues(alpha: 0.3),
            blurRadius: 14,
            offset: const Offset(0, 5),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Text('رصيد قابل للسحب',
                  style: TextStyle(color: Colors.white70, fontSize: 13)),
              const Spacer(),
              if (stub)
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Text('بيانات تجريبية',
                      style: TextStyle(color: Colors.white70, fontSize: 10)),
                ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            '${NumberFormat('#,###').format(payable)} ر.ي',
            style: const TextStyle(
              color: Colors.white,
              fontSize: 30,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 14),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton.icon(
              onPressed: payable > 0 ? onPayout : null,
              icon: const Icon(Icons.payments_outlined),
              label: const Text('طلب سحب'),
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.white,
                foregroundColor: AppColors.primary,
                padding: const EdgeInsets.symmetric(vertical: 12),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _UsageCard extends StatelessWidget {
  final String label;
  final String value;
  final IconData icon;
  final Color color;

  const _UsageCard({
    required this.label,
    required this.value,
    required this.icon,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: color.withValues(alpha: 0.2)),
        boxShadow: [
          BoxShadow(
            color: color.withValues(alpha: 0.07),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        children: [
          Icon(icon, color: color, size: 22),
          const SizedBox(height: 8),
          Text(value,
              style: TextStyle(
                  color: color, fontWeight: FontWeight.bold, fontSize: 16)),
          const SizedBox(height: 4),
          Text(label,
              style: const TextStyle(color: AppColors.textGray, fontSize: 11)),
        ],
      ),
    );
  }
}

class _SessionRow extends StatelessWidget {
  final CyberSessionEntry s;
  const _SessionRow({required this.s});

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: AppColors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.divider),
      ),
      child: Row(
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: AppColors.primary.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(10),
            ),
            child: const Icon(Icons.sim_card_outlined,
                color: AppColors.primary, size: 18),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(s.sim,
                    style: const TextStyle(
                        fontWeight: FontWeight.bold, fontSize: 13)),
                Text(
                  DateFormat('yyyy-MM-dd HH:mm').format(s.startedAt),
                  style: const TextStyle(
                      fontSize: 11, color: AppColors.textGray),
                ),
              ],
            ),
          ),
          Text(
            CyberEarningsScreen.fmtBytes(s.bytes),
            style: const TextStyle(
                fontWeight: FontWeight.bold,
                fontSize: 13,
                color: AppColors.lightBlue),
          ),
        ],
      ),
    );
  }
}
