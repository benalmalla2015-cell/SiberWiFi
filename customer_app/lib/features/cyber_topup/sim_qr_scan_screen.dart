import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../../core/theme/app_theme.dart';
import 'sim_qr_widget.dart';

/// QR reader for the grocery top-up flow. Recognises
/// `CYBER:74XXXXXXX` (what the subscriber's app renders) and bare
/// 74XXXXXXX codes; pops with the SIM number on the first valid hit.
class SimQrScanScreen extends StatefulWidget {
  const SimQrScanScreen({super.key});

  @override
  State<SimQrScanScreen> createState() => _SimQrScanScreenState();
}

class _SimQrScanScreenState extends State<SimQrScanScreen> {
  final _controller = MobileScannerController(
    detectionSpeed: DetectionSpeed.normal,
    formats: const [BarcodeFormat.qrCode],
  );
  bool _handled = false;
  String? _hint;

  void _onDetect(BarcodeCapture capture) {
    if (_handled) return;
    for (final barcode in capture.barcodes) {
      final raw = barcode.rawValue;
      if (raw == null) continue;
      final sim = CyberSimQr.parseSim(raw);
      if (sim != null) {
        _handled = true;
        _controller.stop();
        Navigator.of(context).pop(sim);
        return;
      }
      if (mounted && _hint == null) {
        setState(
          () => _hint = 'الرمز غير تابع لسايبرنت — المتوقع CYBER:1800XXXXX',
        );
      }
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        title: const Text('مسح رمز المشترك'),
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        elevation: 0,
      ),
      body: Stack(
        children: [
          MobileScanner(controller: _controller, onDetect: _onDetect),
          Center(
            child: Container(
              width: 240,
              height: 240,
              decoration: BoxDecoration(
                border: Border.all(color: AppColors.accent, width: 3),
                borderRadius: BorderRadius.circular(20),
              ),
            ),
          ),
          Positioned(
            bottom: 48,
            left: 24,
            right: 24,
            child: Text(
              _hint ?? 'وجّه الكاميرا نحو رمز QR في تطبيق سايبرنت لدى المشترك',
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontFamily: 'Cairo',
                fontSize: 14,
                color: Colors.white,
              ),
            ),
          ),
          if (_hint != null)
            Positioned(
              top: 12,
              left: 12,
              right: 12,
              child: Center(
                child: Chip(
                  backgroundColor: AppColors.error,
                  label: Text(
                    _hint!,
                    style: const TextStyle(
                      fontFamily: 'Cairo',
                      color: Colors.white,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
