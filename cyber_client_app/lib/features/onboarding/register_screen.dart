import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

import '../../core/api/cyber_api.dart';
import '../../core/models/models.dart';
import '../../core/services/device_service.dart';
import '../../core/services/subscriber_store.dart';
import '../../core/theme/app_theme.dart';
import 'restore_screen.dart';
import 'sim_card_screen.dart';

/// First-time enrolment (CYB-03 contract): full 4-part name, governorate
/// + district pickers fed live from the backend, ID documents front/back
/// (or passport single), then POST /cyber/register → the 74XXXXXXX SIM.
class RegisterScreen extends StatefulWidget {
  const RegisterScreen({super.key});

  @override
  State<RegisterScreen> createState() => _RegisterScreenState();
}

class _RegisterScreenState extends State<RegisterScreen> {
  final _formKey = GlobalKey<FormState>();
  final _nameCtrl = TextEditingController();
  final _whatsappCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();
  final _api = CyberApi();
  final _picker = ImagePicker();

  List<Region>? _regions;
  Region? _region;
  List<Governorate>? _governorates;
  List<District> _districts = const [];
  Governorate? _gov;
  District? _district;
  String _docType = 'national_id';
  File? _front;
  File? _back;
  bool _loading = false;
  bool _regionsFailed = false;
  bool _govsFailed = false;
  bool _districtsFailed = false;
  Timer? _regionRetry;
  Timer? _govRetry;
  Timer? _distRetry;
  Map<String, String> _fieldErrors = const {};

  /// Arabic-script letters only — every digit (ASCII 0-9 AND the
  /// Arabic-Indic forms ٠١٢٣٤), punctuation mark and tatweel is
  /// forbidden in a national-ID / passport name.
  static final _nameScriptRe =
      RegExp(r'^[\u0600-\u06FF\u0750-\u077F\u08A0-\u08FF]+$');
  static final _nameForbiddenRe = RegExp(
      r'[\u0660-\u0669\u06F0-\u06F9\u066B-\u066D\u06D4\u0640\u0600-\u0605\u061B\u061F\u06DD]');
  static final _nameInputRe =
      RegExp(r'[\u0621-\u063A\u0641-\u064A\u066E\u066F\u0671-\u06D3\u0750-\u077F\u08A0-\u08FF\s]');

