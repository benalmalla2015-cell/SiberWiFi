import '../../mikrotik/data/router_model.dart';
import '../../mikrotik/data/router_os_service.dart';

import 'cyber_template.dart';

class CyberJoinOutcome {
  final int rulesAdded;
  final int cyberFilters;
  final int gardenHosts;

  const CyberJoinOutcome({
    required this.rulesAdded,
    required this.cyberFilters,
    required this.gardenHosts,
  });
}

/// Runs the «انضم لسايبرنت» injection against the owner's router over
/// the existing RouterOsService — connects once, pushes the
/// walled-garden ruleset idempotently, then verifies the cyber-*
/// footprint on the device.
class CyberJoinService {
  /// Bridge/interface names usable as the LAN side. Bridges first —
  /// the lab router serves clients on `bridge-lab`; a router without
  /// bridges falls back to its remaining ethernet/wlan interfaces.
  static Future<List<String>> detectLanInterfaces(
      MikrotikRouterConfig cfg) async {
    final svc = await RouterOsService.connect(cfg);
    try {
      final names = <String>[];
      final bridges = await svc.table('/interface/bridge',
          proplist: 'name,disabled');
      for (final b in bridges) {
        final disabled = b['disabled'] == 'true' || b['disabled'] == 'yes';
        final name = b['name'] ?? '';
        if (!disabled && name.isNotEmpty) names.add(name);
      }
      if (names.isNotEmpty) return names;
      final ifaces = await svc.table('/interface',
          proplist: 'name,type,disabled,running');
      for (final i in ifaces) {
        final disabled = i['disabled'] == 'true' || i['disabled'] == 'yes';
        final name = i['name'] ?? '';
        if (!disabled && name.isNotEmpty) names.add(name);
      }
      return names;
    } finally {
      svc.close();
    }
  }

  /// Counts the cyber-* footprint currently on the router (filter
  /// rules + garden hosts). Used by the status chip re-check.
  static Future<CyberJoinOutcome> verify(MikrotikRouterConfig cfg) async {
    final svc = await RouterOsService.connect(cfg);
    try {
      return await _verify(svc);
    } finally {
      svc.close();
    }
  }

  /// Pushes the walled-garden ruleset. Returns the verified counts.
  /// Idempotent — re-running skips rules already present by comment.
  static Future<CyberJoinOutcome> pushWalledGarden({
    required MikrotikRouterConfig cfg,
    required String lanIface,
    void Function(String step)? onProgress,
  }) async {
    final svc = await RouterOsService.connect(cfg);
    try {
      onProgress?.call('قراءة قواعد الفايروول الحالية…');
      final rules = CyberTemplate.build(
        lanIface: lanIface,
        apiHosts: CyberTemplate.apiHosts(),
      );

      final existingFilters = await svc.table('/ip/firewall/filter',
          proplist: 'comment');
      final filterComments = existingFilters
          .map((r) => r['comment'] ?? '')
          .where((c) => c.isNotEmpty)
          .toSet();

      final existingAddrs = await svc.table('/ip/firewall/address-list',
          proplist: 'list,address');
      final gardenAddrs = existingAddrs
          .where((r) => r['list'] == 'cyber-garden')
          .map((r) => r['address'] ?? '')
          .toSet();

      var added = 0;
      for (final rule in rules) {
        final isAddressRow = rule.path.endsWith('address-list');
        final exists = isAddressRow
            ? gardenAddrs.contains(rule.dedupeKey)
            : filterComments.contains(rule.dedupeKey);
        if (exists) continue;
        await svc.tableAdd(rule.path, rule.attrs);
        added++;
        onProgress?.call('أُضيفت قاعدة ${rule.dedupeKey} ($added)');
      }

      onProgress?.call('التحقق من القواعد على الراوتر…');
      final verified = await _verify(svc);
      return CyberJoinOutcome(
        rulesAdded: added,
        cyberFilters: verified.cyberFilters,
        gardenHosts: verified.gardenHosts,
      );
    } finally {
      svc.close();
    }
  }

  static Future<CyberJoinOutcome> _verify(RouterOsService svc) async {
    final filters =
        await svc.table('/ip/firewall/filter', proplist: 'comment');
    final cyberFilters = filters
        .where((r) => (r['comment'] ?? '').startsWith('cyber'))
        .length;
    final addrs = await svc.table('/ip/firewall/address-list',
        proplist: 'list,address');
    final gardenHosts =
        addrs.where((r) => r['list'] == 'cyber-garden').length;
    return CyberJoinOutcome(
      rulesAdded: 0,
      cyberFilters: cyberFilters,
      gardenHosts: gardenHosts,
    );
  }
}
