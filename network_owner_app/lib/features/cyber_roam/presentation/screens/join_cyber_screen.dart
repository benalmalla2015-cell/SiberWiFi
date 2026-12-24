import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../mikrotik/data/router_model.dart';
import '../../../mikrotik/data/router_os_service.dart';
import '../../../mikrotik/presentation/providers/mikrotik_provider.dart';
import '../../data/cyber_join_service.dart';
import '../../data/cyber_join_state.dart';
import '../providers/cyber_providers.dart';
import 'earnings_screen.dart';

class JoinCyberScreen extends ConsumerStatefulWidget {
  final String networkKey;
  final String networkName;

  const JoinCyberScreen({
    super.key,
    required this.networkKey,
    required this.networkName,
  });

  @override
  ConsumerState<JoinCyberScreen> createState() => _JoinCyberScreenState();
}

class _JoinCyberScreenState extends ConsumerState<JoinCyberScreen> {
  late final TextEditingController _nameCtrl;
  MikrotikRouterConfig? _router;
  List<String> _lanIfaces = const [];
  String? _lanIface;
  String? _routerIdentity;
  bool _probing = false;
  bool _joining = false;
  CyberJoinState? _joined;
  final List<_Step> _steps = [];

  @override
  void initState() {
    super.initState();
    _nameCtrl = TextEditingController(text: widget.networkName);
    CyberJoinStore.load(widget.networkKey)
        .then((s) => mounted ? setState(() => _joined = s) : null);
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    super.dispose();
  }

