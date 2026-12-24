import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/app_theme.dart';
import 'cyber_topup_api.dart';
import 'cyber_topup_providers.dart';
import 'sim_qr_scan_screen.dart';
import 'sim_qr_widget.dart';

/// «شحن سايبرنت» — the grocery's flow (session E / RG-6):
///   74XXXXXXX (typed or QR-scanned) → instant name lookup →
///   package preset or free amount → commission preview → confirm →
///   POST /cyber/topup. One idempotency key per operation, kept stable
///   across retries of the SAME operation so a flaky network never
///   charges twice.
class CyberTopupScreen extends ConsumerStatefulWidget {
  const CyberTopupScreen({super.key});

  @override
  ConsumerState<CyberTopupScreen> createState() => _CyberTopupScreenState();
}

class _CyberTopupScreenState extends ConsumerState<CyberTopupScreen> {
  final _sim = TextEditingController();
  final _amount = TextEditingController();

  Timer? _debounce;
  bool _lookingUp = false;
  bool _submitting = false;
  Map<String, dynamic>? _subscriber;
  String? _error;
  Map<String, dynamic>? _lastResult;
  int? _selectedPackageId;

  /// Flow mode — «باقة» activates the chosen package directly (amount
  /// locked to its price); «رصيد» is a free-amount wallet topup.
  String _mode = 'package';

  /// One key per operation; survives retries, rotates on success.
  String? _idemKey;

  static const _statusLabels = {
    'active': 'نشط',
    'pending': 'قيد المراجعة',
    'approved': 'معتمد',
    'suspended': 'موقوف',
    'banned': 'محظور',
    'rejected': 'مرفوض',
  };

  @override
  void dispose() {
    _debounce?.cancel();
    _sim.dispose();
    _amount.dispose();
    super.dispose();
  }

  String _newKey() =>
      'cust-${DateTime.now().microsecondsSinceEpoch}-${Random().nextInt(1 << 20)}';

  String _fmt(num? v) {
    if (v == null) return '—';
    final d = v.toDouble();
    return d == d.roundToDouble()
        ? d.toStringAsFixed(0)
        : d.toStringAsFixed(2);
  }

  String _currency(Map<String, dynamic>? result) {
    final c = result?['currency']?.toString() ?? '';
    return c == 'YER' ? 'ر.ي' : (c.isEmpty ? 'ر.ي' : c);
  }

  void _onSimChanged(String value) {
    _debounce?.cancel();
    if (_subscriber != null || _lastResult != null || _error != null) {
      setState(() {
        _subscriber = null;
        _lastResult = null;
        _idemKey = null;
        _error = null;
      });
    }
    final sim = value.trim();
    if (CyberSimQr.simRegex.hasMatch(sim)) {
      _debounce = Timer(const Duration(milliseconds: 450), _lookup);
    } else if (value.length == CyberSimQr.simLength) {
      setState(() {
        _error =
            'رقم سايبر نت يبدأ بـ ${CyberSimQr.simPrefix} ويتكوّن من 9 أرقام';
      });
    }
  }

  Future<void> _scan() async {
    final sim = await Navigator.of(context).push<String>(
      MaterialPageRoute(builder: (_) => const SimQrScanScreen()),
    );
    if (sim != null && mounted) {
      setState(() {
        _sim.text = sim;
        _subscriber = null;
        _lastResult = null;
        _idemKey = null;
        _error = null;
      });
      await _lookup();
    }
  }

