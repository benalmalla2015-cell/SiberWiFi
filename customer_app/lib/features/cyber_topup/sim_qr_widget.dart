import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../core/theme/app_theme.dart';

/// CyberNet QR payload contract (shared with cyber_client_app):
/// a subscriber renders `CYBER:1800XXXXX`; the grocery's scanner
/// accepts that exact format plus any bare 9-digit number — legacy
/// 74XXXXXXX numbers keep working during the renumbering window.
class CyberSimQr {
  static const String simPrefix = '1800';
  static const int simLength = 9;
  static final RegExp simRegex = RegExp(r'^\d{9}$');

  static final RegExp _tagged = RegExp(r'^CYBER:(\d{9})$');
  static final RegExp _bare = RegExp(r'^(\d{9})$');

  /// The payload a subscriber's QR carries.
  static String payload(String simNo) => 'CYBER:$simNo';

  /// Returns the SIM number embedded in [raw], or null when the
  /// payload is not a CyberNet code.
  static String? parseSim(String raw) {
    final text = raw.trim();
    final digits =
        _tagged.firstMatch(text)?.group(1) ?? _bare.firstMatch(text)?.group(1);
    if (digits == null || !simRegex.hasMatch(digits)) return null;
    return digits;
  }
}

/// Renders a subscriber's QR (`CYBER:74XXXXXXX`). Used by the testing
/// sheet below and reusable anywhere a sim QR preview is needed.
class SimQrWidget extends StatelessWidget {
  final String simNo;
  final double size;
  const SimQrWidget({super.key, required this.simNo, this.size = 200});

  @override
  Widget build(BuildContext context) {
    return QrImageView(
      data: CyberSimQr.payload(simNo),
      version: QrVersions.auto,
      size: size,
      backgroundColor: Colors.white,
    );
  }
}

/// Testing helper — a bottom sheet that generates a subscriber QR on
/// the fly so the grocery's scan path can be exercised without a second
/// device running the cyber client app.
class SimQrGeneratorSheet extends StatefulWidget {
  const SimQrGeneratorSheet({super.key, this.initialSim = ''});

  final String initialSim;

  static Future<void> show(BuildContext context, {String initialSim = ''}) {
    return showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.of(context).viewInsets.bottom,
        ),
        child: SimQrGeneratorSheet(initialSim: initialSim),
      ),
    );
  }

  @override
  State<SimQrGeneratorSheet> createState() => _SimQrGeneratorSheetState();
}

class _SimQrGeneratorSheetState extends State<SimQrGeneratorSheet> {
  late final TextEditingController _sim =
      TextEditingController(text: widget.initialSim);

  @override
  void dispose() {
    _sim.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final sim = _sim.text.trim();
    final valid = CyberSimQr.simRegex.hasMatch(sim);
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 40,
            height: 4,
            decoration: BoxDecoration(
              color: AppColors.divider,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          const SizedBox(height: 14),
          const Text(
            'توليد QR لشريحة (للاختبار)',
            style: TextStyle(
              fontFamily: 'Cairo',
              fontSize: 16,
              fontWeight: FontWeight.bold,
              color: AppColors.textDark,
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _sim,
            keyboardType: TextInputType.number,
            textDirection: TextDirection.ltr,
            textAlign: TextAlign.center,
            maxLength: CyberSimQr.simLength,
            inputFormatters: [
              FilteringTextInputFormatter.digitsOnly,
              LengthLimitingTextInputFormatter(CyberSimQr.simLength),
            ],
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(
              hintText: '${CyberSimQr.simPrefix}XXXXX',
              counterText: '',
            ),
          ),
          const SizedBox(height: 10),
          if (valid)
            SimQrWidget(simNo: sim, size: 220)
          else
            const Padding(
              padding: EdgeInsets.all(24),
              child: Text(
                'أدخل 9 أرقام تبدأ بـ ${CyberSimQr.simPrefix} لعرض الرمز',
                style: TextStyle(fontFamily: 'Cairo', color: AppColors.textGray),
              ),
            ),
          if (valid)
            Text(
              CyberSimQr.payload(sim),
              style: const TextStyle(
                fontFamily: 'Cairo',
                fontSize: 12,
                color: AppColors.textGray,
              ),
            ),
        ],
      ),
    );
  }
}
