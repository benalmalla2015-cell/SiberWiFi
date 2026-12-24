import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart' hide TextDirection;
import 'package:qr_flutter/qr_flutter.dart';
import 'package:uuid/uuid.dart';

import '../../core/api/cyber_api.dart';
import '../../core/models/models.dart';
import '../../core/services/app_update_service.dart';
import '../../core/services/cyber_session_service.dart';
import '../../core/services/device_service.dart';
import '../../core/services/subscriber_store.dart';
import '../../core/theme/app_theme.dart';
import '../activity/activity_screen.dart';
import '../onboarding/register_screen.dart';

/// Telecom-style home: the 74 number up top, wallet balance, the active
/// package with remaining GB + expiry, «تفعيل» (device bind + Wi-Fi
/// profile), package activation, and the transaction log.
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with WidgetsBindingObserver {
  final _api = CyberApi();
  final _session = CyberSessionService.instance;

  String? _simNo;
  String? _deviceId;
  String? _fullName;

  SubscriberStatus? _status;
  String _speedTier = '5g';
  bool _speedBusy = false;
  List<CyberPackage>? _packages;
  bool _loading = true;
  String? _error;
  bool _deleting = false;
  int? _subscribingPackage;
  Timer? _retry;
  bool _offline = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _bootstrap();
    _session.start(); // RG-3 silent connect — no login screen
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) AppUpdateService.promptIfNeeded(context);
    });
  }

  @override
  void dispose() {
    _retry?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    _session.stop();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _refresh();
      _session.kick();
    }
  }

  Future<void> _bootstrap() async {
    _simNo = await SubscriberStore.simNo();
    _fullName = await SubscriberStore.fullName();
    _deviceId = await SubscriberStore.deviceId() ?? await DeviceService.deviceId();
    await _refresh();
  }

  Future<void> _refresh({bool silent = false}) async {
    // A session grant may have renumbered the account (self-heal) —
    // always re-read before calling the API.
    _simNo = await SubscriberStore.simNo();
    if (_simNo == null || _deviceId == null) {
      if (mounted) setState(() => _loading = false);
      return;
    }
    _retry?.cancel();
    setState(() {
      if (!silent) _loading = true;
      _error = null;
    });
    try {
      final results = await Future.wait([
        _api.current(simNo: _simNo!, deviceId: _deviceId!),
        _api.packages(),
      ]);
      if (!mounted) return;
      setState(() {
        _status = results[0] as SubscriberStatus;
        _packages = results[1] as List<CyberPackage>;
        _speedTier = _status?.speedTier ?? '5g';
        _loading = false;
        _offline = false;
      });
      unawaited(SubscriberStore.saveSnapshot(
          status: _status, packages: _packages));
      _ensureFcmBound();
    } on CyberApiException catch (e) {
      if (!mounted) return;
      // Offline / server unreachable — fall back to the last snapshot so
      // the number, balance, package and usage bars still render.
      final cachedStatus = await SubscriberStore.cachedStatus();
      final cachedPackages = await SubscriberStore.cachedPackages();
      if (!mounted) return;
      setState(() {
        _status = cachedStatus ?? _status;
        _packages = cachedPackages ?? _packages;
        _speedTier = _status?.speedTier ?? _speedTier;
        _offline = cachedStatus != null;
        _error = cachedStatus == null ? e.message : null;
        _loading = false;
      });
      _retry = Timer(
          const Duration(seconds: 15), () => _refresh(silent: true));
    }
  }

  /// The low-quota push (10% remaining) targets cyber_identities.fcm_token
  /// — bound on «تفعيل», but a first launch can race Firebase token issue
  /// and store null. Re-bind once per app run, best-effort, so the
  /// marketing alerts reach every enrolled phone.
  bool _fcmBound = false;
  Future<void> _ensureFcmBound() async {
    if (_fcmBound || _simNo == null || _deviceId == null) return;
    _fcmBound = true;
    try {
      final token = await DeviceService.fcmToken();
      if (token != null && token.isNotEmpty) {
        await _api.bindDevice(
            simNo: _simNo!, deviceId: _deviceId!, fcmToken: token);
      }
    } catch (_) {}
  }

  Future<void> _subscribe(CyberPackage p) async {
    final confirm = await showModalBottomSheet<bool>(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (ctx) => _PackageConfirmSheet(
        package: p,
        balance: _status?.balance ?? 0,
      ),
    );
    if (confirm != true) return;

    setState(() => _subscribingPackage = p.id);
    try {
      await _api.subscribe(
        simNo: _simNo!,
        deviceId: _deviceId!,
        packageId: p.id,
        idempotencyKey: 'sub-${const Uuid().v4()}',
      );
      _toast('تم تفعيل ${p.nameAr} بنجاح');
      await _refresh();
      _session.kick(); // fresh package — open the internet now
    } on CyberApiException catch (e) {
      _toast(e.message);
    } finally {
      if (mounted) setState(() => _subscribingPackage = null);
    }
  }

  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: RefreshIndicator(
        onRefresh: _refresh,
        child: CustomScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            SliverToBoxAdapter(child: _header()),
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(18, 0, 18, 24),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const SizedBox(height: 18),
                    _sessionBanner(),
                    _loading
                        ? const Padding(
                            padding: EdgeInsets.all(48),
                            child: Center(child: CircularProgressIndicator()),
                          )
                        : _error != null && _status == null
                            ? _errorBox()
                            : Column(children: [
                                if (_error != null) _offlineChip(),
                                _body(),
                              ]),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ---------- header: the CyberNet ID card (telecom style) ----------
  // «رقم سايبر» — branded network-data number (no «شريحة» wording).

  Widget _header() {
    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF141A3C), Color(0xFF232B6B), Color(0xFF1B2360)],
        ),
        borderRadius: BorderRadius.vertical(bottom: Radius.circular(30)),
      ),
      padding: const EdgeInsets.fromLTRB(22, 54, 22, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            const Icon(Icons.wifi_rounded, color: CyberColors.cyan, size: 20),
            const SizedBox(width: 8),
            const Text('CyberNet',
                style: TextStyle(
                    color: Colors.white,
                    fontSize: 15,
                    fontWeight: FontWeight.bold,
                    letterSpacing: 0.5)),
            const SizedBox(width: 8),
            const Text('سايبر نت',
                style: TextStyle(color: Colors.white70, fontSize: 13)),
            const Spacer(),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: CyberColors.accent,
                borderRadius: BorderRadius.circular(8),
              ),
              child: const Text('حساب رقمي',
                  style: TextStyle(
                      color: Colors.white,
                      fontSize: 10.5,
                      fontWeight: FontWeight.bold)),
            ),
          ]),
          const SizedBox(height: 22),
          // the card itself
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                begin: Alignment.topRight,
                end: Alignment.bottomLeft,
                colors: [Color(0xFF2A3494), Color(0xFF1A2050)],
              ),
              borderRadius: BorderRadius.circular(20),
              border:
                  Border.all(color: Colors.white.withValues(alpha: 0.08)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(children: [
                  Container(
                    width: 42,
                    height: 32,
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                          colors: [Color(0xFFE8C468), Color(0xFFC9A13B)]),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: const Icon(Icons.grid_4x4_rounded,
                        color: Color(0xFF7A5E14), size: 20),
                  ),
                  const Spacer(),
                  if (_fullName != null)
                    Flexible(
                      child: Text(_fullName!,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                              color: Colors.white.withValues(alpha: 0.75),
                              fontSize: 12.5)),
                    ),
                ]),
                const SizedBox(height: 20),
                Directionality(
                  textDirection: TextDirection.ltr,
                  child: Text(
                    _simNo == null ? '—' : _spacedSim(_simNo!),
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 27,
                      fontWeight: FontWeight.bold,
                      letterSpacing: 4,
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  'رقم سايبر — CYBERNET ID',
                  style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.55),
                      fontSize: 11.5,
                      letterSpacing: 1.2),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          // QR + copy row — grocery scans this to top-up / activate
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(18),
            ),
            child: Row(children: [
              if (_simNo != null)
                ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: QrImageView(
                    data: 'CYBER:$_simNo',
                    version: QrVersions.auto,
                    size: 88,
                    backgroundColor: Colors.white,
                  ),
                )
              else
                const SizedBox(
                    height: 88,
                    width: 88,
                    child: Center(child: CircularProgressIndicator())),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('اشحن أو فعّل باقتك',
                        style: TextStyle(
                            fontSize: 13.5, fontWeight: FontWeight.bold)),
                    const SizedBox(height: 4),
                    const Text(
                        'اعرض الرمز لنقطة البيع أو امسحه من تطبيق سايبر WiFi',
                        style: TextStyle(
                            fontSize: 11.5, color: CyberColors.textGray)),
                    const SizedBox(height: 10),
                    OutlinedButton.icon(
                      onPressed: _simNo == null ? null : _copySim,
                      icon: const Icon(Icons.copy_rounded, size: 16),
                      label: const Text('نسخ الرقم',
                          style: TextStyle(fontSize: 12.5)),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: CyberColors.primary,
                        padding: const EdgeInsets.symmetric(
                            horizontal: 14, vertical: 8),
                      ),
                    ),
                  ],
                ),
              ),
            ]),
          ),
        ],
      ),
    );
  }

  String _spacedSim(String sim) => sim.split('').join(' ');

  void _copySim() {
    Clipboard.setData(ClipboardData(text: _simNo!));
    _toast('تم نسخ $_simNo');
  }

  // ---------- body ----------

  Widget _body() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 18),
        if (_offline) ...[_offlineBanner(), const SizedBox(height: 14)],
        _balanceCard(),
        const SizedBox(height: 14),
        _subscriptionCard(),
        const SizedBox(height: 14),
        _speedCard(),
        const SizedBox(height: 22),
        // «تفعيل الاتصال التلقائي» hidden for now — the Wi-Fi suggestion
        // flow is already handled silently by the session service.
        _packagesSection(),
        const SizedBox(height: 18),
        _activityLink(),
      ],
    );
  }

  Widget _offlineBanner() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: CyberColors.warning.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: CyberColors.warning.withValues(alpha: 0.4)),
      ),
      child: const Row(children: [
        Icon(Icons.wifi_off_rounded, color: CyberColors.warning, size: 18),
        SizedBox(width: 8),
        Expanded(
          child: Text(
            'بدون اتصال — تُعرض آخر بيانات محفوظة',
            style: TextStyle(
                color: CyberColors.warning,
                fontSize: 12.5,
                fontWeight: FontWeight.w600),
          ),
        ),
      ]),
    );
  }

  // ---------- speed cap (subscriber-chosen → MikroTik queue) ----------

  static const _tiers = [
    ('2g', '2G', 'اقتصادية'),
    ('3g', '3G', 'متوسطة'),
    ('4g', '4G', 'عالية'),
    ('5g', '5G', 'قصوى'),
  ];

  Future<void> _setSpeed(String tier) async {
    if (_speedBusy || tier == _speedTier || _simNo == null) return;
    setState(() {
      _speedBusy = true;
      _speedTier = tier;
    });
    try {
      final ok = await _api.setSpeedTier(
          simNo: _simNo!, deviceId: _deviceId!, tier: tier);
      _toast(ok
          ? 'تم ضبط السرعة — تُطبّق خلال ثوانٍ على الشبكة'
          : 'تعذّر ضبط السرعة حالياً');
      if (!ok) setState(() => _speedTier = _status?.speedTier ?? '5g');
    } catch (_) {
      setState(() => _speedTier = _status?.speedTier ?? '5g');
      _toast('تعذّر ضبط السرعة حالياً');
    } finally {
      if (mounted) setState(() => _speedBusy = false);
    }
  }

  Widget _speedCard() {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: CyberColors.divider),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Row(children: [
          Icon(Icons.speed_rounded, size: 18, color: CyberColors.primary),
          SizedBox(width: 6),
          Text('سرعة الإنترنت',
              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5)),
        ]),
        const SizedBox(height: 4),
        const Text('اختر السرعة المناسبة — كلما خفّت وفّرت باقتك أكثر',
            style: TextStyle(fontSize: 11.5, color: CyberColors.textGray)),
        const SizedBox(height: 10),
        Row(
          children: _tiers.map((t) {
            final (id, label, desc) = t;
            final sel = _speedTier == id;
            return Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 3),
                child: GestureDetector(
                  onTap: () => _setSpeed(id),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 200),
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    decoration: BoxDecoration(
                      gradient: sel
                          ? const LinearGradient(
                              colors: [CyberColors.primary, CyberColors.accent])
                          : null,
                      color: sel ? null : CyberColors.divider.withValues(alpha: 0.35),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                          color: sel ? CyberColors.primary : CyberColors.divider),
                    ),
                    child: Column(children: [
                      Text(label,
                          style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.bold,
                              color: sel ? Colors.white : CyberColors.textDark)),
                      Text(desc,
                          style: TextStyle(
                              fontSize: 9.5,
                              color: sel
                                  ? Colors.white.withValues(alpha: 0.85)
                                  : CyberColors.textGray)),
                    ]),
                  ),
                ),
              ),
            );
          }).toList(),
        ),
      ]),
    );
  }

  // ---------- RG-3 silent-session badge ----------
  // «متصل — باقة نشطة» / «وضع الحديقة — فعّل باقة» with the package
  // consumption counter from /subscriptions/current (already loaded
  // into _status). Driven entirely by CyberSessionService.

  Widget _sessionBanner() {
    return AnimatedBuilder(
      animation: _session,
      builder: (context, _) {
        final st = _session.status;
        final sub = _status?.subscription;
        final remaining = sub?.remainingBytes;

        final (icon, color, title, subtitle) = switch (st.phase) {
          CyberSessionPhase.connected => (
              Icons.wifi_rounded,
              CyberColors.success,
              'أنت على الهواء — استمتع بإنترنتك',
              remaining != null
                  ? 'المتبقي: ${formatBytes(remaining)}'
                  : 'الإنترنت مفتوح لجميع تطبيقاتك',
            ),
          CyberSessionPhase.connecting => (
              Icons.wifi_find_rounded,
              CyberColors.lightBlue,
              'جاري توصيلك بالشبكة…',
              'نفتح لك الإنترنت على هذه الشبكة',
            ),
          CyberSessionPhase.garden => (
              Icons.rocket_launch_outlined,
              CyberColors.accent,
              'انطلق — فعّل باقتك الآن',
              'إنترنت كامل السرعة بانتظارك بضغطة واحدة',
            ),
          CyberSessionPhase.idle => (
              Icons.wifi_off_rounded,
              CyberColors.textGray,
              'خارج تغطية سايبر نت',
              'اقترب من شبكة منضمة وسنوصلك تلقائياً',
            ),
        };

        return Container(
          margin: const EdgeInsets.only(bottom: 14),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.08),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: color.withValues(alpha: 0.35)),
          ),
          child: Row(children: [
            st.phase == CyberSessionPhase.connecting
                ? SizedBox(
                    height: 22, width: 22,
                    child: CircularProgressIndicator(strokeWidth: 2.2, color: color),
                  )
                : Icon(icon, color: color, size: 24),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title,
                      style: TextStyle(
                          color: color,
                          fontSize: 14.5,
                          fontWeight: FontWeight.bold)),
                  Text(subtitle,
                      style: const TextStyle(
                          color: CyberColors.textGray, fontSize: 12)),
                ],
              ),
            ),
          ]),
        );
      },
    );
  }

  Widget _errorBox() {
    return Container(
      margin: const EdgeInsets.only(top: 24),
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: CyberColors.divider),
      ),
      child: Column(children: [
        const Text('جاري محاولة الاتصال تلقائياً…',
            textAlign: TextAlign.center,
            style: TextStyle(fontWeight: FontWeight.bold)),
        const SizedBox(height: 6),
        Text(_error!, textAlign: TextAlign.center),
        const SizedBox(height: 10),
        TextButton(onPressed: _refresh, child: const Text('إعادة المحاولة')),
      ]),
    );
  }

  // Slim non-blocking notice when data exists but refresh failed —
  // the app keeps showing the last known balance/package while the
  // silent 15s retry heals the connection by itself.
  Widget _offlineChip() {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: CyberColors.warning.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(10),
      ),
      child: const Row(children: [
        Icon(Icons.sync, size: 15, color: CyberColors.warning),
        SizedBox(width: 8),
        Expanded(
          child: Text('يُحدّث البيانات تلقائياً — آخر رصيد معروض',
              style: TextStyle(fontSize: 11.5, color: CyberColors.textGray)),
        ),
      ]),
    );
  }

  Widget _balanceCard() {
    final balance = _status?.balance ?? 0;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Row(children: [
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: CyberColors.primary.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(14),
            ),
            child: const Icon(Icons.account_balance_wallet_outlined,
                color: CyberColors.primary),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('رصيد المحفظة',
                  style: TextStyle(color: CyberColors.textGray, fontSize: 12.5)),
              const SizedBox(height: 2),
              Text(
                '${NumberFormat('#,###').format(balance)} ريال',
                style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
              ),
            ]),
          ),
        ]),
      ),
    );
  }

  Widget _subscriptionCard() {
    final sub = _status?.subscription;
    if (sub == null) {
      return Card(
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Row(children: [
            Icon(Icons.cloud_off_outlined, color: CyberColors.textGray.withValues(alpha: 0.7)),
            const SizedBox(width: 12),
            const Expanded(
              child: Text('لا توجد باقة نشطة — فعّل باقة من الأسفل للاتصال',
                  style: TextStyle(color: CyberColors.textGray, fontSize: 13.5)),
            ),
          ]),
        ),
      );
    }
    final pkg = _packages?.where((p) => p.id == sub.packageId).firstOrNull;
    final title = pkg?.nameAr ?? sub.packageName ?? 'الباقة النشطة';
    final remaining = sub.remainingBytes;
    final dateFmt = DateFormat('d/M/y');
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            const Icon(Icons.rocket_launch_outlined, color: CyberColors.accent),
            const SizedBox(width: 8),
            Text(title,
                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
            const SizedBox(width: 8),
            _tierChip(pkg?.rateLimit),
            const Spacer(),
            _statusChip(sub.status),
          ]),
          const SizedBox(height: 16),
          if (remaining != null) ...[
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: LinearProgressIndicator(
                value: 1 - sub.usedFraction,
                minHeight: 9,
                backgroundColor: CyberColors.divider,
                valueColor: const AlwaysStoppedAnimation(CyberColors.cyan),
              ),
            ),
            const SizedBox(height: 8),
            Row(children: [
              Expanded(
                child: Text(
                  'المتبقي: ${formatBytes(remaining)} من ${formatBytes(sub.dataLimitBytes ?? 0)}',
                  style: const TextStyle(
                      fontSize: 12.5, color: CyberColors.textGray),
                ),
              ),
              Text(
                '${(((1 - sub.usedFraction)) * 100).clamp(0, 100).toStringAsFixed(0)}%',
                style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.bold,
                    color: CyberColors.cyan),
              ),
            ]),
          ] else
            const Text('باقة غير محدودة البيانات',
                style: TextStyle(fontSize: 12.5, color: CyberColors.textGray)),
          const SizedBox(height: 10),
          Row(children: [
            const Icon(Icons.event_outlined, size: 16, color: CyberColors.textGray),
            const SizedBox(width: 6),
            Text(
              'تنتهي ${sub.endsAt != null ? dateFmt.format(sub.endsAt!.toLocal()) : '—'}'
              '${sub.daysLeft != null ? '  (متبقي ${sub.daysLeft} يوم)' : ''}',
              style: const TextStyle(fontSize: 12.5, color: CyberColors.textGray),
            ),
          ]),
        ]),
      ),
    );
  }

  // RG-10 marketing tier — maps a package's rate_limit to a friendly
  // speed badge (2G اقتصادية → 5G قصوى).
  (String, Color) _tierFor(String? rateLimit) {
    final raw = (rateLimit ?? '').trim().toLowerCase();
    final m = RegExp(r'^(\d+)\s*(k|m)?$').firstMatch(raw);
    if (m == null) return ('5G قصوى', CyberColors.accent);
    var kbps = int.tryParse(m.group(1)!) ?? 0;
    if (m.group(2) == 'm') kbps *= 1024;
    if (kbps <= 0) return ('5G قصوى', CyberColors.accent);
    if (kbps < 1024) return ('2G اقتصادية', CyberColors.warning);
    if (kbps < 4096) return ('3G متوسطة', CyberColors.lightBlue);
    if (kbps < 16384) return ('4G عالية', CyberColors.success);
    return ('5G قصوى', CyberColors.accent);
  }

  Widget _tierChip(String? rateLimit) {
    final (label, color) = _tierFor(rateLimit);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(label,
          style: TextStyle(
              color: color, fontSize: 10.5, fontWeight: FontWeight.bold)),
    );
  }

  Widget _statusChip(String status) {
    final map = {
      'active': ('نشطة', CyberColors.success),
      'exhausted': ('نفدت البيانات', CyberColors.warning),
      'expired': ('منتهية', CyberColors.accent),
      'cancelled': ('ملغاة', CyberColors.textGray),
    };
    final (label, color) = map[status] ?? (status, CyberColors.textGray);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(label, style: TextStyle(color: color, fontSize: 11.5, fontWeight: FontWeight.bold)),
    );
  }

  Widget _packagesSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Row(children: [
          Text('الباقات',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
          SizedBox(width: 8),
          Expanded(
            child: Text('فعّل باقة من رصيدك',
                style: TextStyle(fontSize: 12, color: CyberColors.textGray)),
          ),
        ]),
        const SizedBox(height: 12),
        if (_packages == null || _packages!.isEmpty)
          const Text('لا باقات متاحة حالياً',
              style: TextStyle(color: CyberColors.textGray, fontSize: 13))
        else
          SizedBox(
            height: 168,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: _packages!.length,
              separatorBuilder: (_, _) => const SizedBox(width: 12),
              itemBuilder: (_, i) => _packageCard(_packages![i]),
            ),
          ),
      ],
    );
  }

  Widget _packageCard(CyberPackage p) {
    final affordable = (_status?.balance ?? 0) >= p.price;
    final busy = _subscribingPackage == p.id;
    return Container(
      width: 168,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: CyberColors.divider),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(p.nameAr,
            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
        const SizedBox(height: 6),
        _tierChip(p.rateLimit),
        const SizedBox(height: 6),
        Text(
          p.dataLimitGb != null
              ? '${formatBytes((p.dataLimitGb! * 1024 * 1024 * 1024).round())} • ${p.durationDays} ${p.durationDays == 1 ? 'يوم' : 'أيام'}'
              : '${p.durationDays} ${p.durationDays == 1 ? 'يوم' : 'أيام'}',
          style: const TextStyle(color: CyberColors.textGray, fontSize: 12),
        ),
        const Spacer(),
        Text('${NumberFormat('#,###').format(p.price)} ريال',
            style: const TextStyle(
                fontSize: 16, fontWeight: FontWeight.bold, color: CyberColors.primary)),
        const SizedBox(height: 8),
        SizedBox(
          width: double.infinity,
          child: ElevatedButton(
            onPressed: busy || !affordable ? null : () => _subscribe(p),
            style: ElevatedButton.styleFrom(
              padding: const EdgeInsets.symmetric(vertical: 9),
              textStyle: const TextStyle(fontSize: 13, fontFamily: kFont),
            ),
            child: busy
                ? const SizedBox(
                    height: 16, width: 16,
                    child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                  )
                : Text(affordable ? 'تفعيل' : 'رصيد غير كافٍ'),
          ),
        ),
      ]),
    );
  }

  Widget _activityLink() {
    return Column(children: [
      const Divider(),
      ListTile(
        onTap: () => Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => const ActivityScreen()),
        ),
        leading: const Icon(Icons.receipt_long_outlined, color: CyberColors.primary),
        title: const Text('سجل المعاملات',
            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
        subtitle: const Text('شحن، اشتراكات، استهلاك', style: TextStyle(fontSize: 12)),
        trailing: const Icon(Icons.chevron_left_rounded),
      ),
      ListTile(
        onTap: _resetEnrollment,
        leading: Icon(Icons.refresh_rounded, color: CyberColors.textGray.withValues(alpha: 0.6)),
        title: Text('إعادة تسجيل رقم سايبر نت',
            style: TextStyle(
                fontSize: 13, color: CyberColors.textGray.withValues(alpha: 0.8))),
      ),
      ListTile(
        onTap: _deleting ? null : _deleteAccount,
        leading: _deleting
            ? const SizedBox(
                height: 20, width: 20,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : const Icon(Icons.delete_forever_outlined, color: CyberColors.accent),
        title: const Text('حذف الحساب نهائياً',
            style: TextStyle(
                fontSize: 13, color: CyberColors.accent, fontWeight: FontWeight.bold)),
        subtitle: const Text('يحذف رقمك وبياناتك من الخادم — لا يمكن التراجع',
            style: TextStyle(fontSize: 11)),
      ),
      const SizedBox(height: 8),
    ]);
  }

  Future<void> _resetEnrollment() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('إعادة التسجيل؟'),
        content: const Text('سيتم مسح بيانات رقم سايبر نت من هذا الجهاز (رقمك يبقى محفوظاً على الخادم).'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('مسح')),
        ],
      ),
    );
    if (ok != true) return;
    await SubscriberStore.clear();
    if (!mounted) return;
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => const RegisterScreen()),
      (_) => false,
    );
  }

  /// Google Play account-deletion requirement: wipes the subscriber's
  /// personal data server-side (documents, binding, certificate) then
  /// clears the local enrollment and returns to registration.
  Future<void> _deleteAccount() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('حذف الحساب نهائياً؟'),
        content: const Text(
          'سيتم حذف رقم سايبر نت الخاص بك وجميع بياناتك (الوثائق، الاشتراكات، الرصيد) من الخادم نهائياً ولا يمكن استرجاعها. هل أنت متأكد؟',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('حذف نهائي', style: TextStyle(color: CyberColors.accent)),
          ),
        ],
      ),
    );
    if (ok != true || _simNo == null || _deviceId == null) return;

    setState(() => _deleting = true);
    try {
      await _api.deleteAccount(simNo: _simNo!, deviceId: _deviceId!);
      await SubscriberStore.clear();
      if (!mounted) return;
      _toast('تم حذف الحساب نهائياً');
      Navigator.of(context).pushAndRemoveUntil(
        MaterialPageRoute(builder: (_) => const RegisterScreen()),
        (_) => false,
      );
    } on CyberApiException catch (e) {
      _toast(e.message);
    } finally {
      if (mounted) setState(() => _deleting = false);
    }
  }
}