  Future<void> _lookup() async {
    final sim = _sim.text.trim();
    if (!CyberSimQr.simRegex.hasMatch(sim)) {
      setState(() {
        _error =
            'أدخل رقم سايبر نت صحيحاً: ${CyberSimQr.simPrefix}XXXXX (9 أرقام)';
        _subscriber = null;
      });
      return;
    }
    setState(() {
      _lookingUp = true;
      _error = null;
      _subscriber = null;
      _lastResult = null;
    });
    try {
      final sub = await ref.read(cyberTopupApiProvider).lookupSubscriber(sim);
      if (!mounted) return;
      setState(() => _subscriber = sub);
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = cyberErrorMessage(e));
    } finally {
      if (mounted) setState(() => _lookingUp = false);
    }
  }

  double? get _amountValue {
    final v = double.tryParse(_amount.text.trim());
    return v != null && v >= 1 ? v : null;
  }

  double? get _commissionValue {
    final amount = _amountValue;
    if (amount == null) return null;
    final pct = (ref.read(cyberAgentProfileProvider).valueOrNull?[
                'commission_percent'] as num?)
            ?.toDouble() ??
        0;
    return amount * pct / 100;
  }

  void _selectPackage(Map<String, dynamic> pkg) {
    setState(() {
      _selectedPackageId = (pkg['id'] as num?)?.toInt();
      _amount.text = _fmt(pkg['price'] as num?);
      _lastResult = null;
    });
  }

  Map<String, dynamic>? get _selectedPackage {
    final id = _selectedPackageId;
    if (id == null) return null;
    return ref
        .read(cyberPackagesProvider)
        .valueOrNull
        ?.where((p) => (p['id'] as num?)?.toInt() == id)
        .firstOrNull;
  }

  Future<void> _submit() async {
    final sub = _subscriber;
    if (sub == null) {
      setState(() => _error = 'تحقق من رقم سايبر نت أولاً');
      return;
    }
    final pkg = _mode == 'package' ? _selectedPackage : null;
    if (_mode == 'package' && pkg == null) {
      setState(() => _error = 'اختر باقة أولاً لتفعيلها');
      return;
    }
    // In package mode the charge IS the package price — locked, never
    // whatever happens to be in the amount field.
    final amount = pkg != null
        ? (pkg['price'] as num?)?.toDouble()
        : _amountValue;
    if (amount == null || amount < 1) {
      setState(() => _error = _mode == 'package'
          ? 'تعذّر قراءة سعر الباقة'
          : 'أدخل مبلغاً صحيحاً (1 ريال فأكثر)');
      return;
    }
    final commission = amount * (((ref.read(cyberAgentProfileProvider)
                .valueOrNull?['commission_percent'] as num?)
            ?.toDouble() ??
        0) / 100);

    final confirmed = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => _ConfirmSheet(
        name: sub['full_name']?.toString() ?? '',
        simNo: sub['sim_no']?.toString() ?? '',
        packageName:
            pkg?['name_ar']?.toString() ?? pkg?['name']?.toString(),
        amount: _fmt(amount),
        commission:
            commission > 0 ? '${_fmt(commission)} ر.ي' : null,
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() {
      _submitting = true;
      _error = null;
    });
    try {
      // Same key across retries of this operation — the server treats
      // a repeated key as the same charge, never a second one.
      _idemKey ??= _newKey();
      final result = await ref.read(cyberTopupApiProvider).topup(
            simNo: _sim.text.trim(),
            amount: amount,
            idempotencyKey: _idemKey!,
            packageId: pkg != null ? _selectedPackageId : null,
          );
      if (!mounted) return;
      setState(() {
        _lastResult = result;
        // Operation confirmed — rotate the key so the NEXT operation
        // isn't swallowed by the dedup check (this was silently
        // blocking «تفعيل الباقة» after a successful topup).
        _idemKey = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = cyberErrorMessage(e));
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  /// Balance + live-package line under the subscriber name — answers
  /// «مفعل أو غير مفعل؟ وكم رصيده؟» at a glance before charging.
  String _subscriberState(Map<String, dynamic> sub) {
    final bal = _fmt(sub['wallet_balance'] as num?);
    final pkg = sub['active_package'];
    if (pkg is Map) {
      final name = pkg['name_ar']?.toString() ?? pkg['name']?.toString() ?? 'باقة';
      final ends = pkg['ends_at']?.toString();
      final endsShort = (ends != null && ends.length >= 10) ? ends.substring(0, 10) : ends;
      return 'الرصيد: $bal ر.ي · مفعل: $name حتى $endsShort';
    }
    return 'الرصيد: $bal ر.ي · لا توجد باقة مفعلة';
  }

  void _newOperation() {
    setState(() {
      _sim.clear();
      _amount.clear();
      _subscriber = null;
      _lastResult = null;
      _error = null;
      _idemKey = null;
      _selectedPackageId = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final sub = _subscriber;
    final result = _lastResult;
    final packages = ref.watch(cyberPackagesProvider);
    final profile = ref.watch(cyberAgentProfileProvider);
    final commission = _commissionValue;
    final pct = (profile.valueOrNull?['commission_percent'] as num?)
        ?.toDouble();

    return Scaffold(
      backgroundColor: AppColors.inputBg,
      appBar: AppBar(
        title: const Text('شحن وسداد باقات سايبر نت',
            style: TextStyle(fontSize: 16)),
        actions: [
          IconButton(
            tooltip: 'توليد QR لشريحة (اختبار)',
            icon: const Icon(Icons.qr_code_2_rounded, color: AppColors.primary),
            onPressed: () => SimQrGeneratorSheet.show(
              context,
              initialSim: _sim.text.trim(),
            ),
          ),
        ],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const _CyberTopupHero(),
            const SizedBox(height: 14),

            // ── Step 1: SIM number + QR ──────────────────────
            _StepCard(
              step: '١',
              title: 'رقم سايبر نت',
              subtitle: 'اكتبه أو امسح QR المشترك',
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: TextField(
                      controller: _sim,
                      keyboardType: TextInputType.number,
                      textDirection: TextDirection.ltr,
                      maxLength: CyberSimQr.simLength,
                      inputFormatters: [
                        FilteringTextInputFormatter.digitsOnly,
                        LengthLimitingTextInputFormatter(CyberSimQr.simLength),
                      ],
                      decoration: InputDecoration(
                        labelText: 'رقم سايبر نت',
                        hintText: '${CyberSimQr.simPrefix}XXXXX',
                        counterText: '',
                        prefixIcon: const Icon(Icons.sim_card_outlined),
                        suffixIcon: _lookingUp
                            ? const Padding(
                                padding: EdgeInsets.all(12),
                                child: SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                ),
                              )
                            : null,
                      ),
                      onChanged: _onSimChanged,
                      onSubmitted: (_) => _lookup(),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: _ScanButton(onTap: _scan),
                  ),
                ],
              ),
            ),

            // ── Step 2: identity confirmation ────────────────
            if (sub != null) ...[
              const SizedBox(height: 4),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: AppColors.success.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: AppColors.success.withValues(alpha: 0.35),
                  ),
                ),
                child: Row(
                  children: [
                    const Icon(
                      Icons.verified_user_rounded,
                      color: AppColors.success,
                      size: 30,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            sub['full_name']?.toString() ?? '',
                            style: const TextStyle(
                              fontFamily: 'Cairo',
                              fontWeight: FontWeight.bold,
                              fontSize: 15,
                              color: AppColors.textDark,
                            ),
                          ),
                          Text(
                            'الحالة: ${_statusLabels[sub['status']] ?? sub['status'] ?? '—'}'
                            ' · ${sub['sim_no']}',
                            style: const TextStyle(
                              fontFamily: 'Cairo',
                              color: AppColors.textGray,
                              fontSize: 12,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            _subscriberState(sub),
                            style: const TextStyle(
                              fontFamily: 'Cairo',
                              color: AppColors.primary,
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),

              // ── Step 3: package preset / free amount ───────
              _StepCard(
                step: '٢',
                title: 'التفعيل أو الشحن',
                subtitle: 'فعّل باقة مباشرة أو اشحن رصيداً بأي مبلغ',
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _ModeToggle(
                      mode: _mode,
                      onChanged: (m) => setState(() {
                        _mode = m;
                        _error = null;
                        _lastResult = null;
                        if (m == 'topup') _selectedPackageId = null;
                      }),
                    ),
                    const SizedBox(height: 12),
                    if (_mode == 'package')
              packages.when(
                loading: () => const Padding(
                  padding: EdgeInsets.symmetric(vertical: 8),
                  child: LinearProgressIndicator(minHeight: 2),
                ),
                error: (_, __) => const Text(
                  'تعذر تحميل الباقات — أدخل المبلغ يدوياً',
                  style: TextStyle(
                    fontFamily: 'Cairo',
                    fontSize: 12,
                    color: AppColors.textGray,
                  ),
                ),
                data: (list) => Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: list.map((pkg) {
                    final selected =
                        _selectedPackageId == (pkg['id'] as num?)?.toInt();
                    return ChoiceChip(
                      selected: selected,
                      onSelected: (_) => _selectPackage(pkg),
                      label: Text(
                        '${pkg['name_ar'] ?? pkg['name']} · ${_fmt(pkg['price'] as num?)} ر.ي',
                        style: TextStyle(
                          fontFamily: 'Cairo',
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: selected ? Colors.white : AppColors.textDark,
                        ),
                      ),
                      selectedColor: AppColors.primary,
                      backgroundColor: const Color(0xFFF1F4F9),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                      side: BorderSide(
                        color: selected ? AppColors.primary : AppColors.divider,
                      ),
                    );
                  }).toList(),
                ),
              ),
              if (_selectedPackage case final pkg?)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: _PackagePanel(
                    name: pkg['name_ar']?.toString() ??
                        pkg['name']?.toString() ??
                        '',
                    price: _fmt(pkg['price'] as num?),
                    hint: _packageHint(pkg),
                  ),
                )
            else ...[
              TextField(
                controller: _amount,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                textDirection: TextDirection.ltr,
                inputFormatters: [
                  FilteringTextInputFormatter.allow(RegExp(r'[0-9.]')),
                ],
                decoration: const InputDecoration(
                  labelText: 'مبلغ الشحن (ريال)',
                  hintText: 'أي مبلغ — يوصل رصيداً للمشترك',
                  prefixIcon: Icon(Icons.payments_outlined),
                ),
                onChanged: (_) {
                  if (_lastResult != null || _error != null) {
                    setState(() {
                      _lastResult = null;
                      _error = null;
                    });
                  } else {
                    setState(() {});
                  }
                },
              ),
              const SizedBox(height: 8),
              const Text(
                'يُضاف المبلغ لمحفظة المشترك فوراً — ويفعّل باقته من تطبيقه.',
                style: TextStyle(
                  fontFamily: 'Cairo',
                  fontSize: 12,
                  color: AppColors.textGray,
                ),
              ),
            ],

              // ── Commission preview ─────────────────────────
              if (commission != null && commission > 0) ...[
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.primary.withValues(alpha: 0.06),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: AppColors.primary.withValues(alpha: 0.2),
                    ),
                  ),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.percent_rounded,
                        color: AppColors.primary,
                        size: 20,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'ستكسب ${_fmt(commission)} ر.ي عمولة'
                          '${pct != null ? ' (${_fmt(pct)}%)' : ''}',
                          style: const TextStyle(
                            fontFamily: 'Cairo',
                            fontWeight: FontWeight.bold,
                            fontSize: 13,
                            color: AppColors.primary,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
                  ],
                ),
              ),
              const SizedBox(height: 16),
              _GradientCta(
                submitting: _submitting,
                withPackage: _mode == 'package',
                onTap: _submit,
              ),
            ],

            // ── Errors ───────────────────────────────────────
            if (_error != null) ...[
              const SizedBox(height: 14),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppColors.error.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: AppColors.error.withValues(alpha: 0.3),
                  ),
                ),
                child: Row(
                  children: [
                    const Icon(
                      Icons.error_outline_rounded,
                      color: AppColors.error,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        _error!,
                        style: const TextStyle(
                          fontFamily: 'Cairo',
                          color: AppColors.error,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],

            // ── Result ───────────────────────────────────────
            if (result != null) ...[
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: AppColors.success, width: 1.5),
                  boxShadow: const [
                    BoxShadow(
                      color: AppColors.cardShadow,
                      blurRadius: 10,
                      offset: Offset(0, 4),
                    ),
                  ],
                ),
                child: Column(
                  children: [
                    const Icon(
                      Icons.check_circle_rounded,
                      color: AppColors.success,
                      size: 44,
                    ),
                    const SizedBox(height: 8),
                    Text(
                      result['duplicate'] == true
                          ? 'العملية مؤكدة مسبقاً'
                          : 'تم الشحن بنجاح',
                      style: const TextStyle(
                        fontFamily: 'Cairo',
                        fontSize: 17,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 10),
                    _Row('رقم العملية', '#${result['topup_id']}'),
                    _Row('المشترك', result['sim_no']?.toString() ?? ''),
                    _Row(
                      'المبلغ',
                      '${_fmt(result['amount'] as num?)} ${_currency(result)}',
                    ),
                    _Row(
                      'رصيد المشترك الجديد',
                      '${_fmt(result['balance'] as num?)} ${_currency(result)}',
                    ),
                    if (result['activated'] == true)
                      _Row(
                        'الباقة',
                        'تفعلت حتى ${_shortDate(result['subscription']?['ends_at'])}',
                      )
                    else if (result['activation_error'] != null)
                      _Row('التفعيل', 'شُحن الرصيد — فعّل الباقة من تطبيقه'),
                    if (commission != null && commission > 0 &&
                        result['duplicate'] != true)
                      _Row('عمولتك', '${_fmt(commission)} ر.ي'),
                    const SizedBox(height: 12),
                    OutlinedButton.icon(
                      onPressed: _newOperation,
                      icon: const Icon(Icons.refresh_rounded),
                      label: const Text('عملية جديدة'),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  String? _shortDate(dynamic iso) {
    final s = iso?.toString();
    return (s != null && s.length >= 10) ? s.substring(0, 10) : s;
  }

  String _packageHint(Map<String, dynamic> pkg) {
    final gb = (pkg['data_limit_gb'] as num?)?.toDouble();
    final days = (pkg['duration_days'] as num?)?.toInt();
    final data = gb == null
        ? 'بيانات مفتوحة'
        : (gb < 1 ? '${(gb * 1000).round()} م.ب' : '${_fmt(gb)} ج.ب');
    final dur = days == null
        ? ''
        : (days == 1 ? 'لمدة يوم' : 'لمدة $days يوم');
    return [data, dur].where((s) => s.isNotEmpty).join(' · ');
  }
}

/// Dark cyber-gradient hero — sells the flow before the form.
class _CyberTopupHero extends StatelessWidget {
  const _CyberTopupHero();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 18),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topRight,
          end: Alignment.bottomLeft,
          colors: [Color(0xFF10162F), Color(0xFF2A1B5E)],
        ),
        borderRadius: BorderRadius.circular(20),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF7C5CFF).withValues(alpha: 0.30),
            blurRadius: 18,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(9),
                decoration: BoxDecoration(
                  color: const Color(0xFF7C5CFF).withValues(alpha: 0.22),
                  shape: BoxShape.circle,
                ),
                child: const Icon(Icons.bolt_rounded,
                    color: Color(0xFFB9A5FF), size: 20),
              ),
              const SizedBox(width: 10),
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'شحن وسداد باقات سايبر نت',
                      style: TextStyle(
                        fontFamily: 'Cairo',
                        color: Colors.white,
                        fontSize: 15,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    SizedBox(height: 2),
                    Text(
                      'اشحن رصيداً أو فعّل باقة — تصل المشترك فوراً',
                      style: TextStyle(
                        fontFamily: 'Cairo',
                        color: Colors.white70,
                        fontSize: 11.5,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          const Row(
            children: [
              _HeroChip(icon: Icons.flash_on_rounded, text: 'تفعيل فوري'),
              SizedBox(width: 8),
              _HeroChip(icon: Icons.percent_rounded, text: 'عمولة لكل عملية'),
              SizedBox(width: 8),
              _HeroChip(icon: Icons.verified_user_outlined, text: 'تأكيد الاسم قبل الشحن'),
            ],
          ),
        ],
      ),
    );
  }
}

class _HeroChip extends StatelessWidget {
  final IconData icon;
  final String text;
  const _HeroChip({required this.icon, required this.text});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: Colors.white.withValues(alpha: 0.20)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, color: const Color(0xFFB9A5FF), size: 12),
          const SizedBox(width: 4),
          Text(text,
              style: const TextStyle(
                  fontFamily: 'Cairo', color: Colors.white, fontSize: 9.5)),
        ],
      ),
    );
  }
}