  String _nasIdentifier() {
    final base = (_routerIdentity ?? _router?.name ?? 'net')
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9]+'), '-')
        .replaceAll(RegExp(r'^-+|-+$'), '');
    return 'cyber-${base.isEmpty ? 'net' : base}';
  }

  Future<void> _probe() async {
    final router = _router;
    if (router == null || _probing) return;
    setState(() {
      _probing = true;
      _lanIfaces = const [];
      _lanIface = null;
    });
    try {
      final svc = await RouterOsService.connect(router);
      String identity = '';
      List<String> ifaces;
      try {
        identity = await svc.identity();
      } finally {
        svc.close();
      }
      ifaces = await CyberJoinService.detectLanInterfaces(router);
      if (!mounted) return;
      setState(() {
        _routerIdentity = identity;
        _lanIfaces = ifaces;
        _lanIface = ifaces.isNotEmpty ? ifaces.first : null;
      });
      _toast(ifaces.isEmpty
          ? 'اتصل بالراوتر لكن لم يُعثر على واجهات LAN'
          : 'الراوتر «$identity» — وُجد ${ifaces.length} واجهة');
    } catch (e) {
      _toast('فشل الاتصال بالراوتر: $e', error: true);
    } finally {
      if (mounted) setState(() => _probing = false);
    }
  }

  void _step(String text, {bool done = false, bool fail = false}) {
    if (!mounted) return;
    setState(() {
      if (_steps.isNotEmpty && !done && !fail) {
        _steps[_steps.length - 1].done = true;
      }
      _steps.add(_Step(text, done: done, fail: fail));
    });
  }

  Future<void> _runJoin() async {
    final router = _router;
    final lan = _lanIface;
    final name = _nameCtrl.text.trim();
    if (router == null || lan == null || name.isEmpty) return;

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('تأكيد الانضمام'),
        content: Text(
          'سيتم تسجيل «$name» في منصة سايبرنت ودفع قواعد الحديقة '
          'المسوّرة على واجهة «$lan» في راوتر «${router.name}».\n\n'
          'لن يتغير أي إعداد موجود في هوتسبوتك أو كروتك.',
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('إلغاء')),
          ElevatedButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('انضم الآن')),
        ],
      ),
    );
    if (ok != true) return;

    setState(() {
      _joining = true;
      _steps.clear();
    });

    try {
      _step('تسجيل الشبكة في منصة سايبرنت…');
      final nas = _nasIdentifier();
      final reg = await ref
          .read(cyberApiProvider)
          .registerNetwork(name: name, nasIdentifier: nas);
      _step(reg.stub
          ? 'سُجّلت محلياً (باك إند المنصة غير جاهز بعد — وضع تجريبي)'
          : 'سُجّلت الشبكة — معرف المنصة #${reg.cyberNetworkId}');

      _step('دفع قواعد الحديقة المسوّرة إلى «$lan»…');
      final outcome = await CyberJoinService.pushWalledGarden(
        cfg: router,
        lanIface: lan,
        onProgress: (s) => _step(s),
      );
      _step(
          'تحقق ناجح: ${outcome.cyberFilters} قاعدة cyber + ${outcome.gardenHosts} مضيف مسموح',
          done: true);

      if (outcome.cyberFilters < 4) {
        throw StateError(
            'القواعد لم تثبت على الراوتر (${outcome.cyberFilters}/5)');
      }

      final state = CyberJoinState(
        networkKey: widget.networkKey,
        networkName: name,
        cyberNetworkId: reg.cyberNetworkId,
        apiToken: reg.apiToken,
        nasIdentifier: nas,
        routerId: router.id,
        routerName: router.name.isEmpty ? router.host : router.name,
        lanIface: lan,
        joinedAt: DateTime.now(),
        stubBackend: reg.stub,
        rulesAdded: outcome.rulesAdded,
      );
      await CyberJoinStore.save(state);
      ref.invalidate(cyberJoinProvider(widget.networkKey));
      if (!mounted) return;
      setState(() => _joined = state);
    } catch (e) {
      _step('فشل الانضمام: $e', fail: true);
    } finally {
      if (mounted) setState(() => _joining = false);
    }
  }

  Future<void> _recheck() async {
    final state = _joined;
    if (state == null) return;
    final routers = ref.read(routersProvider).value ?? [];
    final router = routers.where((r) => r.id == state.routerId).firstOrNull ??
        (routers.isNotEmpty ? routers.first : null);
    if (router == null) {
      _toast('لا يوجد راوتر محفوظ للتحقق', error: true);
      return;
    }
    setState(() => _joining = true);
    try {
      final v = await CyberJoinService.verify(router);
      _toast(v.cyberFilters >= 4
          ? 'قواعد سايبرنت سليمة على الراوتر (${v.cyberFilters} قاعدة)'
          : 'القواعد ناقصة على الراوتر (${v.cyberFilters}/5) — أعد الانضمام',
          error: v.cyberFilters < 4);
    } catch (e) {
      _toast('تعذّر الاتصال بالراوتر: $e', error: true);
    } finally {
      if (mounted) setState(() => _joining = false);
    }
  }

  void _toast(String msg, {bool error = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(msg),
      backgroundColor: error ? AppColors.error : AppColors.success,
    ));
  }

  @override
  Widget build(BuildContext context) {
    final routersAsync = ref.watch(routersProvider);
    return Scaffold(
      backgroundColor: AppColors.inputBg,
      body: routersAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('خطأ: $e')),
        data: (routers) {
          if (_router == null && routers.isNotEmpty) {
            _router = routers.first;
          }
          return CustomScrollView(
            slivers: [
              SliverToBoxAdapter(
                child: _HeroHeader(joined: _joined != null),
              ),
              SliverPadding(
                padding: const EdgeInsets.all(16),
                sliver: SliverList(
                  delegate: SliverChildListDelegate([
                    if (_joined != null) ...[
                      _JoinedPanel(
                        state: _joined!,
                        busy: _joining,
                        onRecheck: _recheck,
                        onEarnings: () => Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => CyberEarningsScreen(
                                networkKey: widget.networkKey),
                          ),
                        ),
                      ),
                      const SizedBox(height: 16),
                    ],
                    const _BenefitsCard(),
                    const SizedBox(height: 16),
                    if (routers.isEmpty)
                      _NoRouters(onSetup: () => context.push('/mikrotik'))
                    else ...[
                      _FormCard(children: [
                        TextField(
                          controller: _nameCtrl,
                          enabled: !_joining,
                          decoration: const InputDecoration(
                            labelText: 'اسم شبكتك في سايبر نت',
                            hintText: 'الاسم الذي يراه المشتركون',
                            prefixIcon: Icon(Icons.wifi),
                          ),
                        ),
                        const SizedBox(height: 12),
                        DropdownButtonFormField<String>(
                          // ignore: deprecated_member_use
                          value: _router?.id,
                          decoration: const InputDecoration(
                            labelText: 'راوتر الشبكة',
                            prefixIcon: Icon(Icons.router_outlined),
                          ),
                          isExpanded: true,
                          items: routers
                              .map((r) => DropdownMenuItem<String>(
                                    value: r.id,
                                    child: Text(
                                      r.name.isEmpty ? r.host : r.name,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ))
                              .toList(),
                          onChanged: _joining
                              ? null
                              : (id) => setState(() {
                                    _router = routers
                                        .where((r) => r.id == id)
                                        .firstOrNull;
                                    _lanIfaces = const [];
                                    _lanIface = null;
                                    _routerIdentity = null;
                                  }),
                        ),
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            Expanded(child: _ProbeButton(
                              probing: _probing,
                              enabled: !_joining,
                              onTap: _probe,
                            )),
                            const SizedBox(width: 10),
                            Expanded(
                              flex: 2,
                              child: DropdownButtonFormField<String>(
                                // ignore: deprecated_member_use
                                value: _lanIface,
                                decoration: const InputDecoration(
                                  labelText: 'واجهة LAN (الجسر)',
                                ),
                                isExpanded: true,
                                items: _lanIfaces
                                    .map((i) => DropdownMenuItem<String>(
                                        value: i, child: Text(i)))
                                    .toList(),
                                onChanged: _joining
                                    ? null
                                    : (v) =>
                                        setState(() => _lanIface = v),
                              ),
                            ),
                          ],
                        ),
                      ]),
                      const SizedBox(height: 16),
                      _JoinButton(
                        joining: _joining,
                        enabled: !_joining &&
                            _router != null &&
                            _lanIface != null,
                        rejoin: _joined != null,
                        onTap: _runJoin,
                      ),
                    ],
                    if (_steps.isNotEmpty) ...[
                      const SizedBox(height: 20),
                      _StepsLog(steps: _steps),
                    ],
                    const SizedBox(height: 24),
                  ]),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

/// Dark marketing hero — the join screen is a sales pitch: headline,
/// promise, and the three benefits an owner cares about most.
class _HeroHeader extends StatelessWidget {
  final bool joined;
  const _HeroHeader({required this.joined});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: EdgeInsets.only(
        top: MediaQuery.of(context).padding.top + 14,
        bottom: 22,
        right: 16,
        left: 16,
      ),
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topRight,
          end: Alignment.bottomLeft,
          colors: [Color(0xFF10162F), Color(0xFF2A1B5E), Color(0xFF3B2A80)],
        ),
        borderRadius: BorderRadius.vertical(bottom: Radius.circular(28)),
      ),
      child: Column(
        children: [
          Align(
            alignment: Alignment.centerRight,
            child: IconButton(
              onPressed: () => Navigator.of(context).maybePop(),
              icon: const Icon(Icons.arrow_forward_ios,
                  color: Colors.white70, size: 18),
            ),
          ),
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: const LinearGradient(
                colors: [Color(0xFF7C5CFF), Color(0xFF4A2FBF)],
              ),
              boxShadow: [
                BoxShadow(
                  color: const Color(0xFF7C5CFF).withValues(alpha: 0.55),
                  blurRadius: 26,
                  spreadRadius: 2,
                ),
              ],
            ),
            child: Icon(
              joined ? Icons.verified : Icons.auto_awesome,
              color: Colors.white,
              size: 34,
            ),
          ),
          const SizedBox(height: 14),
          const Text(
            'انضم إلى تقنية سايبر نت',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: Colors.white,
              fontSize: 20,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            joined
                ? 'شبكتك تعمل الآن ضمن منظومة سايبر نت — أرباحك تُحسب تلقائياً'
                : 'حوّل شبكتك إلى مصدر دخل جديد — انضم خلال دقيقة واحدة',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: Colors.white.withValues(alpha: 0.78),
              fontSize: 12.5,
              height: 1.6,
            ),
          ),
          const SizedBox(height: 14),
          const Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              _HeroChip(icon: Icons.payments_outlined, text: 'أرباح على كل جيجا'),
              SizedBox(width: 8),
              _HeroChip(icon: Icons.bolt, text: 'إعداد تلقائي'),
              SizedBox(width: 8),
              _HeroChip(icon: Icons.shield_outlined, text: 'إعداداتك لا تتغير'),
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
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: Colors.white.withValues(alpha: 0.22)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, color: const Color(0xFFB9A5FF), size: 13),
          const SizedBox(width: 4),
          Text(text,
              style: const TextStyle(color: Colors.white, fontSize: 10)),
        ],
      ),
    );
  }
}