class _PackageConfirmSheet extends StatelessWidget {
  const _PackageConfirmSheet({required this.package, required this.balance});
  final CyberPackage package;
  final double balance;

  @override
  Widget build(BuildContext context) {
    final after = balance - package.price;
    return Padding(
      padding: const EdgeInsets.fromLTRB(22, 20, 22, 28),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Text('تفعيل ${package.nameAr}',
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
        const SizedBox(height: 14),
        _row('السعر', '${NumberFormat('#,###').format(package.price)} ريال'),
        _row('البيانات',
            package.dataLimitGb != null
                ? formatBytes((package.dataLimitGb! * 1024 * 1024 * 1024).round())
                : 'غير محدود'),
        _row('المدة', '${package.durationDays} ${package.durationDays == 1 ? 'يوم' : 'أيام'}'),
        const Divider(height: 22),
        _row('رصيدك بعد التفعيل', '${NumberFormat('#,###').format(after)} ريال'),
        const SizedBox(height: 18),
        SizedBox(
          width: double.infinity,
          child: ElevatedButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('تأكيد التفعيل'),
          ),
        ),
      ]),
    );
  }

  Widget _row(String k, String v) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(children: [
        Text(k, style: const TextStyle(color: CyberColors.textGray, fontSize: 13)),
        const Spacer(),
        Text(v, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5)),
      ]),
    );
  }
}
