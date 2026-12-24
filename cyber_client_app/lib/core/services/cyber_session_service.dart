import 'dart:async';
import 'dart:io';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';

import '../api/cyber_api.dart';
import '../models/models.dart';
import 'device_service.dart';
import 'subscriber_store.dart';

/// Lifecycle of the silent walled-garden session (RG-3).
enum CyberSessionPhase {
  /// Not on a WiFi network, or no enrolled subscriber — nothing to do.
  idle,

  /// Walled-garden mode: the API is reachable but the router has not
  /// opened the internet for this device (no/expired package, or the
  /// grant was revoked/failed).
  garden,

  /// A connect() request is in flight.
  connecting,

  /// The router granted this device's IP — full internet is open.
  connected,
}

/// Snapshot consumed by the home-screen badge.
@immutable
class CyberSessionStatus {
  const CyberSessionStatus({
    required this.phase,
    this.clientIp,
    this.ttlSec = 0,
  });

  final CyberSessionPhase phase;

  /// The WiFi IP last presented to the backend.
  final String? clientIp;

  /// Seconds the grant stays valid without a heartbeat (RG-2 TTL).
  final int ttlSec;
}

/// Silent auto-connect (RG-3): while the phone sits on a member
/// network's WiFi — where the walled garden only lets the API through —
/// this posts sim_no + device_id + the device's IP to
/// /cyber/session/connect; the backend adds the IP to the router's
/// cyber-auth address-list and the whole phone goes online. No portal,
/// no login screen — the enrolled device IS the credential.
///
/// A 60-second tick keeps the grant alive (heartbeat) and doubles as
/// the garden retry: when a package gets activated out-of-band (grocery
/// top-up), the next tick re-grants without the user touching anything.
/// WiFi changes re-attempt immediately via connectivity_plus.
///
/// Deliberately separate from the abandoned EAP/certificate path — this
/// service never touches wifi_profile.dart.
class CyberSessionService extends ChangeNotifier {
  CyberSessionService({CyberApi? api}) : _api = api ?? CyberApi();

  /// Shared instance; the home screen drives [start]/[stop]/[kick].
  static final CyberSessionService instance = CyberSessionService();

  /// Heartbeat cadence — comfortably inside the RG-2 grant TTL.
  static const heartbeatEvery = Duration(seconds: 60);

  /// Consecutive transport failures tolerated before dropping to
  /// [CyberSessionPhase.garden].
  static const maxFailures = 3;

  final CyberApi _api;

  CyberSessionStatus _status =
      const CyberSessionStatus(phase: CyberSessionPhase.idle);
  CyberSessionStatus get status => _status;

  Timer? _tick;
  Timer? _debounce;
  StreamSubscription<List<ConnectivityResult>>? _connSub;
  bool _started = false;
  bool _inFlight = false;
  int _failures = 0;
  String? _lastIp;

  /// Begins listening and attempts the first grant. Safe to call again
  /// after [kick]; re-reads the subscriber store on every attempt so a
  /// fresh enrolment needs no restart.
  Future<void> start() async {
    if (_started) return;
    _started = true;
    _connSub = Connectivity()
        .onConnectivityChanged
        .listen((_) => _scheduleAttempt());
    _tick = Timer.periodic(heartbeatEvery, (_) => _beat());
    await _attempt();
  }

  Future<void> stop() async {
    _started = false;
    _tick?.cancel();
    _debounce?.cancel();
    await _connSub?.cancel();
    _connSub = null;
  }

  /// App-resume poke — the WiFi may have changed while suspended.
  Future<void> kick() => _attempt();

  /// The device's current WiFi IPv4 — what the router sees and what the
  /// backend whitelists. Prefers RFC-1918 addresses; dart:io
  /// NetworkInterface needs no extra permission on Android.
  static Future<String?> localIpv4() async {
    try {
      final ifaces = await NetworkInterface.list(
        type: InternetAddressType.IPv4,
        includeLoopback: false,
      );
      String? fallback;
      for (final iface in ifaces) {
        for (final addr in iface.addresses) {
          final ip = addr.address;
          if (_isPrivate(ip)) return ip;
          fallback ??= ip;
        }
      }
      return fallback;
    } catch (_) {
      return null;
    }
  }

  static bool _isPrivate(String ip) =>
      ip.startsWith('10.') ||
      ip.startsWith('192.168.') ||
      RegExp(r'^172\.(1[6-9]|2\d|3[01])\.').hasMatch(ip);