/// White rounded container grouping the join form fields.
class _FormCard extends StatelessWidget {
  final List<Widget> children;
  const _FormCard({required this.children});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.white,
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
      child: Column(children: children),
    );
  }
}

/// Gradient CTA — the single action the whole screen sells.
class _JoinButton extends StatelessWidget {
  final bool joining;
  final bool enabled;
  final bool rejoin;
  final VoidCallback onTap;
  const _JoinButton({
    required this.joining,
    required this.enabled,
    required this.rejoin,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Opacity(
      opacity: enabled ? 1 : 0.55,
      child: Container(
        width: double.infinity,
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            colors: [Color(0xFF7C5CFF), Color(0xFF4A2FBF)],
          ),
          borderRadius: BorderRadius.circular(16),
          boxShadow: enabled
              ? [
                  BoxShadow(
                    color: const Color(0xFF7C5CFF).withValues(alpha: 0.45),
                    blurRadius: 18,
                    offset: const Offset(0, 6),
                  ),
                ]
              : null,
        ),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: enabled ? onTap : null,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 15),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  if (joining)
                    const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                          strokeWidth: 2, color: Colors.white),
                    )
                  else
                    const Icon(Icons.rocket_launch_outlined,
                        color: Colors.white, size: 20),
                  const SizedBox(width: 8),
                  Text(
                    joining
                        ? 'جارٍ الانضمام…'
                        : rejoin
                            ? 'إعادة الانضمام'
                            : 'فعّل تقنية سايبر نت الآن',
                    style: const TextStyle(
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

class _Step {
  final String text;
  bool done;
  final bool fail;
  _Step(this.text, {this.done = false, this.fail = false});
}

class _StepsLog extends StatelessWidget {
  final List<_Step> steps;
  const _StepsLog({required this.steps});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.inputBg,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.divider),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('سجل التنفيذ',
              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
          const SizedBox(height: 8),
          for (final s in steps)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    s.fail
                        ? Icons.error_outline
                        : s.done
                            ? Icons.check_circle
                            : Icons.radio_button_checked,
                    size: 15,
                    color: s.fail
                        ? AppColors.error
                        : s.done
                            ? AppColors.success
                            : AppColors.lightBlue,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(s.text,
                        style: const TextStyle(
                            fontSize: 12, color: AppColors.textDark)),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// Router probe — outlined-gradient secondary action beside the LAN
/// dropdown. Radar glyph + sweep tint keep it visually distinct from
/// the primary join CTA.
class _ProbeButton extends StatelessWidget {
  final bool probing;
  final bool enabled;
  final VoidCallback onTap;
  const _ProbeButton({
    required this.probing,
    required this.enabled,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Opacity(
      opacity: enabled ? 1 : 0.5,
      child: Container(
        height: 56,
        decoration: BoxDecoration(
          color: const Color(0xFF7C5CFF).withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: const Color(0xFF7C5CFF).withValues(alpha: 0.45),
            width: 1.4,
          ),
        ),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: enabled && !probing ? onTap : null,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (probing)
                  const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(
                        strokeWidth: 2, color: Color(0xFF7C5CFF)),
                  )
                else
                  const Icon(Icons.radar,
                      color: Color(0xFF7C5CFF), size: 19),
                const SizedBox(width: 6),
                Text(
                  probing ? 'يفحص…' : 'فحص الراوتر',
                  style: const TextStyle(
                    color: Color(0xFF7C5CFF),
                    fontSize: 12.5,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// What the owner actually gets — three benefit rows, icon-led.
class _BenefitsCard extends StatelessWidget {
  const _BenefitsCard();

  static const _items = [
    (
      Icons.payments_outlined,
      'دخل إضافي تلقائي',
      'كل جيجا يستهلكها مشترك سايبر نت على شبكتك تتحوّل لأرباح قابلة للسحب',
    ),
    (
      Icons.bolt,
      'انضمام بدقيقة واحدة',
      'نضبط قواعد الحديقة المسوّرة على راوترك تلقائياً — بلا إعداد يدوي',
    ),
    (
      Icons.lock_outline,
      'شبكتك تبقى لك',
      'هوتسبوتك وكروتك وأسعارك لا تتغيّر — سايبر نت يعمل بجانبها لا بدلاً عنها',
    ),
  ];

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.divider),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('ماذا تكسب شبكتك؟',
              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
          const SizedBox(height: 12),
          for (var i = 0; i < _items.length; i++) ...[
            if (i > 0) const SizedBox(height: 10),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: const Color(0xFF7C5CFF).withValues(alpha: 0.10),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(_items[i].$1,
                      color: const Color(0xFF7C5CFF), size: 18),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(_items[i].$2,
                          style: const TextStyle(
                              fontSize: 13, fontWeight: FontWeight.bold)),
                      const SizedBox(height: 2),
                      Text(_items[i].$3,
                          style: const TextStyle(
                              fontSize: 11.5,
                              color: AppColors.textGray,
                              height: 1.5)),
                    ],
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _NoRouters extends StatelessWidget {
  final VoidCallback onSetup;
  const _NoRouters({required this.onSetup});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: AppColors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.divider),
      ),
      child: Column(
        children: [
          const Icon(Icons.router_outlined,
              size: 44, color: AppColors.textLight),
          const SizedBox(height: 10),
          const Text(
            'الانضمام يحتاج راوتر MikroTik محفوظاً',
            textAlign: TextAlign.center,
            style: TextStyle(fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 6),
          const Text(
            'أضف راوتر شبكتك أولاً من قسم MikroTik ثم عد هنا',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 12, color: AppColors.textGray),
          ),
          const SizedBox(height: 14),
          ElevatedButton.icon(
            onPressed: onSetup,
            icon: const Icon(Icons.settings_input_antenna),
            label: const Text('إعداد راوتر'),
          ),
        ],
      ),
    );
  }
}

class _JoinedPanel extends StatelessWidget {
  final CyberJoinState state;
  final bool busy;
  final VoidCallback onRecheck;
  final VoidCallback onEarnings;

  const _JoinedPanel({
    required this.state,
    required this.busy,
    required this.onRecheck,
    required this.onEarnings,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.success.withValues(alpha: 0.07),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.success.withValues(alpha: 0.3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              Icon(Icons.verified, color: AppColors.success, size: 20),
              SizedBox(width: 8),
              Text('شبكتك منضمة لسايبرنت',
                  style: TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 14,
                      color: AppColors.success)),
            ],
          ),
          const SizedBox(height: 10),
          _row('معرف NAS', state.nasIdentifier),
          _row('الراوتر', '${state.routerName} • ${state.lanIface}'),
          _row('قواعد مضافة', '${state.rulesAdded}'),
          if (state.stubBackend) _row('الوضع', 'تجريبي — بانتظار باك إند المنصة'),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: busy ? null : onRecheck,
                  icon: const Icon(Icons.verified_user_outlined, size: 16),
                  label: const Text('إعادة التحقق',
                      style: TextStyle(fontSize: 12)),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: ElevatedButton.icon(
                  onPressed: onEarnings,
                  icon: const Icon(Icons.payments_outlined, size: 16),
                  label:
                      const Text('الأرباح', style: TextStyle(fontSize: 12)),
                  style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.success),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _row(String k, String v) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(
          children: [
            Text('$k: ',
                style:
                    const TextStyle(fontSize: 12, color: AppColors.textGray)),
            Expanded(
              child: Text(v,
                  style: const TextStyle(
                      fontSize: 12, fontWeight: FontWeight.bold)),
            ),
          ],
        ),
      );
}
