import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/theme/app_theme.dart';
import '../../data/topup_models.dart';
import '../providers/topup_provider.dart';
import 'topup_orders_screen.dart';
import 'topup_payment_screen.dart';

/// "خدمة سداد باقات الإنترنت وشركات الإتصالات" — instant top-up services
/// catalog rendered from the server-side services list.
class BillPaymentScreen extends ConsumerWidget {
  const BillPaymentScreen({super.key});

  static const _categoryMeta = {
    'mobile': ('شحن الهواتف', Color(0xFF1E2D7D)),
    'landline': ('هاتف ثابت / ADSL', Color(0xFF0E8A8A)),
    'utility': ('كهرباء وماء', Color(0xFFE8890C)),
    'game': ('ألعاب وبطاقات', Color(0xFF7B4FE0)),
    'wholesale': ('شحن الجملة', Color(0xFF0E8A4E)),
  };

  static const _icons = {
    'yem': Icons.smartphone_rounded,
    'mtn': Icons.signal_cellular_alt_rounded,
    'saba': Icons.phone_android_rounded,
    'sbay': Icons.phone_iphone_rounded,
    'yem4g': Icons.network_cell_rounded,
    'adenet': Icons.router_rounded,
    'post': Icons.settings_phone_rounded,
    'elect': Icons.electric_bolt_rounded,
    'water': Icons.water_drop_rounded,
    'games': Icons.sports_esports_rounded,
    'sabagomla': Icons.inventory_2_rounded,
    'mtngomla': Icons.inventory_2_rounded,
    'mobilegomla': Icons.inventory_2_rounded,
  };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final servicesAsync = ref.watch(topupServicesProvider);

    return Scaffold(
      backgroundColor: const Color(0xFFF6F7FB),
      appBar: AppBar(
        title: const Text('خدمة سداد باقات الإنترنت وشركات الإتصالات',
            style: TextStyle(fontSize: 15)),
        backgroundColor: AppColors.primary,
        foregroundColor: Colors.white,
        elevation: 0,
        actions: [
          IconButton(
            tooltip: 'سجل العمليات',
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const TopupOrdersScreen()),
            ),
            icon: const Icon(Icons.receipt_long_rounded),
          ),
        ],
      ),
      body: servicesAsync.when(
        loading: () => const Center(
          child: CircularProgressIndicator(color: AppColors.primary),
        ),
        error: (e, __) => _errorState(context, ref, e),
        data: (services) {
          if (services.isEmpty) return _emptyState();
          return RefreshIndicator(
            color: AppColors.primary,
            onRefresh: () async => ref.invalidate(topupServicesProvider),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
              children: [
                for (final entry in _categoryMeta.entries)
                  if (services.any((s) => s.category == entry.key)) ...[
                    _sectionTitle(entry.value.$1, entry.value.$2),
                    const SizedBox(height: 10),
                    _servicesGrid(
                      context,
                      services.where((s) => s.category == entry.key).toList(),
                      entry.value.$2,
                    ),
                    const SizedBox(height: 20),
                  ],
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _sectionTitle(String title, Color color) {
    return Row(
      children: [
        Container(
          width: 4,
          height: 18,
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(4),
          ),
        ),
        const SizedBox(width: 8),
        Text(
          title,
          style: const TextStyle(
            fontFamily: 'Cairo',
            fontSize: 15,
            fontWeight: FontWeight.bold,
            color: AppColors.textDark,
          ),
        ),
      ],
    );
  }

  Widget _servicesGrid(
      BuildContext context, List<TopupService> services, Color color) {
    return GridView.count(
      crossAxisCount: 3,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      mainAxisSpacing: 12,
      crossAxisSpacing: 12,
      childAspectRatio: 0.92,
      children: [
        for (final s in services)
          _serviceCard(context, s, _icons[s.code] ?? Icons.flash_on_rounded, color),
      ],
    );
  }

  Widget _serviceCard(
      BuildContext context, TopupService service, IconData icon, Color color) {
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: () => Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => TopupPaymentScreen(service: service)),
        ),
        child: Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: AppColors.divider),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Icon(icon, color: color, size: 26),
              ),
              const SizedBox(height: 8),
              Text(
                service.nameAr,
                textAlign: TextAlign.center,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontFamily: 'Cairo',
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  color: AppColors.textDark,
                  height: 1.3,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _emptyState() {
    return const Center(
      child: Text(
        'لا توجد خدمات متاحة حالياً',
        style: TextStyle(fontFamily: 'Cairo', color: AppColors.textGray),
      ),
    );
  }

  Widget _errorState(BuildContext context, WidgetRef ref, Object error) {
    final s = error.toString();
    final offline = s.contains('SocketException') ||
        s.contains('Failed host lookup') ||
        s.contains('Network is unreachable') ||
        s.contains('Connection refused') ||
        s.contains('timed out') ||
        s.contains('connectionError') ||
        s.contains('Connection error');
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.cloud_off_rounded, size: 52, color: AppColors.textLight),
          const SizedBox(height: 12),
          Text(
            offline
                ? 'لا يوجد اتصال بالإنترنت'
                : 'تعذر تحميل الخدمات، حاول مرة أخرى',
            style: const TextStyle(fontFamily: 'Cairo', color: AppColors.textGray),
          ),
          const SizedBox(height: 12),
          TextButton.icon(
            onPressed: () => ref.invalidate(topupServicesProvider),
            icon: const Icon(Icons.refresh_rounded),
            label: const Text('إعادة المحاولة', style: TextStyle(fontFamily: 'Cairo')),
          ),
        ],
      ),
    );
  }
}
