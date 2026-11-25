import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import '../../../../core/theme/app_theme.dart';
import '../../data/assistant_service.dart';

/// «قراءة إيصال» — opens from the assistant composer. Picks a receipt
/// image, sends it to /api/ai/ocr, then shows the parsed fields with
/// copy buttons (PLAN §3 safe alternative: zero touch on existing forms —
/// the owner copies what they need into the transfer form).
class OcrAssistSheet extends ConsumerStatefulWidget {
  const OcrAssistSheet({super.key});

  static Future<void> show(BuildContext context) {
    return showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => const OcrAssistSheet(),
    );
  }

  @override
  ConsumerState<OcrAssistSheet> createState() => _OcrAssistSheetState();
}

class _OcrAssistSheetState extends ConsumerState<OcrAssistSheet> {
  bool _loading = false;
  String? _error;
  OcrResult? _result;

  Future<void> _pickAndRead(ImageSource source) async {
    final picked = await ImagePicker()
        .pickImage(source: source, imageQuality: 80, maxWidth: 1400);
    if (picked == null) return;
    setState(() {
      _loading = true;
      _error = null;
      _result = null;
    });
    try {
      final result =
          await ref.read(assistantServiceProvider).readReceipt(picked.path);
      if (mounted) setState(() => _result = result);
    } catch (e) {
      if (mounted) {
        setState(() => _error =
            e is AssistantDisabledException || e.toString().isEmpty
                ? 'قارئ الإيصالات غير متاح حالياً'
                : e.toString());
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _copy(String label, String value) {
    Clipboard.setData(ClipboardData(text: value));
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('نُسخ $label'),
        duration: const Duration(seconds: 1),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(
        left: 20,
        right: 20,
        top: 20,
        bottom: MediaQuery.of(context).viewInsets.bottom + 24,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Row(
            children: [
              Icon(Icons.receipt_long_outlined, color: AppColors.primary),
              SizedBox(width: 8),
              Text(
                'قراءة إيصال بالذكاء الاصطناعي',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
              ),
            ],
          ),
          const SizedBox(height: 6),
          const Text(
            'صوّر الإيصال وانسخ القيم المقترحة — راجعها دائماً قبل الاعتماد',
            style: TextStyle(fontSize: 12, color: AppColors.textGray),
          ),
          const SizedBox(height: 16),
          if (_loading)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 28),
              child: Center(
                child: CircularProgressIndicator(color: AppColors.primary),
              ),
            )
          else if (_result == null) ...[
            Row(
              children: [
                Expanded(
                  child: _SourceButton(
                    icon: Icons.photo_camera_outlined,
                    label: 'الكاميرا',
                    onTap: () => _pickAndRead(ImageSource.camera),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: _SourceButton(
                    icon: Icons.photo_library_outlined,
                    label: 'المعرض',
                    onTap: () => _pickAndRead(ImageSource.gallery),
                  ),
                ),
              ],
            ),
          ] else ...[
            _FieldRow(
              label: 'المبلغ',
              value: _result!.amount,
              suggested: _result!.amount != null,
              onCopy: (v) => _copy('المبلغ', v),
            ),
            _FieldRow(
              label: 'رقم السند / الحوالة',
              value: _result!.reference,
              suggested: _result!.reference != null,
              onCopy: (v) => _copy('رقم السند', v),
            ),
            _FieldRow(
              label: 'اسم المُرسِل',
              value: _result!.senderName,
              suggested: _result!.senderName != null,
              onCopy: (v) => _copy('الاسم', v),
            ),
            if (_result!.rawText.isNotEmpty) ...[
              const SizedBox(height: 10),
              Container(
                constraints: const BoxConstraints(maxHeight: 140),
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: AppColors.inputBg,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: SingleChildScrollView(
                  child: Text(
                    _result!.rawText,
                    textDirection: TextDirection.rtl,
                    style: const TextStyle(
                        fontSize: 11, color: AppColors.textGray, height: 1.5),
                  ),
                ),
              ),
            ],
            const SizedBox(height: 12),
            TextButton.icon(
              onPressed: () => setState(() => _result = null),
              icon: const Icon(Icons.refresh, size: 18),
              label: const Text('قراءة إيصال آخر'),
            ),
          ],
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(
                _error!,
                textAlign: TextAlign.center,
                style: const TextStyle(color: AppColors.accent, fontSize: 13),
              ),
            ),
        ],
      ),
    );
  }
}

class _SourceButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  const _SourceButton(
      {required this.icon, required this.label, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return OutlinedButton.icon(
      onPressed: onTap,
      icon: Icon(icon),
      label: Text(label),
      style: OutlinedButton.styleFrom(
        padding: const EdgeInsets.symmetric(vertical: 14),
      ),
    );
  }
}

class _FieldRow extends StatelessWidget {
  final String label;
  final String? value;
  final bool suggested;
  final void Function(String) onCopy;

  const _FieldRow({
    required this.label,
    required this.value,
    required this.suggested,
    required this.onCopy,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border.all(color: AppColors.divider),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(label,
                        style: const TextStyle(
                            fontSize: 11, color: AppColors.textGray)),
                    if (suggested) ...[
                      const SizedBox(width: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 6, vertical: 1),
                        decoration: BoxDecoration(
                          color: AppColors.warning.withValues(alpha: 0.15),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: const Text('مقترح',
                            style: TextStyle(
                                fontSize: 9, color: AppColors.warning)),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  value ?? 'لم يُقرأ',
                  textDirection: TextDirection.rtl,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: value != null
                        ? AppColors.textDark
                        : AppColors.textLight,
                  ),
                ),
              ],
            ),
          ),
          if (value != null)
            IconButton(
              onPressed: () => onCopy(value!),
              icon: const Icon(Icons.copy_rounded,
                  size: 18, color: AppColors.primary),
              tooltip: 'نسخ',
            ),
        ],
      ),
    );
  }
}
