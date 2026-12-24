import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// Persisted result of a successful "انضم لسايبرنت" run for one network.
/// Keyed by the local network id so each network card tracks its own
/// join state independently.
class CyberJoinState {
  final String networkKey;
  final String networkName;
  final int cyberNetworkId;
  final String apiToken;
  final String nasIdentifier;
  final String routerId;
  final String routerName;
  final String lanIface;
  final DateTime joinedAt;
  final bool stubBackend;
  final int rulesAdded;

  const CyberJoinState({
    required this.networkKey,
    required this.networkName,
    required this.cyberNetworkId,
    required this.apiToken,
    required this.nasIdentifier,
    required this.routerId,
    required this.routerName,
    required this.lanIface,
    required this.joinedAt,
    required this.stubBackend,
    required this.rulesAdded,
  });

  Map<String, dynamic> toJson() => {
        'networkKey': networkKey,
        'networkName': networkName,
        'cyberNetworkId': cyberNetworkId,
        'apiToken': apiToken,
        'nasIdentifier': nasIdentifier,
        'routerId': routerId,
        'routerName': routerName,
        'lanIface': lanIface,
        'joinedAt': joinedAt.toIso8601String(),
        'stubBackend': stubBackend,
        'rulesAdded': rulesAdded,
      };

  factory CyberJoinState.fromJson(Map<String, dynamic> j) => CyberJoinState(
        networkKey: j['networkKey']?.toString() ?? '',
        networkName: j['networkName']?.toString() ?? '',
        cyberNetworkId: (j['cyberNetworkId'] as num?)?.toInt() ?? 0,
        apiToken: j['apiToken']?.toString() ?? '',
        nasIdentifier: j['nasIdentifier']?.toString() ?? '',
        routerId: j['routerId']?.toString() ?? '',
        routerName: j['routerName']?.toString() ?? '',
        lanIface: j['lanIface']?.toString() ?? '',
        joinedAt: DateTime.tryParse(j['joinedAt']?.toString() ?? '') ??
            DateTime.now(),
        stubBackend: j['stubBackend'] == true,
        rulesAdded: (j['rulesAdded'] as num?)?.toInt() ?? 0,
      );
}

class CyberJoinStore {
  static const _key = 'cyber_join_v1';

  static Future<Map<String, CyberJoinState>> _loadAll() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_key);
      if (raw == null || raw.isEmpty) return {};
      final map = jsonDecode(raw) as Map;
      return map.map((k, v) => MapEntry(
          k.toString(),
          CyberJoinState.fromJson(Map<String, dynamic>.from(v as Map))));
    } catch (_) {
      return {};
    }
  }

  static Future<CyberJoinState?> load(String networkKey) async =>
      (await _loadAll())[networkKey];

  static Future<void> save(CyberJoinState state) async {
    final all = await _loadAll();
    all[state.networkKey] = state;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
        _key, jsonEncode(all.map((k, v) => MapEntry(k, v.toJson()))));
  }

  static Future<void> remove(String networkKey) async {
    final all = await _loadAll();
    all.remove(networkKey);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
        _key, jsonEncode(all.map((k, v) => MapEntry(k, v.toJson()))));
  }
}
