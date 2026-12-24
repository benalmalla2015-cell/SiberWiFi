/// API models for the CyberNet client app (CYB-05). All shapes mirror
/// the live contracts in backend routes/cyber/*.php + the shared
/// governorates endpoints consumed read-only from routes/api.php.
library;

class Region {
  const Region({required this.id, required this.name, this.type});
  final int id;
  final String name;
  final String? type; // north | south — drives the region's currency

  factory Region.fromJson(Map<String, dynamic> j) => Region(
        id: j['id'] as int,
        name: (j['name'] ?? '').toString(),
        type: j['type']?.toString(),
      );
}

class Governorate {
  const Governorate({required this.id, required this.name, this.region});
  final int id;
  final String name;
  final String? region;

  factory Governorate.fromJson(Map<String, dynamic> j) => Governorate(
        id: j['id'] as int,
        name: (j['name'] ?? '').toString(),
        region: j['region']?.toString(),
      );
}

class District {
  const District({required this.id, required this.name});
  final int id;
  final String name;

  factory District.fromJson(Map<String, dynamic> j) => District(
        id: j['id'] as int,
        name: (j['name'] ?? '').toString(),
      );
}

/// Response of POST /cyber/register — the issued SIM number.
class SimIssue {
  const SimIssue({required this.simNo, required this.fullName, required this.status});
  final String simNo;
  final String fullName;
  final String status;

  factory SimIssue.fromJson(Map<String, dynamic> j) {
    final d = j['data'] as Map<String, dynamic>;
    return SimIssue(
      simNo: d['sim_no'].toString(),
      fullName: (d['full_name'] ?? '').toString(),
      status: (d['status'] ?? '').toString(),
    );
  }
}

class CyberPackage {
  const CyberPackage({
    required this.id,
    required this.name,
    required this.nameAr,
    required this.durationDays,
    required this.dataLimitGb,
    required this.price,
    this.rateLimit,
  });
  final int id;
  final String name;
  final String nameAr;
  final int durationDays;
  final double? dataLimitGb;
  final double price;
  final String? rateLimit;

  factory CyberPackage.fromJson(Map<String, dynamic> j) => CyberPackage(
        id: j['id'] as int,
        name: (j['name'] ?? '').toString(),
        nameAr: (j['name_ar'] ?? j['name'] ?? '').toString(),
        durationDays: j['duration_days'] as int? ?? 0,
        dataLimitGb: (j['data_limit_gb'] as num?)?.toDouble(),
        price: (j['price'] as num?)?.toDouble() ?? 0,
        rateLimit: j['rate_limit']?.toString(),
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'name_ar': nameAr,
        'duration_days': durationDays,
        'data_limit_gb': dataLimitGb,
        'price': price,
        'rate_limit': rateLimit,
      };
}

/// Active subscription as returned by /cyber/subscriptions*.
class SubscriptionInfo {
  const SubscriptionInfo({
    required this.id,
    required this.packageId,
    this.startsAt,
    this.endsAt,
    this.dataLimitBytes,
    required this.consumedBytes,
    required this.status,
    this.packageName,
    this.price,
  });
  final int id;
  final int packageId;
  final DateTime? startsAt;
  final DateTime? endsAt;
  final int? dataLimitBytes;
  final int consumedBytes;
  final String status;
  final String? packageName;
  final double? price;

  int? get remainingBytes =>
      dataLimitBytes == null ? null : (dataLimitBytes! - consumedBytes).clamp(0, dataLimitBytes!);

  double get usedFraction => (dataLimitBytes == null || dataLimitBytes == 0)
      ? 0
      : (consumedBytes / dataLimitBytes!).clamp(0.0, 1.0);

  int? get daysLeft =>
      endsAt?.difference(DateTime.now()).inDays.clamp(0, 9999);

  factory SubscriptionInfo.fromJson(Map<String, dynamic> j) => SubscriptionInfo(
        id: j['id'] as int? ?? 0,
        packageId: j['package_id'] as int? ?? 0,
        startsAt: DateTime.tryParse(j['starts_at']?.toString() ?? ''),
        endsAt: DateTime.tryParse(j['ends_at']?.toString() ?? ''),
        dataLimitBytes: (j['data_limit_bytes'] as num?)?.toInt(),
        consumedBytes: (j['consumed_bytes'] as num?)?.toInt() ?? 0,
        status: (j['status'] ?? '').toString(),
        packageName: j['package_name']?.toString(),
        price: (j['price'] as num?)?.toDouble(),
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'package_id': packageId,
        'starts_at': startsAt?.toIso8601String(),
        'ends_at': endsAt?.toIso8601String(),
        'data_limit_bytes': dataLimitBytes,
        'consumed_bytes': consumedBytes,
        'status': status,
        'package_name': packageName,
        'price': price,
      };
}