  int get _nameParts =>
      _nameCtrl.text.trim().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).length;

  bool get _nameAllArabic => _nameCtrl.text
      .trim()
      .split(RegExp(r'\s+'))
      .where((w) => w.isNotEmpty)
      .every((w) =>
          _nameScriptRe.hasMatch(w) && !_nameForbiddenRe.hasMatch(w));

  /// Junk-name guard — «م م م ت» passes the script check but isn't a
  /// real quadrilateral name. Every part needs ≥2 letters and no part
  /// may be one repeated character («مممم», «ااا»).
  bool get _nameLooksReal {
    final words = _nameCtrl.text
        .trim()
        .split(RegExp(r'\s+'))
        .where((w) => w.isNotEmpty)
        .toList();
    if (words.length < 4) return false;
    return words.every((w) =>
        w.length >= 2 && w.split('').toSet().length > 1);
  }

  @override
  void initState() {
    super.initState();
    _loadRegions();
  }

  @override
  void dispose() {
    _regionRetry?.cancel();
    _govRetry?.cancel();
    _distRetry?.cancel();
    _nameCtrl.dispose();
    _whatsappCtrl.dispose();
    _phoneCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadRegions() async {
    _regionRetry?.cancel();
    setState(() => _regionsFailed = false);
    try {
      final list = await _api.regions();
      if (mounted) setState(() => _regions = list);
    } on CyberApiException {
      if (!mounted) return;
      setState(() => _regionsFailed = true);
      // Self-heal: enrolment must survive garden/transient connectivity.
      _regionRetry = Timer(const Duration(seconds: 15), _loadRegions);
    }
  }

  Future<void> _loadGovernorates(Region r) async {
    _govRetry?.cancel();
    setState(() {
      _region = r;
      _gov = null;
      _district = null;
      _districts = const [];
      _governorates = null;
      _govsFailed = false;
    });
    try {
      final govs = await _api.governorates(r.id);
      if (mounted) setState(() => _governorates = govs);
    } on CyberApiException {
      if (!mounted) return;
      setState(() => _govsFailed = true);
      _govRetry = Timer(
          const Duration(seconds: 15), () => _loadGovernorates(r));
    }
  }

  Future<void> _loadDistricts(Governorate g) async {
    _distRetry?.cancel();
    setState(() {
      _gov = g;
      _district = null;
      _districts = const [];
      _districtsFailed = false;
    });
    try {
      final list = await _api.districts(g.id);
      if (mounted) setState(() => _districts = list);
    } on CyberApiException {
      if (!mounted) return;
      setState(() => _districtsFailed = true);
      _distRetry = Timer(
          const Duration(seconds: 15), () => _loadDistricts(g));
    }
  }

  Future<void> _pick(bool front) async {
    final source = await showModalBottomSheet<ImageSource>(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => SafeArea(
        child: Wrap(children: [
          ListTile(
            leading: const Icon(Icons.photo_camera_outlined),
            title: const Text('الكاميرا'),
            onTap: () => Navigator.pop(ctx, ImageSource.camera),
          ),
          ListTile(
            leading: const Icon(Icons.photo_library_outlined),
            title: const Text('المعرض'),
            onTap: () => Navigator.pop(ctx, ImageSource.gallery),
          ),
        ]),
      ),
    );
    if (source == null) return;
    final x = await _picker.pickImage(source: source, imageQuality: 85, maxWidth: 2000);
    if (x == null) return;
    setState(() {
      if (front) {
        _front = File(x.path);
      } else {
        _back = File(x.path);
      }
    });
  }

  static final _phoneRe = RegExp(r'^\+?[0-9]{7,15}$');

  Future<void> _submit() async {
    final errors = <String, String>{};
    if (_nameParts < 4) {
      errors['full_name'] = 'الاسم يجب أن يكون رباعياً على الأقل';
    } else if (!_nameAllArabic) {
      errors['full_name'] =
          'الاسم يجب أن يكون أحرفاً عربية فقط — بدون أرقام أو رموز';
    } else if (!_nameLooksReal) {
      errors['full_name'] =
          'اكتب اسمك الحقيقي كما في الوثيقة — أحرف عشوائية غير مقبولة';
    }
    final wa = _whatsappCtrl.text.trim();
    final ph = _phoneCtrl.text.trim();
    if (!_phoneRe.hasMatch(wa)) {
      errors['whatsapp_no'] = 'رقم الواتساب غير صحيح — أرقام فقط (7-15 رقم)';
    }
    if (!_phoneRe.hasMatch(ph)) {
      errors['phone_no'] = 'رقم الاتصال غير صحيح — أرقام فقط (7-15 رقم)';
    }
    if (_region == null) errors['region_id'] = 'اختر المنطقة';
    if (_gov == null) errors['directorate_id'] = 'اختر المحافظة';
    if (_district == null) errors['sub_directorate_id'] = 'اختر المديرية';
    if (_front == null) errors['id_front_image'] = 'صورة الوثيقة مطلوبة';
    if (_docType == 'national_id' && _back == null) {
      errors['id_back_image'] = 'صورة الوجه الخلفي للبطاقة مطلوبة';
    }
    setState(() => _fieldErrors = errors);
    if (errors.isNotEmpty) return;

    setState(() => _loading = true);
    try {
      final deviceId = await DeviceService.deviceId();
      final issue = await _api.register(
        fullName: _nameCtrl.text.trim(),
        whatsappNo: wa,
        phoneNo: ph,
        documentType: _docType,
        directorateId: _gov!.id,
        subDirectorateId: _district!.id,
        deviceId: deviceId,
        idFront: _front!,
        idBack: _back,
      );
      await SubscriberStore.saveSubscriber(
        simNo: issue.simNo,
        fullName: issue.fullName,
        deviceId: deviceId,
      );
      if (!mounted) return;
      Navigator.of(context).pushReplacement(
        MaterialPageRoute(builder: (_) => SimCardScreen(issue: issue)),
      );
    } on CyberApiException catch (e) {
      setState(() => _fieldErrors = e.fieldErrors);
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
        child: Form(
          key: _formKey,
          child: ListView(
            padding: EdgeInsets.zero,
            children: [
              _header(),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 24, 20, 32),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _nameField(),
                    const SizedBox(height: 16),
                    _contactField(
                      ctrl: _whatsappCtrl,
                      label: 'رقم الواتساب',
                      hint: 'مثال: 77XXXXXXX',
                      error: _fieldErrors['whatsapp_no'],
                      icon: Icons.chat_outlined,
                    ),
                    const SizedBox(height: 16),
                    _contactField(
                      ctrl: _phoneCtrl,
                      label: 'رقم الاتصال',
                      hint: 'مثال: 73XXXXXXX',
                      error: _fieldErrors['phone_no'],
                      icon: Icons.phone_outlined,
                    ),
                    const SizedBox(height: 16),
                    _regionField(),
                    const SizedBox(height: 16),
                    _govField(),
                    const SizedBox(height: 16),
                    _districtField(),
                    const SizedBox(height: 20),
                    _docTypeToggle(),
                    const SizedBox(height: 16),
                    _imageField(
                      label: _docType == 'passport' ? 'صورة الجواز' : 'البطاقة — الوجه الأمامي',
                      file: _front,
                      error: _fieldErrors['id_front_image'],
                      onTap: () => _pick(true),
                    ),
                    if (_docType == 'national_id') ...[
                      const SizedBox(height: 14),
                      _imageField(
                        label: 'البطاقة — الوجه الخلفي',
                        file: _back,
                        error: _fieldErrors['id_back_image'],
                        onTap: () => _pick(false),
                      ),
                    ],
                    const SizedBox(height: 28),
                    ElevatedButton(
                      onPressed: _loading ? null : _submit,
                      child: _loading
                          ? const SizedBox(
                              height: 22,
                              width: 22,
                              child: CircularProgressIndicator(
                                strokeWidth: 2.4,
                                color: Colors.white,
                              ),
                            )
                          : const Text('أنشئ رقم سايبر نت'),
                    ),
                    if (_loading)
                      const Padding(
                        padding: EdgeInsets.only(top: 10),
                        child: Text(
                          'نتحقق من وثيقتك ونطابق اسمك آلياً — لحظات…',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 12,
                            color: CyberColors.textGray,
                          ),
                        ),
                      ),
                    const SizedBox(height: 10),
                    // «لدي حساب رقمي» — reinstall / new device: name + SIM
                    // + WhatsApp get the user back without re-registering.
                    TextButton.icon(
                      onPressed: _loading
                          ? null
                          : () => Navigator.of(context).push(
                                MaterialPageRoute(
                                    builder: (_) => const RestoreScreen()),
                              ),
                      icon: const Icon(Icons.login_rounded, size: 17),
                      label: const Text('لدي حساب رقمي بالفعل'),
                    ),
                  ],
                ),
              ),
            ],
          ),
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
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(14),
              ),
              child: const Icon(Icons.sim_card_outlined, color: Colors.white, size: 28),
            ),
            const SizedBox(width: 12),
            const Text(
              'سايبر نت',
              style: TextStyle(color: Colors.white, fontSize: 26, fontWeight: FontWeight.bold),
            ),
          ]),
          const SizedBox(height: 18),
          const Text(
            'احصل على رقم سايبر نت',
            style: TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 6),
          Text(
            'حسابك الرقمي لإنترنت فائق السرعة — سجّل مرة واحدة وانطلق',
            style: TextStyle(color: Colors.white.withValues(alpha: 0.75), fontSize: 13.5),
          ),
        ],
      ),
    );
  }

  Widget _nameField() {
    final parts = _nameParts;
    final error = _fieldErrors['full_name'];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _label('الاسم الكامل (رباعي) — كما في وثيقتك الرسمية'),
        TextField(
          controller: _nameCtrl,
          onChanged: (_) => setState(() {}),
          inputFormatters: [FilteringTextInputFormatter.allow(_nameInputRe)],
          decoration: InputDecoration(
            hintText: 'الاسم، الأب، الجد، اللقب',
            helperText: 'أحرف عربية فقط — يطابق البطاقة الشخصية أو جواز السفر',
            errorText: error,
            suffixIcon: Padding(
              padding: const EdgeInsets.all(14),
              child: Text(
                '$parts/4',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.bold,
                  color: parts >= 4 && _nameAllArabic && _nameLooksReal
                      ? CyberColors.success
                      : CyberColors.textGray,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _contactField({
    required TextEditingController ctrl,
    required String label,
    required String hint,
    required IconData icon,
    String? error,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _label(label),
        TextField(
          controller: ctrl,
          keyboardType: TextInputType.phone,
          textDirection: TextDirection.ltr,
          decoration: InputDecoration(
            hintText: hint,
            errorText: error,
            prefixIcon: Icon(icon, size: 20),
          ),
        ),
      ],
    );
  }

  Widget _regionField() {
    if (_regionsFailed) {
      return _retryBox(
          'تعذر تحميل قائمة المناطق — تُعاد المحاولة تلقائياً', _loadRegions);
    }
    if (_regions == null) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(16),
          child: CircularProgressIndicator(),
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _label('المنطقة'),
        DropdownButtonFormField<Region>(
          initialValue: _region,
          isExpanded: true,
          decoration: InputDecoration(errorText: _fieldErrors['region_id']),
          hint: const Text('اختر المنطقة'),
          items: _regions!
              .map((r) => DropdownMenuItem(value: r, child: Text(r.name)))
              .toList(),
          onChanged: (r) => r == null ? null : _loadGovernorates(r),
        ),
      ],
    );
  }

  Widget _govField() {
    if (_region == null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _label('المحافظة'),
          DropdownButtonFormField<Governorate>(
            isExpanded: true,
            decoration:
                InputDecoration(errorText: _fieldErrors['directorate_id']),
            hint: const Text('اختر المنطقة أولاً'),
            items: const [],
            onChanged: null,
          ),
        ],
      );
    }
    if (_govsFailed) {
      return _retryBox(
          'تعذر تحميل قائمة المحافظات — تُعاد المحاولة تلقائياً',
          () => _loadGovernorates(_region!));
    }
    if (_governorates == null) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(16),
          child: CircularProgressIndicator(),
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _label('المحافظة'),
        DropdownButtonFormField<Governorate>(
          initialValue: _gov,
          isExpanded: true,
          decoration: InputDecoration(errorText: _fieldErrors['directorate_id']),
          hint: const Text('اختر المحافظة'),
          items: _governorates!
              .map((g) => DropdownMenuItem(value: g, child: Text(g.name)))
              .toList(),
          onChanged: (g) => g == null ? null : _loadDistricts(g),
        ),
      ],
    );
  }

  Widget _districtField() {
    if (_districtsFailed && _gov != null) {
      return _retryBox(
          'تعذر تحميل مديريات ${_gov!.name} — تُعاد المحاولة تلقائياً',
          () => _loadDistricts(_gov!));
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _label('المديرية'),
        DropdownButtonFormField<District>(
          initialValue: _district,
          isExpanded: true,
          decoration: InputDecoration(errorText: _fieldErrors['sub_directorate_id']),
          hint: Text(_gov == null ? 'اختر المحافظة أولاً' : 'اختر المديرية'),
          items: _districts
              .map((d) => DropdownMenuItem(value: d, child: Text(d.name)))
              .toList(),
          onChanged: _gov == null ? null : (d) => setState(() => _district = d),
        ),
      ],
    );
  }

  Widget _docTypeToggle() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _label('نوع الوثيقة'),
        const SizedBox(height: 8),
        SegmentedButton<String>(
          segments: const [
            ButtonSegment(value: 'national_id', label: Text('بطاقة شخصية')),
            ButtonSegment(value: 'passport', label: Text('جواز سفر')),
          ],
          selected: {_docType},
          onSelectionChanged: (s) => setState(() => _docType = s.first),
        ),
      ],
    );
  }

  Widget _imageField({
    required String label,
    required File? file,
    required String? error,
    required VoidCallback onTap,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _label(label),
        InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(16),
          child: Container(
            height: 140,
            width: double.infinity,
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: error != null ? CyberColors.accent : CyberColors.divider,
                width: 1.4,
              ),
            ),
            clipBehavior: Clip.antiAlias,
            child: file != null
                ? Stack(fit: StackFit.expand, children: [
                    Image.file(file, fit: BoxFit.cover),
                    Positioned(
                      left: 10,
                      bottom: 10,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                        decoration: BoxDecoration(
                          color: Colors.black54,
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: const Text(
                          'اضغط للتغيير',
                          style: TextStyle(color: Colors.white, fontSize: 11),
                        ),
                      ),
                    ),
                  ])
                : Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(Icons.add_a_photo_outlined,
                          size: 34, color: CyberColors.primary.withValues(alpha: 0.6)),
                      const SizedBox(height: 8),
                      const Text('اضغط لالتقاط أو اختيار صورة',
                          style: TextStyle(color: CyberColors.textGray, fontSize: 13)),
                    ],
                  ),
          ),
        ),
        if (error != null)
          Padding(
            padding: const EdgeInsets.only(top: 6, right: 8),
            child: Text(error,
                style: const TextStyle(color: CyberColors.accent, fontSize: 12)),
          ),
      ],
    );
  }

  Widget _retryBox(String msg, VoidCallback onRetry) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: CyberColors.divider),
      ),
      child: Row(children: [
        Expanded(child: Text(msg, style: const TextStyle(fontSize: 13))),
        TextButton(onPressed: onRetry, child: const Text('إعادة المحاولة')),
      ]),
    );
  }

  Widget _label(String text) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Text(
        text,
        style: const TextStyle(
          fontWeight: FontWeight.bold,
          fontSize: 14,
          color: CyberColors.textDark,
        ),
      ),
    );
  }
}