/// Numbered white step card — the wizard feel: step badge + title +
/// subtitle header above whatever the step needs.
class _StepCard extends StatelessWidget {
  final String step;
  final String title;
  final String subtitle;
  final Widget child;

  const _StepCard({
    required this.step,
    required this.title,
    required this.subtitle,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.divider),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.04),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 24,
                height: 24,
                alignment: Alignment.center,
                decoration: const BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: LinearGradient(
                    colors: [Color(0xFF7C5CFF), Color(0xFF4A2FBF)],
                  ),
                ),
                child: Text(step,
                    style: const TextStyle(
                        color: Colors.white,
                        fontSize: 12,
                        fontWeight: FontWeight.bold)),
              ),
              const SizedBox(width: 8),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title,
                      style: const TextStyle(
                          fontFamily: 'Cairo',
                          fontSize: 13.5,
                          fontWeight: FontWeight.bold)),
                  Text(subtitle,
                      style: const TextStyle(
                          fontFamily: 'Cairo',
                          fontSize: 10.5,
                          color: AppColors.textGray)),
                ],
              ),
            ],
          ),
          const SizedBox(height: 12),
          child,
        ],
      ),
    );
  }
}

/// Gradient QR scan button — primary action next to the SIM field.
class _ScanButton extends StatelessWidget {
  final VoidCallback onTap;
  const _ScanButton({required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFF7C5CFF), Color(0xFF4A2FBF)],
        ),
        borderRadius: BorderRadius.circular(14),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF7C5CFF).withValues(alpha: 0.40),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: onTap,
          child: const Padding(
            padding: EdgeInsets.all(13),
            child: Icon(Icons.qr_code_scanner_rounded,
                color: Colors.white, size: 22),
          ),
        ),
      ),
    );
  }
}