  void _scheduleAttempt() {
    if (!_started) return;
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 600), _attempt);
  }

  /// Grants (or re-grants) the device on the current WiFi. Triggered on
  /// start, connectivity changes, app resume, and after package
  /// activation.
  Future<void> _attempt() async {
    if (!_started || _inFlight) return;
    _inFlight = true;
    try {
      final creds = await _credentials();
      if (creds == null) {
        _set(const CyberSessionStatus(phase: CyberSessionPhase.idle));
        return;
      }
      final ip = await _wifiIp();
      if (ip == null) {
        _lastIp = null;
        _set(const CyberSessionStatus(phase: CyberSessionPhase.idle));
        return;
      }
      // Same grant still standing — let the heartbeat renew it.
      if (_status.phase == CyberSessionPhase.connected && ip == _lastIp) {
        return;
      }
      _set(CyberSessionStatus(
          phase: CyberSessionPhase.connecting, clientIp: ip));
      final grant = await _api.sessionConnect(
          simNo: creds.simNo, deviceId: creds.deviceId, clientIp: ip);
      _lastIp = ip;
      _applyGrant(grant, ip);
    } catch (_) {
      _failed();
    } finally {
      _inFlight = false;
    }
  }

  /// Steady-state tick: heartbeat while connected, quiet re-grant while
  /// in the garden (a top-up can open the internet without user input).
  Future<void> _beat() async {
    if (!_started || _inFlight) return;
    _inFlight = true;
    try {
      final creds = await _credentials();
      final ip = await _wifiIp();
      if (creds == null || ip == null) {
        _lastIp = null;
        _set(const CyberSessionStatus(phase: CyberSessionPhase.idle));
        return;
      }
      if (ip != _lastIp || _status.phase == CyberSessionPhase.garden) {
        // Network moved under us, or we're gardening — re-grant.
        _inFlight = false;
        await _attempt();
        return;
      }
      final grant = await _api.sessionHeartbeat(
          simNo: creds.simNo, deviceId: creds.deviceId, clientIp: ip);
      _applyGrant(grant, ip);
    } catch (_) {
      _failed();
    } finally {
      _inFlight = false;
    }
  }

  void _applyGrant(SessionGrant grant, String ip) {
    _failures = 0;
    // Self-heal after an account renumbering: the backend resolves the
    // subscriber through the bound device and echoes the current sim_no;
    // persist it so every other call uses the new number.
    final resolved = grant.simNo;
    if (resolved != null) {
      unawaited(_adoptSimIfChanged(resolved));
    }
    _set(grant.granted
        ? CyberSessionStatus(
            phase: CyberSessionPhase.connected,
            clientIp: ip,
            ttlSec: grant.ttlSec,
          )
        : CyberSessionStatus(
            phase: CyberSessionPhase.garden, clientIp: ip));
  }

  void _failed() {
    _failures++;
    // While connecting, any failure lands us in the garden; while
    // connected, tolerate a couple of missed beats (flaky coverage)
    // before demoting.
    if (_status.phase == CyberSessionPhase.connecting ||
        _failures >= maxFailures) {
      _failures = 0;
      _set(CyberSessionStatus(
          phase: CyberSessionPhase.garden, clientIp: _lastIp));
    }
  }

  Future<void> _adoptSimIfChanged(String simNo) async {
    final stored = await SubscriberStore.simNo();
    if (stored != null && stored != simNo) {
      await SubscriberStore.updateSimNo(simNo);
    }
  }

  Future<bool> _onWifi() async {
    try {
      final results = await Connectivity().checkConnectivity();
      return results.contains(ConnectivityResult.wifi);
    } catch (_) {
      // Plugin unavailable (e.g. desktop tests) — let the IP decide.
      return true;
    }
  }

  Future<String?> _wifiIp() async => (await _onWifi()) ? await localIpv4() : null;

  Future<_Credentials?> _credentials() async {
    final simNo = await SubscriberStore.simNo();
    if (simNo == null) return null;
    final deviceId =
        await SubscriberStore.deviceId() ?? await DeviceService.deviceId();
    return _Credentials(simNo: simNo, deviceId: deviceId);
  }

  void _set(CyberSessionStatus next) {
    if (next.phase == _status.phase &&
        next.clientIp == _status.clientIp &&
        next.ttlSec == _status.ttlSec) {
      return;
    }
    _status = next;
    notifyListeners();
  }
}

class _Credentials {
  const _Credentials({required this.simNo, required this.deviceId});
  final String simNo;
  final String deviceId;
}
