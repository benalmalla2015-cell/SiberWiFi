import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../models/models.dart';

/// Local persistence of the issued SIM identity. The subscriber has no
/// account — what lives here is all the app needs to act as the device.
class SubscriberStore {
  static const _kSimNo = 'sim_no';
  static const _kFullName = 'full_name';
  static const _kDeviceId = 'device_id';
  static const _kWifiSuggested = 'wifi_suggested';

  static Future<void> write(String key, String value) async {
    final p = await SharedPreferences.getInstance();
    await p.setString(key, value);
  }

  static Future<String?> read(String key) async {
    final p = await SharedPreferences.getInstance();
    return p.getString(key);
  }

  static Future<void> saveSubscriber({
    required String simNo,
    required String fullName,
    required String deviceId,
  }) async {
    final p = await SharedPreferences.getInstance();
    await p.setString(_kSimNo, simNo);
    await p.setString(_kFullName, fullName);
    await p.setString(_kDeviceId, deviceId);
  }

  static Future<String?> simNo() async => read(_kSimNo);

  /// Adopt the server-authoritative number after a renumbering —
  /// keeps every stored credential consistent without full re-save.
  static Future<void> updateSimNo(String simNo) async =>
      write(_kSimNo, simNo);
  static Future<String?> fullName() async => read(_kFullName);
  static Future<String?> deviceId() async => read(_kDeviceId);

  static Future<bool> wifiSuggested() async {
    final p = await SharedPreferences.getInstance();
    return p.getBool(_kWifiSuggested) ?? false;
  }

  static Future<void> setWifiSuggested(bool v) async {
    final p = await SharedPreferences.getInstance();
    await p.setBool(_kWifiSuggested, v);
  }

  // ---------- offline snapshot ----------
  // The wallet/subscription/packages state is cached after every
  // successful refresh so the whole home UI keeps rendering when the
  // phone loses connectivity (e.g. between router pulls).

  static const _kStatus = 'cached_status';
  static const _kPackages = 'cached_packages';
  static const _kCacheAt = 'cached_at';

  static Future<void> saveSnapshot({
    SubscriberStatus? status,
    List<CyberPackage>? packages,
  }) async {
    final p = await SharedPreferences.getInstance();
    if (status != null) {
      await p.setString(_kStatus, jsonEncode(status.toJson()));
    }
    if (packages != null) {
      await p.setString(
          _kPackages, jsonEncode(packages.map((e) => e.toJson()).toList()));
    }
    await p.setInt(_kCacheAt, DateTime.now().millisecondsSinceEpoch);
  }

  static Future<SubscriberStatus?> cachedStatus() async {
    final p = await SharedPreferences.getInstance();
    final raw = p.getString(_kStatus);
    if (raw == null) return null;
    try {
      return SubscriberStatus.fromJson(
          Map<String, dynamic>.from(jsonDecode(raw) as Map));
    } catch (_) {
      return null;
    }
  }

  static Future<List<CyberPackage>?> cachedPackages() async {
    final p = await SharedPreferences.getInstance();
    final raw = p.getString(_kPackages);
    if (raw == null) return null;
    try {
      return (jsonDecode(raw) as List)
          .map((e) =>
              CyberPackage.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList();
    } catch (_) {
      return null;
    }
  }

  /// When the snapshot was taken — drives the «بيانات محفوظة» hint.
  static Future<DateTime?> cachedAt() async {
    final p = await SharedPreferences.getInstance();
    final ms = p.getInt(_kCacheAt);
    return ms == null ? null : DateTime.fromMillisecondsSinceEpoch(ms);
  }

  /// For manual re-enrolment (testing / device change by ops).
  static Future<void> clear() async {
    final p = await SharedPreferences.getInstance();
    await p.remove(_kSimNo);
    await p.remove(_kFullName);
    await p.remove(_kDeviceId);
    await p.remove(_kWifiSuggested);
    await p.remove(_kStatus);
    await p.remove(_kPackages);
    await p.remove(_kCacheAt);
  }
}