/// Wallet + active subscription — GET /cyber/subscriptions/current.
class SubscriberStatus {
  const SubscriberStatus(
      {required this.balance, this.subscription, this.speedTier});
  final double balance;
  final SubscriptionInfo? subscription;

  /// Subscriber-chosen cap ('2g'..'5g', null → uncapped). Enforced by a
  /// per-IP simple queue the roam-pull writes on the owner's MikroTik.
  final String? speedTier;

  factory SubscriberStatus.fromJson(Map<String, dynamic> j) =>
      SubscriberStatus(
        balance: (j['balance'] as num?)?.toDouble() ?? 0,
        subscription: j['subscription'] == null
            ? null
            : SubscriptionInfo.fromJson(
                Map<String, dynamic>.from(j['subscription'] as Map)),
        speedTier: j['speed_tier'] as String?,
      );

  Map<String, dynamic> toJson() => {
        'balance': balance,
        'subscription': subscription?.toJson(),
        'speed_tier': speedTier,
      };
}

/// Reply of POST /cyber/session/connect|heartbeat (RG-3 client side of
/// the RG-2 contract): `{granted, ttl_sec}` — granted=true means the
/// network's router opened full internet for the device's IP.
class SessionGrant {
  const SessionGrant({required this.granted, this.ttlSec = 0, this.simNo});
  final bool granted;
  final int ttlSec;

  /// Authoritative sim_no echoed by the backend — carries the new
  /// number after an account renumbering so the client self-heals.
  final String? simNo;

  factory SessionGrant.fromJson(Map<String, dynamic> j) => SessionGrant(
        granted: j['granted'] == true,
        ttlSec: (j['ttl_sec'] as num?)?.toInt() ?? 0,
        simNo: j['sim_no']?.toString(),
      );
}

// ---------- activity log ----------

class TopupRecord {
  const TopupRecord({required this.amount, required this.status, this.at});
  final double amount;
  final String status;
  final DateTime? at;

  factory TopupRecord.fromJson(Map<String, dynamic> j) => TopupRecord(
        amount: (j['amount'] as num?)?.toDouble() ?? 0,
        status: (j['status'] ?? '').toString(),
        at: DateTime.tryParse(j['created_at']?.toString() ?? ''),
      );
}

class SessionRecord {
  const SessionRecord({
    this.host,
    this.startedAt,
    this.lastSeenAt,
    required this.totalOctets,
    required this.status,
  });
  final String? host;
  final DateTime? startedAt;
  final DateTime? lastSeenAt;
  final int totalOctets;
  final String status;

  factory SessionRecord.fromJson(Map<String, dynamic> j) => SessionRecord(
        host: j['nas_identifier']?.toString(),
        startedAt: DateTime.tryParse(j['started_at']?.toString() ?? ''),
        lastSeenAt: DateTime.tryParse(j['last_seen_at']?.toString() ?? ''),
        totalOctets: (j['total_octets'] as num?)?.toInt() ?? 0,
        status: (j['status'] ?? '').toString(),
      );
}

class ActivityData {
  const ActivityData({
    required this.topups,
    required this.subscriptions,
    required this.sessions,
  });
  final List<TopupRecord> topups;
  final List<SubscriptionInfo> subscriptions;
  final List<SessionRecord> sessions;

  factory ActivityData.fromJson(Map<String, dynamic> j) {
    final d = j['data'] as Map<String, dynamic>;
    List<T> list<T>(String key, T Function(Map<String, dynamic>) f) =>
        ((d[key] as List?) ?? [])
            .map((e) => f(Map<String, dynamic>.from(e as Map)))
            .toList();
    return ActivityData(
      topups: list('topups', TopupRecord.fromJson),
      subscriptions: list('subscriptions', SubscriptionInfo.fromJson),
      sessions: list('sessions', SessionRecord.fromJson),
    );
  }
}

/// Human bytes formatter — the recurring «0.00 جيجا» bug was GB-only
/// formatting on sub-GB packages. Below 1 GB we render م.ب (MB);
/// at/above 1 GB, ج.ب — always with a meaningful value.
String formatBytes(int bytes) {
  if (bytes <= 0) return '0 م.ب';
  const gb = 1024 * 1024 * 1024;
  const mb = 1024 * 1024;
  if (bytes >= gb) {
    final v = bytes / gb;
    final s = v == v.roundToDouble()
        ? v.toStringAsFixed(0)
        : v.toStringAsFixed(v < 10 ? 1 : 0);
    return '$s ج.ب';
  }
  final v = bytes / mb;
  final s = v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(1);
  return '$s م.ب';
}
