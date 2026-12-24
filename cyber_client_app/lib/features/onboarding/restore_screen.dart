import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/api/cyber_api.dart';
import '../../core/services/device_service.dart';
import '../../core/services/subscriber_store.dart';
import '../../core/theme/app_theme.dart';
import '../home/home_screen.dart';

/// «لدي حساب رقمي بالفعل» — three-factor restore: the registered 4-part
/// name + SIM number + WhatsApp must all match one subscriber before the
/// backend binds this device back (POST /cyber/account/restore).
class RestoreScreen extends StatefulWidget {
  const RestoreScreen({super.key});

  @override
  State<RestoreScreen> createState() => _RestoreScreenState();
}

class _RestoreScreenState extends State<RestoreScreen> {
  final _nameCtrl = TextEditingController();
  final _simCtrl = TextEditingController();
  final _waCtrl = TextEditingController();
  final _api = CyberApi();
  bool _loading = false;
  Map<String, String> _errors = const {};

  static final _nameInputRe = RegExp(
      r'[\u0621-\u063A\u0641-\u064A\u066E\u066F\u0671-\u06D3\u0750-\u077F\u08A0-\u08FF\s]');
  static final _phoneRe = RegExp(r'^\+?[0-9]{7,15}$');

  @override
  void dispose() {
    _nameCtrl.dispose();
    _simCtrl.dispose();
    _waCtrl.dispose();
    super.dispose();
  }

  Future<void> _restore() async {
    final errors = <String, String>{};
    final nameParts = _nameCtrl.text
        .trim()
        .split(RegExp(r'\s+'))
        .where((w) => w.isNotEmpty)
        .length;
    if (nameParts < 4) {
      errors['name'] = 'أدخل اسمك الرباعي كما سجّلته';
    }
    if (!RegExp(r'^\d{9}$').hasMatch(_simCtrl.text.trim())) {
      errors['sim'] = 'رقم سايبر نت = 9 أرقام';
    }
    if (!_phoneRe.hasMatch(_waCtrl.text.trim())) {
      errors['wa'] = 'رقم الواتساب غير صحيح';
    }
    setState(() => _errors = errors);
    if (errors.isNotEmpty) return;

    setState(() => _loading = true);
    try {
      final deviceId = await DeviceService.deviceId();
      final issue = await _api.restoreAccount(
        fullName: _nameCtrl.text.trim(),
        simNo: _simCtrl.text.trim(),
        whatsappNo: _waCtrl.text.trim(),
        deviceId: deviceId,
      );
      await SubscriberStore.saveSubscriber(
        simNo: issue.simNo,
        fullName: issue.fullName,
        deviceId: deviceId,
      );
      if (!mounted) return;
      Navigator.of(context).pushAndRemoveUntil(
        MaterialPageRoute(builder: (_) => const HomeScreen()),
        (_) => false,
      );
    } on CyberApiException catch (e) {
      _toast(e.message);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _toast(String msg) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: ListView(
          padding: EdgeInsets.zero,
          children: [
            _header(),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 24, 20, 32),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _field(
                    ctrl: _nameCtrl,
                    label: 'الاسم الكامل (رباعي)',
                    hint: 'كما سجّلته عند إنشاء حسابك',
                    icon: Icons.badge_outlined,
                    error: _errors['name'],
                    formatters: [
                      FilteringTextInputFormatter.allow(_nameInputRe)
                    ],
                  ),
                  const SizedBox(height: 16),
                  _field(
                    ctrl: _simCtrl,
                    label: 'رقم سايبر نت',
                    hint: '9 أرقام',
                    icon: Icons.sim_card_outlined,
                    error: _errors['sim'],
                    keyboard: TextInputType.number,
                    ltr: true,
                    formatters: [
                      FilteringTextInputFormatter.digitsOnly,
                      LengthLimitingTextInputFormatter(9),
                    ],
                  ),
                  const SizedBox(height: 16),
                  _field(
                    ctrl: _waCtrl,
                    label: 'رقم الواتساب',
                    hint: 'الرقم الذي سجّلته مع حسابك',
                    icon: Icons.chat_outlined,
                    error: _errors['wa'],
                    keyboard: TextInputType.phone,
                    ltr: true,
                  ),
                  const SizedBox(height: 12),
                  Row(children: [
                    Icon(Icons.lock_outline,
                        size: 15, color: CyberColors.textGray),
                    const SizedBox(width: 6),
                    const Expanded(
                      child: Text(
                        'نتحقق من الثلاثة معاً — لا أحد يستطيع دخول حسابك بدونهم',
                        style: TextStyle(
                            fontSize: 11.5, color: CyberColors.textGray),
                      ),
                    ),
                  ]),
                  const SizedBox(height: 28),
                  ElevatedButton(
                    onPressed: _loading ? null : _restore,
                    child: _loading
                        ? const SizedBox(
                            height: 22,
                            width: 22,
                            child: CircularProgressIndicator(
                              strokeWidth: 2.4,
                              color: Colors.white,
                            ),
                          )
                        : const Text('استعادة حسابي'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _header() {
    return Container(
      padding: const EdgeInsets.fromLTRB(24, 36, 24, 36),
      decoration: const BoxDecoration(
        gradient: CyberColors.headerGradient,
        borderRadius: BorderRadius.vertical(bottom: Radius.circular(32)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            IconButton(
              onPressed: () => Navigator.of(context).maybePop(),
              icon: const Icon(Icons.arrow_forward_ios,
                  color: Colors.white, size: 20),
            ),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(14),
              ),
              child: const Icon(Icons.login_rounded,
                  color: Colors.white, size: 26),
            ),
            const SizedBox(width: 12),
            const Text(
              'استعادة حسابك',
              style: TextStyle(
                  color: Colors.white,
                  fontSize: 22,
                  fontWeight: FontWeight.bold),
            ),
          ]),
          const SizedBox(height: 16),
          Text(
            'أدخل بياناتك المسجّلة — الاسم الرباعي ورقم سايبر نت ورقم الواتساب — وتعود لحسابك فوراً',
            style: TextStyle(
                color: Colors.white.withValues(alpha: 0.75), fontSize: 13.5),
          ),
        ],
      ),
    );
  }

  Widget _field({
    required TextEditingController ctrl,
    required String label,
    required String hint,
    required IconData icon,
    String? error,
    TextInputType? keyboard,
    bool ltr = false,
    List<TextInputFormatter>? formatters,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Text(label,
              style: const TextStyle(
                  fontSize: 13.5, fontWeight: FontWeight.w600)),
        ),
        TextField(
          controller: ctrl,
          keyboardType: keyboard,
          inputFormatters: formatters,
          textDirection: ltr ? TextDirection.ltr : null,
          decoration: InputDecoration(
            hintText: hint,
            errorText: error,
            prefixIcon: Icon(icon, size: 20),
          ),
        ),
      ],
    );
  }
}
