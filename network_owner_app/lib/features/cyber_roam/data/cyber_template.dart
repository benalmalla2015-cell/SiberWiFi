import '../../../core/config/app_config.dart';

/// One RouterOS row to create via the API (path + attribute map).
/// [dedupeKey] is what makes injection idempotent: filter rules are
/// matched by their `cyber:*` comment, address-list rows by address.
class CyberRule {
  final String path;
  final Map<String, String> attrs;
  final String dedupeKey;

  const CyberRule(this.path, this.attrs, this.dedupeKey);
}

/// Builds the walled-garden ruleset injected when the owner presses
/// «انضم لسايبرنت». Mirrors the proven lab rules from the plan
/// (ROS 6.49 compatible, firewall-only — nothing existing is touched).
///
/// Resulting behaviour on the LAN interface:
///   * destinations in `cyber-garden` (our API hosts) → always allowed
///   * sources in `cyber-auth` (subscribers with a package) → full access
///   * everything else forwarded from LAN → dropped
///   * DNS only via the router itself (input udp/tcp 53)
class CyberTemplate {
  /// API hostnames allowed through the garden — derived from the
  /// configured backend base URL plus the apex domain as fallback.
  static List<String> apiHosts() {
    final hosts = <String>{};
    final primary = Uri.tryParse(AppConfig.baseUrl)?.host ?? '';
    if (primary.isNotEmpty) hosts.add(primary);
    if (primary.startsWith('staging.')) {
      hosts.add(primary.substring('staging.'.length));
    }
    hosts.add('saiberwifi.net');
    return hosts.toList();
  }

  /// Rules in *apply* order: every filter rule uses place-before=0, so
  /// the final on-router order ends up app → auth → block on the
  /// forward chain, matching the documented gate sequence.
  static List<CyberRule> build({
    required String lanIface,
    required List<String> apiHosts,
  }) {
    final rules = <CyberRule>[
      for (final host in apiHosts)
        CyberRule(
          '/ip/firewall/address-list',
          {'list': 'cyber-garden', 'address': host, 'comment': 'cyber:garden'},
          host,
        ),
      CyberRule(
        '/ip/firewall/filter',
        {
          'chain': 'input',
          'in-interface': lanIface,
          'protocol': 'udp',
          'dst-port': '53',
          'action': 'accept',
          'place-before': '0',
          'comment': 'cyber:dns-udp',
        },
        'cyber:dns-udp',
      ),
      CyberRule(
        '/ip/firewall/filter',
        {
          'chain': 'input',
          'in-interface': lanIface,
          'protocol': 'tcp',
          'dst-port': '53',
          'action': 'accept',
          'place-before': '0',
          'comment': 'cyber:dns-tcp',
        },
        'cyber:dns-tcp',
      ),
      CyberRule(
        '/ip/firewall/filter',
        {
          'chain': 'forward',
          'in-interface': lanIface,
          'action': 'drop',
          'place-before': '0',
          'comment': 'cyber:block',
        },
        'cyber:block',
      ),
      CyberRule(
        '/ip/firewall/filter',
        {
          'chain': 'forward',
          'in-interface': lanIface,
          'src-address-list': 'cyber-auth',
          'action': 'accept',
          'place-before': '0',
          'comment': 'cyber:auth',
        },
        'cyber:auth',
      ),
      CyberRule(
        '/ip/firewall/filter',
        {
          'chain': 'forward',
          'in-interface': lanIface,
          'dst-address-list': 'cyber-garden',
          'action': 'accept',
          'place-before': '0',
          'comment': 'cyber:app',
        },
        'cyber:app',
      ),
    ];
    return rules;
  }
}
