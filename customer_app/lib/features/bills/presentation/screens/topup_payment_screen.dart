import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../auth/presentation/providers/auth_provider.dart';
import '../../../wallet/presentation/providers/wallet_provider.dart';
import '../../data/arabic_tafqeet.dart';
import '../../data/topup_models.dart';
import '../../data/topup_offer_parser.dart';
import '../providers/topup_provider.dart';
import 'topup_offers_screen.dart';

/// Dynamic payment form driven by the service's `meta.fields` spec —
/// one screen covers all top-up services (mobile, landline, utilities,
/// games, wholesale).
class TopupPaymentScreen extends ConsumerStatefulWidget {
  final TopupService service;
  const TopupPaymentScreen({super.key, required this.service});

  @override
  ConsumerState<TopupPaymentScreen> createState() => _TopupPaymentScreenState();
}

class _TopupPaymentScreenState extends ConsumerState<TopupPaymentScreen> {
  final _formKey = GlobalKey<FormState>();
  final Map<String, TextEditingController> _ctrl = {};
  final Map<String, String?> _selectValues = {};
  final _amountCtrl = TextEditingController();
  final _unitsCtrl = TextEditingController();
  bool _submitting = false;
  Map<String, dynamic>? _queryResult;
  bool _querying = false;
  bool _north = false; // بوابة الشمال — bill via the provider's north account
  bool _soundOn = true;
  bool _offersExpanded = false;
  String _tab = 'rasid'; // rasid | fory | packages | gomla
  FlutterTts? _tts;

  bool get _isGame => widget.service.category == 'game';
  String get _account => _north ? 'north' : 'south';

  /// Unit-count billing (Sabafon «وحدة») applies to the رصيد tab only.
  bool get _unitMode => widget.service.unitPrice > 0 && _tab == 'rasid';

  /// Line-type filter used for package visibility (مسبق الدفع / فوترة).
  String get _paytype {
    final v = _selectValues['paytype'] ?? _selectValues['type'] ?? 'prepaid';
    return (v == 'postpaid' || v == '2' || v == 'ftth') ? 'postpaid' : 'prepaid';
  }

  @override
  void initState() {
    super.initState();
    // Default gateway follows the user's own region — a south-region user
    // bills southern numbers/areas through the south gateway by default.
    // Toggling «بوابة الشمال» switches to north pricing with a live
    // conversion preview of the wallet charge.
    _north = ref.read(authProvider).user?.regionType == 'north';
    _loadSoundPref();
    for (final f in widget.service.fields) {
      if (f.type == 'select') {
        _selectValues[f.key] = f.options.isNotEmpty ? f.options.first['v'] : null;
      } else {
        _ctrl[f.key] = TextEditingController();
      }
    }
    _amountCtrl.addListener(() => setState(() {}));
    _unitsCtrl.addListener(() => setState(() {}));
  }

  Future<void> _loadSoundPref() async {
    final p = await SharedPreferences.getInstance();
    if (mounted) setState(() => _soundOn = p.getBool('topup_sound') ?? true);
  }

  Future<void> _toggleSound(bool v) async {
    setState(() => _soundOn = v);
    final p = await SharedPreferences.getInstance();
    await p.setBool('topup_sound', v);
  }

  /// Voice alert «تم التسديد بنجاح» — Arabic TTS, gated by the user's toggle.
  Future<void> _speakSuccess() async {
    if (!_soundOn) return;
    try {
      _tts ??= FlutterTts()
        ..setLanguage('ar')
        ..setSpeechRate(0.5);
      await _tts!.speak('تم التسديد بنجاح');
    } catch (_) {}
  }

  @override
  void dispose() {
    for (final c in _ctrl.values) {
      c.dispose();
    }
    _amountCtrl.dispose();
    _unitsCtrl.dispose();
    super.dispose();
  }

  /// Priced amount in the gateway's currency — in unit mode the server
  /// multiplies units × unit_price; locally we mirror it for the preview.
  double get _amount => _unitMode
      ? (double.tryParse(_unitsCtrl.text.trim()) ?? 0) * widget.service.unitPrice
      : double.tryParse(_amountCtrl.text.trim()) ?? 0;
  double get _fee => widget.service.feeFor(_amount);
  double get _total => _amount + _fee;

  String _numValue() => _ctrl['num']?.text.trim() ?? _ctrl['mobile']?.text.trim() ?? '';

  Map<String, dynamic> _buildBody() {
    final body = <String, dynamic>{'service': widget.service.code};
    for (final f in widget.service.fields) {
      if (f.type == 'select' && f.options.isNotEmpty) {
        body[f.key] = _selectValues[f.key];
      } else {
        body[f.key] = _ctrl[f.key]?.text.trim() ?? '';
      }
    }
    if (!_isGame) {
      if (_unitMode) {
        // Units are priced server-side — never send a raw amount here.
        body['units'] = _unitsCtrl.text.trim();
      } else {
        body['amount'] = _amountCtrl.text.trim();
      }
    }
    body['account'] = _account;
    return body;
  }

