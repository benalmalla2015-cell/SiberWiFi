import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/widgets/app_button.dart';
import '../../../assistant/assistant_models.dart';
import '../../../assistant/assistant_provider.dart';
import '../../../assistant/assistant_service.dart';
import '../../../assistant/widgets/qr_scan_screen.dart';
import '../providers/wallet_provider.dart';

class TopupScreen extends ConsumerStatefulWidget {
  const TopupScreen({super.key});

  @override
  ConsumerState<TopupScreen> createState() => _TopupScreenState();
}

class _TopupScreenState extends ConsumerState<TopupScreen> {
  final _amountCt = TextEditingController();
  final _receiptCt = TextEditingController();
  final _senderNameCt = TextEditingController();
  final _imagePicker = ImagePicker();
  int? _selectedAccountId;
  File? _receiptImage;
  bool _loading = false;
  bool _ocrLoading = false;
  final Set<String> _suggested = {};

  @override
  void dispose() {
    _amountCt.dispose();
    _receiptCt.dispose();
    _senderNameCt.dispose();
    super.dispose();
  }

  Future<void> _pickImage(ImageSource source, {bool runOcr = false}) async {
    try {
      final picked = await _imagePicker.pickImage(
        source: source,
        maxWidth: 1200,
        maxHeight: 1200,
        imageQuality: 80,
      );
      if (picked == null) return;
      final file = File(picked.path);
      setState(() => _receiptImage = file);
      if (runOcr) _runOcr(file);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('تعذر اختيار الصورة: $e'), backgroundColor: AppColors.accent),
        );
      }
    }
  }

  void _showImageSourceSheet({bool forOcr = false}) {
    showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (context) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ListTile(
                leading: const Icon(Icons.camera_alt_rounded, color: AppColors.primary),
                title: const Text('التقاط صورة', style: TextStyle(fontFamily: 'Cairo')),
                onTap: () {
                  Navigator.pop(context);
                  _pickImage(ImageSource.camera, runOcr: forOcr);
                },
              ),
              ListTile(
                leading: const Icon(Icons.photo_library_rounded, color: AppColors.primary),
                title: const Text('اختيار من المعرض', style: TextStyle(fontFamily: 'Cairo')),
                onTap: () {
                  Navigator.pop(context);
                  _pickImage(ImageSource.gallery, runOcr: forOcr);
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _readReceiptOcr() {
    final image = _receiptImage;
    if (image != null) {
      _runOcr(image);
    } else {
      _showImageSourceSheet(forOcr: true);
    }
  }

  Future<void> _runOcr(File image) async {
    if (_ocrLoading) return;
    setState(() => _ocrLoading = true);
    try {
      final result = await ref.read(assistantServiceProvider).ocr(image);
      if (!mounted) return;
      if (result.hasFields) {
        _applyOcr(result);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('تمت تعبئة الحقول المقترحة — راجعها قبل الإرسال'),
            backgroundColor: AppColors.primary,
          ),
        );
      } else if (result.rawText.isNotEmpty) {
        _showOcrRawSheet(result.rawText);
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('تعذر قراءة الإيصال — جرّب صورة أوضح'),
            backgroundColor: AppColors.accent,
          ),
        );
      }
    } on AssistantUnavailableException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.message), backgroundColor: AppColors.accent),
        );
      }
    } finally {
      if (mounted) setState(() => _ocrLoading = false);
    }
  }

  void _applyOcr(OcrResult r) {
    setState(() {
      if (r.amount != null) {
        _amountCt.text = r.amount!;
        _suggested.add('amount');
      }
      if (r.ref != null) {
        _receiptCt.text = r.ref!;
        _suggested.add('ref');
      }
      if (r.name != null) {
        _senderNameCt.text = r.name!;
        _suggested.add('name');
      }
    });
  }

  void _showOcrRawSheet(String rawText) {
    showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'النص المقروء من الإيصال',
                textAlign: TextAlign.center,
                style: TextStyle(fontFamily: 'Cairo', fontSize: 16, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 12),
              Container(
                constraints: const BoxConstraints(maxHeight: 220),
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: AppColors.inputBg,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: AppColors.divider),
                ),
                child: SingleChildScrollView(
                  child: SelectableText(
                    rawText,
                    style: const TextStyle(fontFamily: 'Cairo', fontSize: 13, height: 1.6),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              OutlinedButton.icon(
                onPressed: () {
                  Clipboard.setData(ClipboardData(text: rawText));
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('تم نسخ النص')),
                  );
                },
                icon: const Icon(Icons.copy_rounded, size: 18),
                label: const Text('نسخ النص', style: TextStyle(fontFamily: 'Cairo')),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _scanCard() async {
    final code = await Navigator.of(context).push<String>(
      MaterialPageRoute(builder: (_) => const QrScanScreen()),
    );
    if (code == null || !mounted) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text('رقم الكرت المقروء', textAlign: TextAlign.center, style: TextStyle(fontFamily: 'Cairo', fontWeight: FontWeight.bold)),
        content: Text(
          code,
          textAlign: TextAlign.center,
          style: const TextStyle(fontFamily: 'Cairo', fontSize: 18, fontWeight: FontWeight.w700, color: AppColors.primary, letterSpacing: 1),
        ),
        actionsAlignment: MainAxisAlignment.spaceEvenly,
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('إلغاء', style: TextStyle(fontFamily: 'Cairo')),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('تعبئة', style: TextStyle(fontFamily: 'Cairo')),
          ),
        ],
      ),
    );
    if (confirmed == true && mounted) {
      setState(() {
        _receiptCt.text = code;
        _suggested.remove('ref');
      });
    }
  }

  Widget _suggestedBadge(String field) {
    if (!_suggested.contains(field)) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(
              color: AppColors.primary.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: AppColors.primary.withValues(alpha: 0.3)),
            ),
            child: const Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.photo_camera_rounded, size: 12, color: AppColors.primary),
                SizedBox(width: 4),
                Text(
                  'مقترح من الإيصال — راجع قبل الإرسال',
                  style: TextStyle(fontFamily: 'Cairo', fontSize: 10, fontWeight: FontWeight.w600, color: AppColors.primary),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _submit() async {
    final raw = double.tryParse(_amountCt.text.trim().replaceAll(',', ''));
    if (raw == null || raw <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('أدخل مبلغاً صحيحاً'), backgroundColor: AppColors.accent),
      );
      return;
    }

    if (_selectedAccountId == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('اختر الحساب المصرفي المُراد التحويل إليه'), backgroundColor: AppColors.accent),
      );
      return;
    }

    if (_receiptCt.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('أدخل رقم الحوالة أو سند الإيداع'), backgroundColor: AppColors.accent),
      );
      return;
    }

    if (_senderNameCt.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('أدخل اسم المودع أو المرسل'), backgroundColor: AppColors.accent),
      );
      return;
    }

    if (_receiptImage == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('أرفق صورة سند الإيداع'), backgroundColor: AppColors.accent),
      );
      return;
    }

    setState(() => _loading = true);
    final err = await ref.read(walletProvider.notifier).topup(
          amount: raw,
          bankAccountId: _selectedAccountId,
          transferReceiptNumber: _receiptCt.text.trim(),
          senderName: _senderNameCt.text.trim(),
          receiptImage: _receiptImage,
        );
    if (!mounted) return;
    setState(() => _loading = false);
    if (err == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('تم طلب شحن الرصيد بنجاح ✅'), backgroundColor: AppColors.success),
      );
      context.go('/wallet');
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(err), backgroundColor: AppColors.accent),
      );
    }
  }

  Widget _buildAccounts(List<Map<String, dynamic>> accounts) {
    if (accounts.isEmpty) {
      return Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: AppColors.inputBg,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: AppColors.divider),
        ),
        child: const Row(
          children: [
            Icon(Icons.info_outline, color: AppColors.textGray),
            SizedBox(width: 10),
            Expanded(child: Text('لا توجد حسابات مصرفية مضافة حالياً.', style: TextStyle(fontFamily: 'Cairo', fontSize: 13, color: AppColors.textGray))),
          ],
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: accounts.map((a) {
        final id = a['id'];
        final isSelected = _selectedAccountId == id;
        return GestureDetector(
          onTap: () => setState(() => _selectedAccountId = id),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 200),
            margin: const EdgeInsets.only(bottom: 10),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: isSelected ? AppColors.primary.withValues(alpha: 0.08) : Colors.white,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: isSelected ? AppColors.primary : AppColors.divider, width: isSelected ? 2 : 1),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  isSelected ? Icons.radio_button_checked_rounded : Icons.radio_button_unchecked_rounded,
                  color: isSelected ? AppColors.primary : AppColors.textGray,
                  size: 22,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        a['owner_name']?.toString() ?? '',
                        style: const TextStyle(fontFamily: 'Cairo', fontSize: 14, fontWeight: FontWeight.bold, color: AppColors.textDark),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        a['bank_name']?.toString() ?? '',
                        style: const TextStyle(fontFamily: 'Cairo', fontSize: 13, color: AppColors.textGray),
                      ),
                      const SizedBox(height: 4),
                      Row(
                        children: [
                          const Text('رقم الحساب: ', style: TextStyle(fontFamily: 'Cairo', fontSize: 13, color: AppColors.textGray)),
                          Expanded(
                            child: Text(
                              a['account_number']?.toString() ?? '',
                              style: const TextStyle(fontFamily: 'Cairo', fontSize: 13, fontWeight: FontWeight.w600, color: AppColors.textDark),
                            ),
                          ),
                          InkWell(
                            borderRadius: BorderRadius.circular(8),
                            onTap: () {
                              final accountNumber = a['account_number']?.toString() ?? '';
                              if (accountNumber.isEmpty) return;
                              Clipboard.setData(ClipboardData(text: accountNumber));
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(content: Text('تم نسخ رقم الحساب')),
                              );
                            },
                            child: const Padding(
                              padding: EdgeInsets.all(4),
                              child: Icon(Icons.copy_rounded, size: 16, color: AppColors.primary),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      }).toList(),
    );
  }

  Widget _buildReceiptImage() {
    return GestureDetector(
      onTap: _showImageSourceSheet,
      child: Container(
        width: double.infinity,
        height: 160,
        decoration: BoxDecoration(
          color: AppColors.inputBg,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: AppColors.divider, width: 1.2),
        ),
        child: _receiptImage != null
            ? ClipRRect(
                borderRadius: BorderRadius.circular(16),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    Image.file(_receiptImage!, fit: BoxFit.cover),
                    Positioned(
                      top: 8,
                      left: 8,
                      child: GestureDetector(
                        onTap: () => setState(() => _receiptImage = null),
                        child: Container(
                          padding: const EdgeInsets.all(6),
                          decoration: const BoxDecoration(
                            color: Colors.black54,
                            shape: BoxShape.circle,
                          ),
                          child: const Icon(Icons.close_rounded, color: Colors.white, size: 18),
                        ),
                      ),
                    ),
                  ],
                ),
              )
            : Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: AppColors.primary.withValues(alpha: 0.08),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(Icons.add_photo_alternate_rounded, color: AppColors.primary, size: 32),
                  ),
                  const SizedBox(height: 10),
                  const Text(
                    'أرفق صورة سند الإيداع أو الحوالة',
                    style: TextStyle(fontFamily: 'Cairo', fontSize: 13, color: AppColors.textGray),
                  ),
                  const SizedBox(height: 4),
                  const Text(
                    'انقر للتصوير أو اختيار من المعرض',
                    style: TextStyle(fontFamily: 'Cairo', fontSize: 11, color: AppColors.textLight),
                  ),
                ],
              ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final accountsAsync = ref.watch(bankAccountsProvider);

    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        title: const Text('شحن الرصيد'),
        backgroundColor: Colors.white,
        foregroundColor: AppColors.textDark,
        elevation: 0,
        bottom: PreferredSize(preferredSize: const Size.fromHeight(1), child: Container(height: 1, color: AppColors.divider)),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                gradient: const LinearGradient(colors: [AppColors.primaryDark, AppColors.primary], begin: Alignment.topLeft, end: Alignment.bottomRight),
                borderRadius: BorderRadius.circular(20),
              ),
              child: const Row(
                children: [
                  Icon(Icons.info_outline_rounded, color: Colors.white70, size: 20),
                  SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'اختر الحساب المصرفي ثم أدخل المبلغ ورقم سند الإيداع أو الحوالة',
                      style: TextStyle(fontFamily: 'Cairo', fontSize: 13, color: Colors.white, height: 1.5),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 24),
            const Text('الحسابات المصرفية', style: TextStyle(fontFamily: 'Cairo', fontSize: 15, fontWeight: FontWeight.bold, color: AppColors.textDark)),
            const SizedBox(height: 12),
            accountsAsync.when(
              data: _buildAccounts,
              loading: () => const Center(child: Padding(padding: EdgeInsets.all(12), child: CircularProgressIndicator())),
              error: (_, __) => _buildAccounts([]),
            ),
            const SizedBox(height: 24),
            const Text('إيداع مبلغ الشحن', style: TextStyle(fontFamily: 'Cairo', fontSize: 15, fontWeight: FontWeight.bold, color: AppColors.textDark)),
            const SizedBox(height: 12),
            TextField(
              controller: _amountCt,
              keyboardType: TextInputType.number,
              onChanged: (_) => setState(() => _suggested.remove('amount')),
              decoration: const InputDecoration(
                labelText: 'المبلغ (ر.ي)',
                prefixIcon: Icon(Icons.attach_money_rounded),
              ),
            ),
            _suggestedBadge('amount'),
            const SizedBox(height: 20),
            const Text('بيانات التحويل', style: TextStyle(fontFamily: 'Cairo', fontSize: 15, fontWeight: FontWeight.bold, color: AppColors.textDark)),
            const SizedBox(height: 12),
            TextField(
              controller: _receiptCt,
              keyboardType: TextInputType.text,
              textInputAction: TextInputAction.next,
              onChanged: (_) => setState(() => _suggested.remove('ref')),
              decoration: InputDecoration(
                labelText: 'رقم الحوالة / رقم سند الإيداع المصرفي',
                prefixIcon: const Icon(Icons.receipt_long_rounded),
                suffixIcon: IconButton(
                  tooltip: 'مسح الكرت',
                  icon: const Icon(Icons.qr_code_scanner_rounded, color: AppColors.primary),
                  onPressed: _scanCard,
                ),
              ),
            ),
            _suggestedBadge('ref'),
            const SizedBox(height: 16),
            TextField(
              controller: _senderNameCt,
              keyboardType: TextInputType.text,
              textInputAction: TextInputAction.done,
              onChanged: (_) => setState(() => _suggested.remove('name')),
              decoration: const InputDecoration(
                labelText: 'اسم المودع / اسم المرسل',
                prefixIcon: Icon(Icons.person_outline_rounded),
              ),
            ),
            _suggestedBadge('name'),
            const SizedBox(height: 24),
            Row(
              children: [
                const Expanded(
                  child: Text('صورة سند الإيداع', style: TextStyle(fontFamily: 'Cairo', fontSize: 15, fontWeight: FontWeight.bold, color: AppColors.textDark)),
                ),
                TextButton.icon(
                  onPressed: _ocrLoading ? null : _readReceiptOcr,
                  icon: _ocrLoading
                      ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                      : const Icon(Icons.document_scanner_rounded, size: 18),
                  label: const Text('قراءة الإيصال', style: TextStyle(fontFamily: 'Cairo', fontSize: 13, fontWeight: FontWeight.w600)),
                  style: TextButton.styleFrom(foregroundColor: AppColors.primary),
                ),
              ],
            ),
            const SizedBox(height: 12),
            _buildReceiptImage(),
            const SizedBox(height: 32),
            AppButton(
              label: 'طلب الشحن',
              height: 56,
              fontSize: 17,
              isLoading: _loading,
              onPressed: _submit,
            ),
          ],
        ),
      ),
    );
  }
}