/// Full-width gradient CTA — label switches شحن رصيد ↔ شحن وتفعيل باقة.
class _GradientCta extends StatelessWidget {
  final bool submitting;
  final bool withPackage;
  final VoidCallback onTap;

  const _GradientCta({
    required this.submitting,
    required this.withPackage,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Opacity(
      opacity: submitting ? 0.7 : 1,
      child: Container(
        width: double.infinity,
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            colors: [Color(0xFF7C5CFF), Color(0xFF4A2FBF)],
          ),
          borderRadius: BorderRadius.circular(16),
          boxShadow: [
            BoxShadow(
              color: const Color(0xFF7C5CFF).withValues(alpha: 0.45),
              blurRadius: 18,
              offset: const Offset(0, 6),
            ),
          ],
        ),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: submitting ? null : onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 15),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  if (submitting)
                    const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                          strokeWidth: 2, color: Colors.white),
                    )
                  else
                    const Icon(Icons.bolt_rounded,
                        color: Colors.white, size: 20),
                  const SizedBox(width: 8),
                  Text(
                    submitting
                        ? 'جارٍ التنفيذ…'
                        : withPackage
                            ? 'تفعيل الباقة الآن'
                            : 'شحن الرصيد',
                    style: const TextStyle(
                      fontFamily: 'Cairo',
                      color: Colors.white,
                      fontSize: 14.5,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Segmented toggle — «تفعيل باقة» (direct activation) vs «شحن رصيد»
/// (free amount). Makes the two operations visually distinct so a
/// package tap can never be mistaken for a balance topup.
class _ModeToggle extends StatelessWidget {
  final String mode;
  final ValueChanged<String> onChanged;
  const _ModeToggle({required this.mode, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    Widget seg(String key, IconData icon, String label) {
      final sel = mode == key;
      return Expanded(
        child: GestureDetector(
          onTap: () => onChanged(key),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            padding: const EdgeInsets.symmetric(vertical: 11),
            decoration: BoxDecoration(
              gradient: sel
                  ? const LinearGradient(
                      colors: [Color(0xFF7C5CFF), Color(0xFF4A2FBF)])
                  : null,
              color: sel ? null : const Color(0xFFF1F4F9),
              borderRadius: BorderRadius.circular(12),
              boxShadow: sel
                  ? [
                      BoxShadow(
                        color: const Color(0xFF7C5CFF)
                            .withValues(alpha: 0.35),
                        blurRadius: 10,
                        offset: const Offset(0, 3),
                      ),
                    ]
                  : null,
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(icon,
                    size: 16,
                    color: sel ? Colors.white : AppColors.textGray),
                const SizedBox(width: 6),
                Text(
                  label,
                  style: TextStyle(
                    fontFamily: 'Cairo',
                    fontSize: 12.5,
                    fontWeight: FontWeight.bold,
                    color: sel ? Colors.white : AppColors.textGray,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Row(
      children: [
        seg('package', Icons.bolt_rounded, 'تفعيل باقة'),
        const SizedBox(width: 8),
        seg('topup', Icons.account_balance_wallet_outlined, 'شحن رصيد'),
      ],
    );
  }
}

/// Confirmed package choice — name, specs and the locked price shown
/// as «سيُفعّل فوراً» so the agent knows it's an activation, not
/// a balance topup.
class _PackagePanel extends StatelessWidget {
  final String name;
  final String price;
  final String hint;
  const _PackagePanel(
      {required this.name, required this.price, required this.hint});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [
            const Color(0xFF7C5CFF).withValues(alpha: 0.10),
            const Color(0xFF7C5CFF).withValues(alpha: 0.04),
          ],
        ),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
            color: const Color(0xFF7C5CFF).withValues(alpha: 0.35)),
      ),
      child: Row(
        children: [
          const Icon(Icons.bolt_rounded,
              color: Color(0xFF7C5CFF), size: 26),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(name,
                    style: const TextStyle(
                        fontFamily: 'Cairo',
                        fontWeight: FontWeight.bold,
                        fontSize: 14)),
                if (hint.isNotEmpty)
                  Text(hint,
                      style: const TextStyle(
                          fontFamily: 'Cairo',
                          fontSize: 11.5,
                          color: AppColors.textGray)),
                const Text('تُفعّل مباشرة بعد التأكيد',
                    style: TextStyle(
                        fontFamily: 'Cairo',
                        fontSize: 11,
                        color: Color(0xFF7C5CFF),
                        fontWeight: FontWeight.w600)),
              ],
            ),
          ),
          Text('$price ر.ي',
              style: const TextStyle(
                  fontFamily: 'Cairo',
                  fontWeight: FontWeight.bold,
                  fontSize: 17,
                  color: Color(0xFF4A2FBF))),
        ],
      ),
    );
  }
}

/// Bottom-sheet confirmation — dark cyber header + detail rows +
/// gradient CTA. Replaces the plain AlertDialog.
class _ConfirmSheet extends StatelessWidget {
  final String name;
  final String simNo;
  final String? packageName;
  final String amount;
  final String? commission;

  const _ConfirmSheet({
    required this.name,
    required this.simNo,
    required this.packageName,
    required this.amount,
    required this.commission,
  });

  @override
  Widget build(BuildContext context) {
    final isPackage = packageName != null;
    return Container(
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: Colors.black12,
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
              const SizedBox(height: 14),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: const BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: LinearGradient(
                    colors: [Color(0xFF7C5CFF), Color(0xFF4A2FBF)],
                  ),
                ),
                child: Icon(
                  isPackage
                      ? Icons.bolt_rounded
                      : Icons.account_balance_wallet_outlined,
                  color: Colors.white,
                  size: 26,
                ),
              ),
              const SizedBox(height: 10),
              Text(
                isPackage ? 'تأكيد تفعيل الباقة' : 'تأكيد شحن الرصيد',
                style: const TextStyle(
                    fontFamily: 'Cairo',
                    fontSize: 16,
                    fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 4),
              Text(name,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                      fontFamily: 'Cairo',
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: Color(0xFF4A2FBF))),
              const SizedBox(height: 14),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                decoration: BoxDecoration(
                  color: const Color(0xFFF8F9FC),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: AppColors.divider),
                ),
                child: Column(
                  children: [
                    _Row('رقم سايبر نت', simNo),
                    if (isPackage) _Row('الباقة', packageName!),
                    _Row('المبلغ', '$amount ر.ي'),
                    if (commission != null) _Row('عمولتك', commission!),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => Navigator.pop(context, false),
                      style: OutlinedButton.styleFrom(
                        padding:
                            const EdgeInsets.symmetric(vertical: 13),
                        side: BorderSide(
                            color: AppColors.divider, width: 1.4),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14)),
                      ),
                      child: const Text('إلغاء',
                          style: TextStyle(
                              fontFamily: 'Cairo',
                              color: AppColors.textGray,
                              fontWeight: FontWeight.bold)),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    flex: 2,
                    child: Container(
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(
                          colors: [Color(0xFF7C5CFF), Color(0xFF4A2FBF)],
                        ),
                        borderRadius: BorderRadius.circular(14),
                        boxShadow: [
                          BoxShadow(
                            color: const Color(0xFF7C5CFF)
                                .withValues(alpha: 0.40),
                            blurRadius: 14,
                            offset: const Offset(0, 5),
                          ),
                        ],
                      ),
                      child: Material(
                        color: Colors.transparent,
                        child: InkWell(
                          borderRadius: BorderRadius.circular(14),
                          onTap: () => Navigator.pop(context, true),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                                vertical: 13),
                            child: Row(
                              mainAxisAlignment:
                                  MainAxisAlignment.center,
                              children: [
                                const Icon(Icons.check_circle_outline,
                                    color: Colors.white, size: 18),
                                const SizedBox(width: 6),
                                Text(
                                  isPackage
                                      ? 'تفعيل الآن'
                                      : 'شحن الآن',
                                  style: const TextStyle(
                                    fontFamily: 'Cairo',
                                    color: Colors.white,
                                    fontSize: 14,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

}

class _Row extends StatelessWidget {
  final String label;
  final String value;
  const _Row(this.label, this.value);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            label,
            style: const TextStyle(
              fontFamily: 'Cairo',
              color: AppColors.textGray,
              fontSize: 13,
            ),
          ),
          const SizedBox(width: 12),
          Flexible(
            child: Text(
              value,
              style: const TextStyle(
                fontFamily: 'Cairo',
                fontWeight: FontWeight.bold,
                fontSize: 14,
              ),
              textAlign: TextAlign.end,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }
}
