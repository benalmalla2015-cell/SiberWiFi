import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../config/app_config.dart';

/// Release metadata served by GET /cyber/app/latest.
class AppUpdateInfo {
  final String versionName;
  final int versionCode;
  final String apkUrl;
  final String notes;
  final bool force;

  const AppUpdateInfo({
    required this.versionName,
    required this.versionCode,
    required this.apkUrl,
    required this.notes,
    required this.force,
  });
}

/// Sideloaded-APK update check: compares the server's latest
/// version_code with the build baked into this APK and shows the
/// update dialog — «تحديث الآن» hands the APK URL to the browser so
/// Android's package installer takes over.
class AppUpdateService {
  AppUpdateService._();

  static Future<AppUpdateInfo?> check() async {
    try {
      final dio = Dio(BaseOptions(
        baseUrl: AppConfig.baseUrl,
        connectTimeout: const Duration(seconds: 10),
        receiveTimeout: const Duration(seconds: 10),
      ));
      final res = await dio.get<Map<String, dynamic>>(
        '/cyber/app/latest',
        queryParameters: {'app': 'cyber_client_app'},
      );
      final d = res.data ?? const {};
      final latest = (d['version_code'] as num?)?.toInt() ?? 0;
      // Real installed build from the platform — a hardcoded constant
      // kept drifting out of sync with pubspec's +N.
      final installed =
          int.tryParse((await PackageInfo.fromPlatform()).buildNumber) ??
              AppConfig.appBuild;
      if (latest <= installed) return null;
      final url = d['apk_url']?.toString() ?? '';
      if (url.isEmpty) return null;
      return AppUpdateInfo(
        versionName: d['version_name']?.toString() ?? '',
        versionCode: latest,
        apkUrl: url,
        notes: d['notes']?.toString() ?? '',
        force: d['force'] == true,
      );
    } catch (_) {
      return null; // offline / server down — never block the app
    }
  }

  /// Fire-and-forget from screen init — swallows every failure.
  static Future<void> promptIfNeeded(BuildContext context) async {
    final info = await check();
    if (info == null || !context.mounted) return;
    await showDialog<void>(
      context: context,
      barrierDismissible: !info.force,
      builder: (ctx) => PopScope(
        canPop: !info.force,
        child: AlertDialog(
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          title: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: const Color(0xFF7C5CFF).withValues(alpha: 0.12),
                  shape: BoxShape.circle,
                ),
                child: const Icon(Icons.system_update_alt_rounded,
                    color: Color(0xFF7C5CFF), size: 22),
              ),
              const SizedBox(width: 10),
              const Expanded(
                child: Text('تحديث جديد متوفر',
                    style:
                        TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
              ),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('الإصدار ${info.versionName} جاهز الآن — حدّث للحصول '
                  'على أحدث المزايا والتحسينات.'),
              if (info.notes.isNotEmpty) ...[
                const SizedBox(height: 10),
                Text(info.notes,
                    style:
                        const TextStyle(fontSize: 12, color: Colors.black54)),
              ],
            ],
          ),
          actions: [
            if (!info.force)
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('لاحقاً'),
              ),
            FilledButton.icon(
              onPressed: () async {
                Navigator.pop(ctx);
                final uri = Uri.tryParse(info.apkUrl);
                if (uri != null) {
                  await launchUrl(uri,
                      mode: LaunchMode.externalApplication);
                }
              },
              icon: const Icon(Icons.download_rounded, size: 18),
              label: const Text('تحديث الآن'),
              style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFF7C5CFF)),
            ),
          ],
        ),
      ),
    );
  }
}