  Future<void> _runQuery() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    setState(() {
      _querying = true;
      _queryResult = null;
    });
    try {
      final body = _buildBody();
      final res = await ref.read(topupQueryProvider(body).future);
      setState(() => _queryResult = res);
    } catch (e) {
      _toast('تعذر الاستعلام — تأكد من البيانات');
    } finally {
      if (mounted) setState(() => _querying = false);
    }
  }

  Future<void> _submit() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    if (!_isGame && _amount <= 0) {
      _toast(_unitMode ? 'أدخل عدد الوحدات' : 'أدخل مبلغاً صحيحاً');
      return;
    }
    if (_isGame && _amount <= 0) {
      _toast('أدخل قيمة البطاقة');
      return;
    }

    final confirmed = await _confirmDialog();
    if (confirmed != true) return;

    setState(() => _submitting = true);
    try {
      final body = _buildBody();
      if (_isGame) {
        body['amount'] = _amountCtrl.text.trim();
        body['mobile'] = _numValue();
      }
      final order = _isGame
          ? await ref.read(topupProvider.notifier).game(body)
          : await ref.read(topupProvider.notifier).pay(body);
      if (!mounted) return;
      if ('${order['status'] ?? ''}' == 'done') _speakSuccess();
      await _resultSheet(order);
    } catch (e) {
      _toast(e.toString());
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  /// Activate a predefined package — the code is resolved server-side so the
  /// price and provider call can never be tampered with.
  Future<void> _payPackage(TopupPackage pkg) async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    final num = _numValue();
    if (num.isEmpty) {
      _toast('أدخل رقم الهاتف/المشترك أولاً');
      return;
    }

    final confirmed = await _confirmDialog(
      extraRows: [_confirmRow('الباقة', pkg.name)],
      amountOverride: pkg.price,
    );
    if (confirmed != true) return;

    setState(() => _submitting = true);
    try {
      final body = _buildBody()..remove('amount');
      body['package'] = pkg.code;
      final order = await ref.read(topupProvider.notifier).pay(body);
      if (!mounted) return;
      if ('${order['status'] ?? ''}' == 'done') _speakSuccess();
      await _resultSheet(order);
    } catch (e) {
      _toast(e.toString());
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  Future<bool?> _confirmDialog({List<Widget> extraRows = const [], double? amountOverride}) {
    final amount = amountOverride ?? _amount;
    final fee = widget.service.feeFor(amount);
    final total = amount + fee;
    final fmt = NumberFormat('#,##0.##', 'ar');
    final currency = _north ? 'ر.ي شمال' : 'ر.ي جنوب';
    return showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text(
          'تأكيد الطلب',
          textAlign: TextAlign.center,
          style: TextStyle(fontFamily: 'Cairo', fontWeight: FontWeight.bold),
        ),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _confirmRow('الخدمة', widget.service.nameAr),
              _confirmRow('الرقم/المستفيد', _numValue()),
              ...extraRows,
              _confirmRow('البوابة', _north ? 'بوابة الشمال' : 'بوابة الجنوب'),
              _confirmRow('المبلغ', '${fmt.format(amount)} $currency'),
              if (fee > 0) _confirmRow('العمولة', '${fmt.format(fee)} $currency'),
              _confirmRow('الإجمالي', '${fmt.format(total)} $currency', bold: true),
              const SizedBox(height: 6),
              // Amount in words — guards against mis-typed amounts.
              Text(
                ArabicTafqeet.spell(total, unit: _north ? 'ريال شمال' : 'ريال'),
                textAlign: TextAlign.center,
                style: const TextStyle(
                    fontFamily: 'Cairo', fontSize: 11, color: AppColors.textGray),
              ),
              // When the gateway currency differs from the wallet's currency
              // the quote endpoint shows the exact converted charge.
              _walletQuote(amount),
            ],
          ),
        ),
        actionsAlignment: MainAxisAlignment.spaceEvenly,
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('إلغاء', style: TextStyle(fontFamily: 'Cairo')),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.primary,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('تأكيد الشحن', style: TextStyle(fontFamily: 'Cairo')),
          ),
        ],
      ),
    );
  }

  /// Live quote: «باقة بسعر الشمال ← ستدفع X ريال جنوبي» — the exact wallet
  /// deduction computed server-side with the admin-configured exchange rate.
  Widget _walletQuote(double amount) {
    return Consumer(
      builder: (context, ref, _) {
        final q = ref.watch(topupQuoteProvider(
            (service: widget.service.code, amount: amount, account: _account)));
        return q.when(
          data: (d) {
            if (d['converted'] != true) return const SizedBox.shrink();
            final charge = double.tryParse('${d['wallet_charge'] ?? 0}') ?? 0;
            final cur = d['wallet_currency'] == 'north' ? 'ر.ي شمال' : 'ر.ي جنوب';
            return Container(
              margin: const EdgeInsets.only(top: 10),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: AppColors.accent.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: AppColors.accent.withValues(alpha: 0.3)),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text('سيُخصم من محفظتك',
                      style: TextStyle(
                          fontFamily: 'Cairo',
                          fontSize: 12,
                          fontWeight: FontWeight.bold)),
                  Text('${NumberFormat('#,##0.##', 'ar').format(charge)} $cur',
                      style: const TextStyle(
                          fontFamily: 'Cairo',
                          fontSize: 13,
                          fontWeight: FontWeight.bold,
                          color: AppColors.accent)),
                ],
              ),
            );
          },
          loading: () => const Padding(
            padding: EdgeInsets.only(top: 10),
            child: SizedBox(
                height: 16,
                width: 16,
                child: CircularProgressIndicator(strokeWidth: 2)),
          ),
          error: (e, s) => const SizedBox.shrink(),
        );
      },
    );
  }

  Widget _confirmRow(String label, String value, {bool bold = false}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label,
              style: const TextStyle(fontFamily: 'Cairo', fontSize: 13, color: AppColors.textGray)),
          Flexible(
            child: Text(
              value,
              style: TextStyle(
                fontFamily: 'Cairo',
                fontSize: 13,
                fontWeight: bold ? FontWeight.bold : FontWeight.w600,
                color: bold ? AppColors.primary : AppColors.textDark,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _resultSheet(Map<String, dynamic> order) async {
    final status = order['status']?.toString() ?? 'pending';
    final desc = order['result_desc']?.toString() ??
        (status == 'done' ? 'تمت العملية بنجاح' : 'العملية قيد المعالجة');
    final orderId = int.tryParse('${order['id'] ?? 0}') ?? 0;

    await showModalBottomSheet(
      context: context,
      isDismissible: false,
      enableDrag: false,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => Padding(
        padding: const EdgeInsets.fromLTRB(24, 28, 24, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 72,
              height: 72,
              decoration: BoxDecoration(
                color: (status == 'done' ? AppColors.success : AppColors.accent)
                    .withValues(alpha: 0.12),
                shape: BoxShape.circle,
              ),
              child: Icon(
                status == 'done'
                    ? Icons.check_circle_rounded
                    : status == 'pending'
                        ? Icons.hourglass_top_rounded
                        : Icons.error_rounded,
                size: 42,
                color: status == 'done'
                    ? AppColors.success
                    : status == 'pending'
                        ? AppColors.accent
                        : AppColors.error,
              ),
            ),
            const SizedBox(height: 16),
            Text(
              status == 'done'
                  ? 'تمت العملية بنجاح'
                  : status == 'pending'
                      ? 'العملية قيد المعالجة'
                      : 'فشلت العملية',
              style: const TextStyle(
                fontFamily: 'Cairo',
                fontSize: 18,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              desc,
              textAlign: TextAlign.center,
              style: const TextStyle(
                  fontFamily: 'Cairo', fontSize: 13, color: AppColors.textGray),
            ),
            const SizedBox(height: 20),
            if (status == 'pending' && orderId > 0)
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: () async {
                    try {
                      final updated = await ref
                          .read(topupProvider.notifier)
                          .refreshStatus(orderId);
                      if (ctx.mounted) Navigator.pop(ctx);
                      if (mounted && updated.isDone) _toast('اكتملت العملية بنجاح');
                    } catch (_) {}
                  },
                  icon: const Icon(Icons.refresh_rounded),
                  label: const Text('تحديث الحالة',
                      style: TextStyle(fontFamily: 'Cairo')),
                ),
              ),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.primary,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14)),
                ),
                onPressed: () => Navigator.pop(ctx),
                child: const Text('حسناً', style: TextStyle(fontFamily: 'Cairo')),
              ),
            ),
          ],
        ),
      ),
    );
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
    final balanceAsync = ref.watch(walletBalanceProvider);
    final fmt = NumberFormat('#,##0.##', 'ar');

    return Scaffold(
      backgroundColor: const Color(0xFFF6F7FB),
      appBar: AppBar(
        title: Text(widget.service.nameAr),
        backgroundColor: AppColors.primary,
        foregroundColor: Colors.white,
        elevation: 0,
        actions: [
          IconButton(
            tooltip: _soundOn ? 'إيقاف التنبيه الصوتي' : 'تفعيل التنبيه الصوتي',
            icon: Icon(
                _soundOn ? Icons.volume_up_rounded : Icons.volume_off_rounded),
            onPressed: () => _toggleSound(!_soundOn),
          ),
        ],
      ),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            _balanceCard(balanceAsync, fmt),
            const SizedBox(height: 16),
            _card(
              child: Column(
                children: [
                  for (final f in widget.service.fields) ...[
                    _buildField(f),
                    const SizedBox(height: 14),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 12),
            _gatewayToggle(),
            if (widget.service.visibleTabs.length > 1) ...[
              const SizedBox(height: 12),
              _tabSelector(),
            ],
            const SizedBox(height: 12),
            ..._tabBody(fmt),
            if (_queryResult != null) ...[
              const SizedBox(height: 12),
              _queryResultCard(),
            ],
          ],
        ),
      ),
    );
  }

  /// Tab bar — TaizTel-style رصيد | فوري | باقات driven by meta.tabs.
  Widget _tabSelector() {
    const labels = {
      'rasid': 'رصيد',
      'fory': 'فوري',
      'packages': 'باقات',
      'gomla': 'جملة',
    };
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.divider),
      ),
      child: Row(
        children: [
          for (final t in widget.service.visibleTabs)
            Expanded(
              child: GestureDetector(
                onTap: () => setState(() => _tab = t),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 180),
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  decoration: BoxDecoration(
                    color: _tab == t ? AppColors.primary : Colors.transparent,
                    borderRadius: BorderRadius.circular(11),
                  ),
                  child: Text(
                    labels[t] ?? t,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontFamily: 'Cairo',
                      fontSize: 13,
                      fontWeight: FontWeight.bold,
                      color: _tab == t ? Colors.white : AppColors.textGray,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  /// Content for the active tab.
  List<Widget> _tabBody(NumberFormat fmt) {
    switch (_tab) {
      case 'fory':
        return [_foryGrid(fmt)];
      case 'packages':
        return [
          if (widget.service.offersEndpoint != null) ...[
            _offersSection(),
            const SizedBox(height: 12),
          ],
          _groupedPackagesCard(fmt),
        ];
      case 'gomla':
        return [_rasidTab(fmt, label: 'الكمية / المبلغ (ر.ي)')];
      default:
        return [_rasidTab(fmt)];
    }
  }

  /// رصيد tab — amount (or unit-count) billing + query + submit.
  Widget _rasidTab(NumberFormat fmt, {String? label}) {
    return Column(
      children: [
        _card(
          child: Column(
            children: [
              if (_unitMode) _unitsField() else _buildAmountField(label: label),
              if (widget.service.amountOptions.isNotEmpty) ...[
                const SizedBox(height: 10),
                _amountChips(),
              ],
              if (widget.service.netRatio > 0 && _amount > 0) ...[
                const SizedBox(height: 8),
                Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    'الصافي المستلم تقريباً: ${fmt.format((_amount * widget.service.netRatio).round())} ر.ي',
                    style: const TextStyle(
                        fontFamily: 'Cairo',
                        fontSize: 11,
                        color: AppColors.textGray),
                  ),
                ),
              ],
            ],
          ),
        ),
        if (_fee > 0 || _amount > 0) ...[
          const SizedBox(height: 12),
          _feeCard(fmt),
        ],
        if (widget.service.hasQuery || widget.service.offersEndpoint != null) ...[
          const SizedBox(height: 12),
          Row(
            children: [
              if (widget.service.hasQuery)
                Expanded(child: _secondaryBtn('استعلام', Icons.search_rounded, _querying ? null : _runQuery, _querying)),
              if (widget.service.hasQuery && widget.service.offersEndpoint != null)
                const SizedBox(width: 10),
              if (widget.service.offersEndpoint != null)
                Expanded(
                  child: _secondaryBtn('عروض الرقم', Icons.local_offer_rounded, () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => TopupOffersScreen(
                          service: widget.service,
                          number: _numValue(),
                          account: _account,
                        ),
                      ),
                    );
                  }, false),
                ),
            ],
          ),
        ],
        const SizedBox(height: 24),
        SizedBox(
          width: double.infinity,
          child: ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.accent,
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(vertical: 16),
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16)),
              elevation: 0,
            ),
            onPressed: _submitting ? null : _submit,
            child: _submitting
                ? const SizedBox(
                    height: 22,
                    width: 22,
                    child: CircularProgressIndicator(
                        strokeWidth: 2, color: Colors.white),
                  )
                : Text(
                    _isGame ? 'شحن البطاقة' : 'تنفيذ الشحن',
                    style: const TextStyle(
                        fontFamily: 'Cairo',
                        fontSize: 16,
                        fontWeight: FontWeight.bold),
                  ),
          ),
        ),
      ],
    );
  }

  /// فوري denominations — TaizTel-style فئة grid for the selected gateway.
  Widget _foryGrid(NumberFormat fmt) {
    final list = widget.service.foryFor(_account);
    if (list.isEmpty) {
      return _card(
        child: const Text('لا توجد فئات فوري لهذه البوابة',
            style: TextStyle(
                fontFamily: 'Cairo',
                fontSize: 12,
                color: AppColors.textGray)),
      );
    }
    return _card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('فئات فوري',
              style: TextStyle(
                  fontFamily: 'Cairo',
                  fontWeight: FontWeight.bold,
                  color: AppColors.primary)),
          const SizedBox(height: 10),
          GridView.count(
            crossAxisCount: 3,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            mainAxisSpacing: 8,
            crossAxisSpacing: 8,
            childAspectRatio: 1.15,
            children: [
              for (final p in list)
                InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: _submitting ? null : () => _payPackage(p),
                  child: Container(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF6F7FB),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: AppColors.divider),
                    ),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(p.name.replaceAll(' (جنوب)', '').replaceAll(' (شمال)', ''),
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                                fontFamily: 'Cairo',
                                fontSize: 11,
                                fontWeight: FontWeight.bold)),
                        const SizedBox(height: 2),
                        Text('${fmt.format(p.price)} ر.ي',
                            style: const TextStyle(
                                fontFamily: 'Cairo',
                                fontSize: 10,
                                color: AppColors.accent,
                                fontWeight: FontWeight.w600)),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  /// Grouped package sections — collapsible cards per catalog group.
  Widget _groupedPackagesCard(NumberFormat fmt) {
    final groups = widget.service
        .groupedPackages(account: _account, paytype: _paytype);
    if (groups.isEmpty) {
      return _card(
        child: const Text('لا توجد باقات متاحة لهذا النوع',
            style: TextStyle(
                fontFamily: 'Cairo',
                fontSize: 12,
                color: AppColors.textGray)),
      );
    }
    return Column(
      children: [
        for (final e in groups.entries)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: _card(
              child: Theme(
                data: Theme.of(context)
                    .copyWith(dividerColor: Colors.transparent),
                child: ExpansionTile(
                  tilePadding: EdgeInsets.zero,
                  childrenPadding: EdgeInsets.zero,
                  initiallyExpanded: true,
                  title: Text(e.key,
                      style: const TextStyle(
                          fontFamily: 'Cairo',
                          fontWeight: FontWeight.bold,
                          fontSize: 13,
                          color: AppColors.primary)),
                  children: [
                    for (final p in e.value) _packageTile(p, fmt),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }

  /// Package card row — name + spec chips + price + تفعيل.
  Widget _packageTile(TopupPackage p, NumberFormat fmt) {
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: const Color(0xFFF6F7FB),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(p.name,
                    style: const TextStyle(
                        fontFamily: 'Cairo',
                        fontSize: 13,
                        fontWeight: FontWeight.bold)),
                if (p.specs.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(
                      p.specs.join(' · '),
                      style: const TextStyle(
                          fontFamily: 'Cairo',
                          fontSize: 11,
                          color: AppColors.textGray),
                    ),
                  ),
                Text(
                  '${fmt.format(p.price)} ر.ي${p.note.isNotEmpty ? ' — ${p.note}' : ''}',
                  style: const TextStyle(
                      fontFamily: 'Cairo',
                      fontSize: 12,
                      color: AppColors.accent,
                      fontWeight: FontWeight.w600),
                ),
              ],
            ),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.primary,
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10)),
            ),
            onPressed: _submitting ? null : () => _payPackage(p),
            child: const Text('تفعيل',
                style: TextStyle(fontFamily: 'Cairo', fontSize: 12)),
          ),
        ],
      ),
    );
  }

  /// Units field (Sabafon «الرصيد بوحدة») — count × unit_price billed.
  Widget _unitsField() {
    final units = double.tryParse(_unitsCtrl.text.trim()) ?? 0;
    final fmt = NumberFormat('#,##0.##', 'ar');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TextFormField(
          controller: _unitsCtrl,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[\d.]'))],
          decoration: _inputDeco('عدد الوحدات (${widget.service.unitLabel})'),
          validator: (v) {
            final n = double.tryParse((v ?? '').trim());
            if (n == null || n <= 0) return 'أدخل عدد الوحدات';
            return null;
          },
        ),
        if (units > 0)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              'السعر شامل الضريبة: ${fmt.format(units * widget.service.unitPrice)} ر.ي',
              style: const TextStyle(
                  fontFamily: 'Cairo',
                  fontSize: 11,
                  color: AppColors.accent,
                  fontWeight: FontWeight.w600),
            ),
          ),
      ],
    );
  }

  /// North-gateway switch — identical to TaizTel's «بوابة الشمال» toggle:
  /// executes the operation through the provider's north account with
  /// northern-YER pricing (the wallet charge converts at the live rate).
  Widget _gatewayToggle() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
            color: _north ? AppColors.accent : AppColors.divider,
            width: _north ? 1.4 : 1),
      ),
      child: Row(
        children: [
          Icon(Icons.public_rounded,
              color: _north ? AppColors.accent : AppColors.textLight, size: 22),
          const SizedBox(width: 10),
          const Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('بوابة الشمال',
                    style: TextStyle(
                        fontFamily: 'Cairo',
                        fontSize: 13,
                        fontWeight: FontWeight.bold)),
                Text('تنفيذ بأسعار الشمال — يُخصم من محفظتك بسعر الصرف',
                    style: TextStyle(
                        fontFamily: 'Cairo',
                        fontSize: 10,
                        color: AppColors.textGray)),
              ],
            ),
          ),
          Switch(
            value: _north,
            activeThumbColor: AppColors.accent,
            onChanged: (v) => setState(() => _north = v),
          ),
        ],
      ),
    );
  }

  /// Inline «الباقات والعروض» — expands to load the entered number's live
  /// offers (Yemen Mobile) and activate them without leaving the screen.
  Widget _offersSection() {
    return _card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          InkWell(
            borderRadius: BorderRadius.circular(10),
            onTap: () => setState(() => _offersExpanded = !_offersExpanded),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                children: [
                  const Icon(Icons.local_offer_rounded,
                      color: AppColors.primary, size: 20),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text('باقات وعروض ${widget.service.nameAr}',
                        style: const TextStyle(
                            fontFamily: 'Cairo',
                            fontWeight: FontWeight.bold,
                            fontSize: 13)),
                  ),
                  Icon(
                    _offersExpanded
                        ? Icons.keyboard_arrow_up_rounded
                        : Icons.keyboard_arrow_down_rounded,
                    color: AppColors.textGray,
                  ),
                ],
              ),
            ),
          ),
          if (_offersExpanded) ...[
            const Divider(height: 16),
            _offersList(),
          ],
        ],
      ),
    );
  }

  Widget _offersList() {
    final num = _numValue();
    if (num.isEmpty) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 8),
        child: Text('أدخل رقم الهاتف أولاً لعرض باقاته',
            style: TextStyle(
                fontFamily: 'Cairo',
                fontSize: 12,
                color: AppColors.textGray)),
      );
    }
    final async = ref.watch(topupOffersProvider(
        (service: widget.service.code, num: num, account: _account)));
    return async.when(
      loading: () => const Padding(
        padding: EdgeInsets.all(20),
        child: Center(
            child: CircularProgressIndicator(
                strokeWidth: 2, color: AppColors.primary)),
      ),
      error: (e, s) => Column(
        children: [
          const Text('تعذر تحميل العروض',
              style: TextStyle(
                  fontFamily: 'Cairo',
                  fontSize: 12,
                  color: AppColors.textGray)),
          TextButton(
            onPressed: () => ref.invalidate(topupOffersProvider(
                (service: widget.service.code, num: num, account: _account))),
            child: const Text('إعادة المحاولة',
                style: TextStyle(fontFamily: 'Cairo', fontSize: 12)),
          ),
        ],
      ),
      data: (data) {
        final offers = TopupOfferParser.extract(data);
        if (offers.isEmpty) {
          return const Padding(
            padding: EdgeInsets.symmetric(vertical: 8),
            child: Text('لا توجد عروض متاحة لهذا الرقم',
                style: TextStyle(
                    fontFamily: 'Cairo',
                    fontSize: 12,
                    color: AppColors.textGray)),
          );
        }
        return Column(
          children: [for (final o in offers) _offerTile(o)],
        );
      },
    );
  }

  Widget _offerTile(Map<String, dynamic> o) {
    final fmt = NumberFormat('#,##0.##', 'ar');
    final price = TopupOfferParser.price(o);
    final id = TopupOfferParser.id(o);
    final key = TopupOfferParser.key(o);
    final canActivate = id != null || key != null;

    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFFF6F7FB),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(TopupOfferParser.title(o),
              style: const TextStyle(
                  fontFamily: 'Cairo',
                  fontSize: 13,
                  fontWeight: FontWeight.bold)),
          for (final e in TopupOfferParser.details(o).take(4))
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(
                '${TopupOfferParser.fieldLabel(e.key)}: ${TopupOfferParser.fieldValue(e.key, e.value)}',
                style: const TextStyle(
                    fontFamily: 'Cairo',
                    fontSize: 11,
                    color: AppColors.textGray),
              ),
            ),
          Row(
            children: [
              if (price != null)
                Container(
                  margin: const EdgeInsets.only(top: 6),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: AppColors.success.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    '${fmt.format(double.tryParse(price) ?? 0)} ر.ي',
                    style: const TextStyle(
                        fontFamily: 'Cairo',
                        fontSize: 12,
                        color: AppColors.success,
                        fontWeight: FontWeight.bold),
                  ),
                ),
              const Spacer(),
              if (canActivate)
                ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.accent,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10)),
                  ),
                  onPressed: _submitting ? null : () => _activateOffer(o, id, key),
                  child: const Text('تفعيل',
                      style: TextStyle(fontFamily: 'Cairo', fontSize: 12)),
                ),
            ],
          ),
        ],
      ),
    );
  }

  /// Yemen Mobile offer activation — method picker (new/renew/remove) with
  /// the provider's «solfa» option for key-type offers.
  Future<void> _activateOffer(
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
            for (final m in [
              ('New', 'تفعيل جديد'),
              ('Renew', 'تجديد'),
              ('Remove', 'إلغاء العرض')
            ])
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

    setState(() => _submitting = true);
    try {
      final order = await ref.read(topupProvider.notifier).activateOffer({
        'service': widget.service.code,
        'num': _numValue(),
        'offer': id ?? key,
        'offer_kind': id != null ? 'id' : 'key',
        'method': method,
        'account': _account,
        if (isKey) 'solfa': solfa ? 'Y' : 'N',
      });
      if (!mounted) return;
      if ('${order['status'] ?? ''}' == 'done') _speakSuccess();
      await _resultSheet(order);
    } catch (e) {
      _toast(e.toString());
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  Widget _card({required Widget child}) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppColors.divider),
      ),
      child: child,
    );
  }

  Widget _balanceCard(AsyncValue<WalletBalanceInfo> balanceAsync, NumberFormat fmt) {
    final balance = balanceAsync.valueOrNull?.balance;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [AppColors.primaryDark, AppColors.primary],
          begin: Alignment.centerRight,
          end: Alignment.centerLeft,
        ),
        borderRadius: BorderRadius.circular(18),
      ),
      child: Row(
        children: [
          const Icon(Icons.account_balance_wallet_rounded,
              color: Colors.white, size: 26),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('رصيدك المتاح',
                    style: TextStyle(
                        fontFamily: 'Cairo', fontSize: 12, color: Colors.white70)),
                Text(
                  balance == null ? '...' : '${fmt.format(balance)} ر.ي',
                  style: const TextStyle(
                      fontFamily: 'Cairo',
                      fontSize: 17,
                      fontWeight: FontWeight.bold,
                      color: Colors.white),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildField(TopupFieldSpec f) {
    switch (f.type) {
      case 'select':
        if (f.options.isEmpty) {
          // No options defined yet (e.g. place list not configured) → free input.
          return TextFormField(
            controller: _ctrl.putIfAbsent(f.key, TextEditingController.new),
            decoration: _inputDeco(f.label),
            validator: (v) =>
                (v ?? '').trim().isEmpty ? '${f.label} مطلوب' : null,
          );
        }
        return DropdownButtonFormField<String>(
          initialValue: _selectValues[f.key],
          decoration: _inputDeco(f.label),
          items: [
            for (final o in f.options)
              DropdownMenuItem(value: o['v'], child: Text(o['l'] ?? '', style: const TextStyle(fontFamily: 'Cairo', fontSize: 14))),
          ],
          onChanged: (v) => setState(() => _selectValues[f.key] = v),
          validator: (v) => (v == null || v.isEmpty) ? 'اختر ${f.label}' : null,
        );
      case 'number':
        return TextFormField(
          controller: _ctrl[f.key],
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          decoration: _inputDeco(f.label, hint: f.len > 0 ? '${f.len} خانات' : null),
          validator: (v) {
            final t = (v ?? '').trim();
            if (t.isEmpty) return '${f.label} مطلوب';
            if (f.len > 0 && t.length != f.len) return '${f.label} يجب أن يكون ${f.len} خانات';
            return null;
          },
        );
      case 'email':
        return TextFormField(
          controller: _ctrl[f.key],
          keyboardType: TextInputType.emailAddress,
          decoration: _inputDeco(f.label, required: false),
        );
      default:
        return TextFormField(
          controller: _ctrl[f.key],
          decoration: _inputDeco(f.label, required: f.key == 'uniqcode' || f.key == 'playerid' || f.key == 'playername' || f.key == 'placeid'),
          validator: (v) {
            final required = f.key == 'uniqcode' || f.key == 'playerid' || f.key == 'placeid';
            if (required && (v ?? '').trim().isEmpty) return '${f.label} مطلوب';
            return null;
          },
        );
    }
  }

  /// Quick-pick chips for services with fixed denomination tables
  /// (MTN / Sabafon bundle amounts from the provider doc).
  Widget _amountChips() {
    return Align(
      alignment: Alignment.centerRight,
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final o in widget.service.amountOptions)
            ActionChip(
              label: Text(o['l'] ?? '',
                  style: const TextStyle(fontFamily: 'Cairo', fontSize: 11)),
              backgroundColor: AppColors.primary.withValues(alpha: 0.07),
              side: const BorderSide(color: AppColors.divider),
              onPressed: () => _amountCtrl.text = o['v'] ?? '',
            ),
        ],
      ),
    );
  }

  Widget _buildAmountField({String? label}) {
    return TextFormField(
      controller: _amountCtrl,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[\d.]'))],
      decoration: _inputDeco(label ?? (_isGame ? 'قيمة البطاقة (ر.ي)' : 'المبلغ (ر.ي)')),
      validator: (v) {
        final t = (v ?? '').trim();
        final n = double.tryParse(t);
        if (n == null || n <= 0) return 'أدخل مبلغاً صحيحاً';
        return null;
      },
    );
  }

  InputDecoration _inputDeco(String label, {String? hint, bool required = true}) {
    return InputDecoration(
      labelText: label + (required ? ' *' : ''),
      hintText: hint,
      labelStyle: const TextStyle(fontFamily: 'Cairo', fontSize: 13),
      hintStyle: const TextStyle(fontFamily: 'Cairo', fontSize: 12, color: AppColors.textLight),
      filled: true,
      fillColor: const Color(0xFFF6F7FB),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide.none,
      ),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
    );
  }

  Widget _feeCard(NumberFormat fmt) {
    return _card(
      child: Column(
        children: [
          _feeRow('المبلغ', _amount, fmt),
          if (_fee > 0) _feeRow('العمولة', _fee, fmt),
          if (_fee > 0) const Divider(height: 18),
          _feeRow('الإجمالي', _total, fmt, bold: true),
        ],
      ),
    );
  }

  Widget _feeRow(String label, double v, NumberFormat fmt, {bool bold = false}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label,
              style: const TextStyle(
                  fontFamily: 'Cairo', fontSize: 13, color: AppColors.textGray)),
          Text('${fmt.format(v)} ر.ي',
              style: TextStyle(
                  fontFamily: 'Cairo',
                  fontSize: 13,
                  fontWeight: bold ? FontWeight.bold : FontWeight.w500,
                  color: bold ? AppColors.primary : AppColors.textDark)),
        ],
      ),
    );
  }

  Widget _secondaryBtn(String label, IconData icon, VoidCallback? onTap, bool loading) {
    return OutlinedButton.icon(
      style: OutlinedButton.styleFrom(
        padding: const EdgeInsets.symmetric(vertical: 12),
        side: const BorderSide(color: AppColors.primary),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
      onPressed: onTap,
      icon: loading
          ? const SizedBox(height: 16, width: 16, child: CircularProgressIndicator(strokeWidth: 2))
          : Icon(icon, size: 20, color: AppColors.primary),
      label: Text(label, style: const TextStyle(fontFamily: 'Cairo', color: AppColors.primary)),
    );
  }

  /// Provider response keys → Arabic labels for the query-result card.
  static const _fieldLabels = {
    'mobile': 'رقم الهاتف',
    'name': 'اسم المشترك',
    'subscriber': 'المشترك',
    'balance': 'الرصيد',
    'availableCredit': 'الرصيد المتاح',
    'mobileType': 'نوع الخط',
    'linetype': 'بيانات الاشتراك',
    'type': 'النوع',
    'baqaamt': 'قيمة الباقة',
    'expdate': 'تاريخ الانتهاء',
    'remain': 'المتبقي',
    'lessamt': 'الرصيد الأدنى',
    'billAmount': 'قيمة الفاتورة',
    'amount': 'المبلغ',
    'due': 'المستحق',
    'period': 'الفترة',
    'place': 'المنطقة',
    'placeName': 'المنطقة',
    'status': 'الحالة',
    // Provider (TaizTel) keys returned for post/adsl/ftth and offers.
    'avblnce': 'رصيد الباقة المتبقي',
    'baga_amount': 'قيمة الباقة',
    'minamtobill': 'أقل مبلغ سداد',
    'speed': 'السرعة',
    'num': 'الرقم',
    'packageid': 'كود الباقة',
    'rasid': 'نوع الرصيد',
    'israsid': 'نوع الشحن',
    'price': 'السعر',
    'net': 'الصافي',
    'charged': 'المخصوم',
    'userid': 'رقم المشترك',
    'sequenceId': 'مرجع المزود',
    'ref_id': 'مرجع المزود',
    'offername': 'اسم العرض',
    'offerkey': 'مفتاح العرض',
    'validity': 'الصلاحية',
    'method': 'طريقة التفعيل',
    'solfa': 'سلفة',
    'units': 'الوحدات',
    'unit_price': 'سعر الوحدة',
    'provider_price': 'تكلفة المزود',
    'gateway': 'البوابة',
  };

  /// Internal keys never shown to the customer — notably `remainAmount`,
  /// which is OUR agent balance at the provider, not the subscriber's.
  static const _hiddenKeys = {
    'transid', 'resultCode', 'resultDesc', 'remainAmount', 'offers',
  };

  /// Localises common provider tokens inside returned values (e.g.
  /// "296.04 Gigabyte(s)" → "296.04 جيجا") so the result card is
  /// fully Arabic even when the provider mixes languages.
  static String _fmtProviderValue(String v) => v
      .replaceAll('Gigabyte(s)', 'جيجا')
      .replaceAll('Megabyte(s)', 'ميجا')
      .replaceAll('Gigabytes', 'جيجا')
      .replaceAll('Megabytes', 'ميجا')
      .replaceAll('Gigabyte', 'جيجا')
      .replaceAll('Megabyte', 'ميجا')
      .replaceAll('success', 'نجاح')
      .replaceAll('prepaid', 'دفع مسبق')
      .replaceAll('postpaid', 'فوترة');

  Widget _queryResultCard() {
    final entries = _queryResult!.entries
        .where((e) =>
            !_hiddenKeys.contains(e.key) &&
            e.value != null &&
            e.value.toString().isNotEmpty)
        .toList();
    if (entries.isEmpty) return const SizedBox.shrink();
    return _card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('نتيجة الاستعلام',
              style: TextStyle(
                  fontFamily: 'Cairo',
                  fontWeight: FontWeight.bold,
                  color: AppColors.primary)),
          const SizedBox(height: 10),
          for (final e in entries.take(12))
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: 110,
                    child: Text(_fieldLabels[e.key] ?? e.key,
                        style: const TextStyle(
                            fontFamily: 'Cairo',
                            fontSize: 12,
                            color: AppColors.textGray)),
                  ),
                  Expanded(
                    child: Text(_fmtProviderValue('${e.value}'),
                        style: const TextStyle(
                            fontFamily: 'Cairo',
                            fontSize: 12,
                            fontWeight: FontWeight.w600)),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
