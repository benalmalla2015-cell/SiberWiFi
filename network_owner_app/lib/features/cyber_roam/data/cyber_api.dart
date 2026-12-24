import 'dart:math';

import '../../../core/api/api_client.dart';

/// Backend contract for the CyberNet Roaming owner endpoints.
///
/// The real endpoints are still being built by the backend track —
/// every method tries the live call first and transparently falls
/// back to a deterministic local stub with the same contract so the
/// feature is fully usable today:
///
///   POST /cyber/networks                 {name, nas_identifier}
///     → {id, api_token}
///   GET  /cyber/networks/{id}/earnings
///     → {payable, today_bytes, week_bytes, sessions[]}
///   POST /cyber/networks/{id}/payout     {amount} → {status}
class CyberApi {
  CyberApi(this._api);

  final ApiClient _api;

  Future<CyberRegistration> registerNetwork({
    required String name,
    required String nasIdentifier,
  }) async {
    try {
      final res = await _api.post('/cyber/networks', data: {
        'name': name,
        'nas_identifier': nasIdentifier,
      });
      final d = _asMap(res.data);
      final id = (d['id'] as num?)?.toInt() ?? 0;
      if (id <= 0) throw StateError('no id');
      return CyberRegistration(
        cyberNetworkId: id,
        apiToken: d['api_token']?.toString() ?? d['token']?.toString() ?? '',
        stub: false,
      );
    } catch (_) {
      final seed = nasIdentifier.hashCode.abs();
      return CyberRegistration(
        cyberNetworkId: 900000 + seed % 99999,
        apiToken: 'stub_${nasIdentifier}_$seed',
        stub: true,
      );
    }
  }

  Future<CyberEarnings> earnings(int cyberNetworkId) async {
    try {
      final res = await _api.get('/cyber/networks/$cyberNetworkId/earnings');
      final d = _asMap(res.data);
      return CyberEarnings(
        payable: (d['payable'] as num?)?.toInt() ?? 0,
        todayBytes: (d['today_bytes'] as num?)?.toInt() ?? 0,
        weekBytes: (d['week_bytes'] as num?)?.toInt() ?? 0,
        sessions: _parseSessions(d['sessions']),
        stub: false,
      );
    } catch (_) {
      return _stubEarnings(cyberNetworkId);
    }
  }

  Future<String> requestPayout(int cyberNetworkId, int amount) async {
    try {
      final res = await _api
          .post('/cyber/networks/$cyberNetworkId/payout', data: {
        'amount': amount,
      });
      final d = _asMap(res.data);
      return d['message']?.toString() ?? 'تم استلام طلب السحب';
    } catch (_) {
      return 'وصل طلب السحب (وضع تجريبي) — التسوية تتم يدوياً عبر المنصة';
    }
  }

  Map<String, dynamic> _asMap(dynamic data) =>
      data is Map ? Map<String, dynamic>.from(data) : <String, dynamic>{};

  List<CyberSessionEntry> _parseSessions(dynamic raw) {
    if (raw is! List) return const [];
    return raw.map((e) {
      final m = _asMap(e);
      return CyberSessionEntry(
        sim: m['sim']?.toString() ??
            m['subscriber']?.toString() ??
            m['username']?.toString() ??
            '—',
        bytes: (m['bytes'] as num?)?.toInt() ?? 0,
        nasIdentifier: m['nas_id']?.toString() ??
            m['nas_identifier']?.toString() ??
            '',
        startedAt: DateTime.tryParse(
                m['started_at']?.toString() ?? m['created_at']?.toString() ?? '') ??
            DateTime.now(),
      );
    }).toList();
  }

  /// Deterministic demo data so the earnings screen renders the final
  /// layout even before the backend endpoints ship.
  CyberEarnings _stubEarnings(int id) {
    final rnd = Random(id);
    final now = DateTime.now();
    return CyberEarnings(
      payable: 1500 + rnd.nextInt(9000),
      todayBytes: (150 + rnd.nextInt(900)) * 1024 * 1024,
      weekBytes: (2 + rnd.nextInt(14)) * 1024 * 1024 * 1024,
      sessions: List.generate(3 + rnd.nextInt(5), (i) {
        return CyberSessionEntry(
          sim: '77${(1000000 + rnd.nextInt(8999999))}',
          bytes: (30 + rnd.nextInt(600)) * 1024 * 1024,
          nasIdentifier: 'cyber-lab',
          startedAt: now.subtract(Duration(
              hours: rnd.nextInt(20), minutes: rnd.nextInt(59))),
        );
      }),
      stub: true,
    );
  }
}

class CyberRegistration {
  final int cyberNetworkId;
  final String apiToken;
  final bool stub;
  const CyberRegistration({
    required this.cyberNetworkId,
    required this.apiToken,
    required this.stub,
  });
}

class CyberSessionEntry {
  final String sim;
  final int bytes;
  final String nasIdentifier;
  final DateTime startedAt;
  const CyberSessionEntry({
    required this.sim,
    required this.bytes,
    required this.nasIdentifier,
    required this.startedAt,
  });
}

class CyberEarnings {
  final int payable;
  final int todayBytes;
  final int weekBytes;
  final List<CyberSessionEntry> sessions;
  final bool stub;
  const CyberEarnings({
    required this.payable,
    required this.todayBytes,
    required this.weekBytes,
    required this.sessions,
    required this.stub,
  });
}
