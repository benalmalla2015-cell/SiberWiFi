import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../../core/theme/app_theme.dart';
import '../../data/topup_models.dart';
import '../../data/topup_offer_parser.dart';
import '../providers/topup_provider.dart';

/// Lists the number's available offers for services that expose an
/// offers endpoint (yem / mtn / saba). Activation is enabled for Yemen
/// Mobile offers — price is always resolved server-side.
class TopupOffersScreen extends ConsumerWidget {
  final TopupService service;
  final String number;
  final String account;
  const TopupOffersScreen(
      {super.key,
      required this.service,
      required this.number,
      this.account = 'south'});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final args = (service: service.code, num: number, account: account);
    final offersAsync = ref.watch(topupOffersProvider(args));

    return Scaffold(
      backgroundColor: const Color(0xFFF6F7FB),
      appBar: AppBar(
        title: Text('عروض ${service.nameAr}'),
        backgroundColor: AppColors.primary,
        foregroundColor: Colors.white,
        elevation: 0,
      ),
      body: offersAsync.when(
        loading: () => const Center(
          child: CircularProgressIndicator(color: AppColors.primary),
        ),
        error: (e, _) => _error(e.toString(), ref, args),
        data: (data) {
          final offers = TopupOfferParser.extract(data);
          if (offers.isEmpty) {
            return const Center(
              child: Text('لا توجد عروض متاحة لهذا الرقم',
                  style: TextStyle(fontFamily: 'Cairo', color: AppColors.textGray)),
            );
          }
          return ListView.separated(
            padding: const EdgeInsets.all(16),
            itemCount: offers.length,
            separatorBuilder: (_, __) => const SizedBox(height: 10),
            itemBuilder: (_, i) => _offerCard(context, ref, offers[i]),
          );
        },
      ),
    );
  }

  Widget _offerCard(BuildContext context, WidgetRef ref, Map<String, dynamic> o) {
    final price = TopupOfferParser.price(o);
    final id = TopupOfferParser.id(o);
    final key = TopupOfferParser.key(o);
    final canActivate = service.code == 'yem' && (id != null || key != null);

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.divider),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(TopupOfferParser.title(o),
              style: const TextStyle(
                  fontFamily: 'Cairo', fontSize: 14, fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          for (final e in TopupOfferParser.details(o))
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 1.5),
              child: Text(
                  '${TopupOfferParser.fieldLabel(e.key)}: ${TopupOfferParser.fieldValue(e.key, e.value)}',
                  style: const TextStyle(
                      fontFamily: 'Cairo', fontSize: 12, color: AppColors.textGray)),
            ),
          if (price != null) ...[
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: AppColors.success.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text('السعر: ${NumberFormat('#,##0.##', 'ar').format(double.tryParse(price) ?? 0)} ر.ي',
                  style: const TextStyle(
                      fontFamily: 'Cairo',
                      fontSize: 12,
                      color: AppColors.success,
                      fontWeight: FontWeight.bold)),
            ),
          ],
          if (canActivate) ...[
            const SizedBox(height: 10),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.accent,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12)),
                ),
                onPressed: () => _activate(context, ref, o, id, key),
                child: const Text('تفعيل العرض',
                    style: TextStyle(fontFamily: 'Cairo')),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Future<void> _activate(BuildContext context, WidgetRef ref,
      Map<String, dynamic> o, String? id, String? key) async {
    final isKey = id == null && key != null;
    bool solfa = false;
    final method = await showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => SimpleDialog(
          title: const Text('نوع التفعيل',
              textAlign: TextAlign.center,
              style: TextStyle(fontFamily: 'Cairo')),
          children: [
            for (final m in [('New', 'تفعيل جديد'), ('Renew', 'تجديد'), ('Remove', 'إلغاء العرض')])
              SimpleDialogOption(
                onPressed: () => Navigator.pop(ctx, m.$1),
                child: Text(m.$2, style: const TextStyle(fontFamily: 'Cairo')),
              ),
            if (isKey)
              CheckboxListTile(
                dense: true,
                controlAffinity: ListTileControlAffinity.leading,
                title: const Text('تفعيل بالسلفة',
                    style: TextStyle(fontFamily: 'Cairo', fontSize: 13)),
                value: solfa,
                onChanged: (v) => setDlg(() => solfa = v ?? false),
              ),
          ],
        ),
      ),
    );
    if (method == null) return;

    try {
      await ref.read(topupProvider.notifier).activateOffer({
        'service': service.code,
        'num': number,
        'offer': id ?? key,
        'offer_kind': id != null ? 'id' : 'key',
        'method': method,
        'account': account,
        if (isKey) 'solfa': solfa ? 'Y' : 'N',
      });
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('تم إرسال طلب التفعيل',
              style: TextStyle(fontFamily: 'Cairo')),
          behavior: SnackBarBehavior.floating,
        ));
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(e.toString(), style: const TextStyle(fontFamily: 'Cairo')),
          behavior: SnackBarBehavior.floating,
        ));
      }
    }
  }

  Widget _error(String msg, WidgetRef ref,
      ({String service, String num, String account}) args) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.cloud_off_rounded, size: 48, color: AppColors.textLight),
          const SizedBox(height: 10),
          const Text('تعذر تحميل العروض',
              style: TextStyle(fontFamily: 'Cairo', color: AppColors.textGray)),
          TextButton.icon(
            onPressed: () => ref.invalidate(topupOffersProvider(args)),
            icon: const Icon(Icons.refresh_rounded),
            label: const Text('إعادة المحاولة', style: TextStyle(fontFamily: 'Cairo')),
          ),
        ],
      ),
    );
  }
}
