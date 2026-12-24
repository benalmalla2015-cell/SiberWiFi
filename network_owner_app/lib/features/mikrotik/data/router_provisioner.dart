import 'router_model.dart';
import 'router_os_service.dart';

/// Post-format bring-up: turns a factory-default MikroTik into a
/// Saiber-ready router using only the RouterOS API.
///
/// RouterOS defconf already ships WAN(dhcp-client on ether1) +
/// bridge LAN + DHCP server + NAT — every step here is idempotent:
/// what exists is kept, what's missing is added, what's insecure
/// (blank admin password, telnet/ftp/www) is hardened.
///
/// Connect is tried with the typed password first, then with the
/// blank factory password — the typed value becomes the new admin
/// password, so «فرمت → أدخل كلمة جديدة → إعداد» is one step.
class RouterProvisioner {
  RouterProvisioner(this._svc);

  final RouterOsService _svc;

  /// Ordered, idempotent bring-up. [onStep] gets Arabic progress
  /// lines as they complete.
  Future<ProvisionResult> run({
    required String identity,
    required String newAdminPassword,
    void Function(String)? onStep,
  }) async {
    void step(String s) => onStep?.call(s);

    // 1) Safety snapshot first — anything below can be rolled back.
    try {
      await _svc.createBackup('pre-saiber');
      step('نسخة احتياطية «pre-saiber» على الراوتر');
    } catch (_) {
      step('تعذّر إنشاء نسخة احتياطية — أكملنا بحذر');
    }

    // 2) Identity + DNS + time.
    final name = identity.trim().isEmpty ? 'SaiberNet' : identity.trim();
    await _svc.setIdentity(name);
    step('الهوية «$name»');
    await _svc.setDns('8.8.8.8,1.1.1.1');
    step('خوادم DNS ثبتت (8.8.8.8 / 1.1.1.1)');
    try {
      await _svc.setNtp(true);
      step('مزامنة الوقت NTP مفعّلة');
    } catch (_) {
      step('NTP غير مدعوم على هذا الإصدار — تم تخطيه');
    }

    // 3) WAN: a dhcp-client on ether1 must exist (defconf has one —
    // we only add when absent).
    final dhcpClients = await _svc.table('/ip/dhcp-client');
    final hasWan = dhcpClients.any((c) =>
        (c['interface'] ?? '') == 'ether1' && c['disabled'] != 'true');
    if (!hasWan) {
      await _svc.tableAdd('/ip/dhcp-client', {
        'interface': 'ether1',
        'disabled': 'no',
        'comment': 'saiber:wan',
      });
      step('عميل WAN (DHCP) أُنشئ على ether1');
    } else {
      step('واجهة WAN جاهزة على ether1');
    }

    // 4) NAT masquerade to the WAN side (defconf has one — idempotent).
    final nat = await _svc.table('/ip/firewall/nat');
    final hasNat = nat.any((r) =>
        r['chain'] == 'srcnat' &&
        r['action'] == 'masquerade' &&
        r['disabled'] != 'true');
    if (!hasNat) {
      await _svc.tableAdd('/ip/firewall/nat', {
        'chain': 'srcnat',
        'out-interface': 'ether1',
        'action': 'masquerade',
        'comment': 'saiber:nat',
      });
      step('قاعدة NAT أُنشئت');
    } else {
      step('NAT موجود ويعمل');
    }

    // 5) Service hardening: API stays reachable (that's us), the
    // insecure legacy doors get shut.
    final services = await _svc.ipServices();
    for (final s in services) {
      final id = s['.id'];
      final svcName = s['name'] ?? '';
      if (id == null) continue;
      if (svcName == 'api' || svcName == 'api-ssl' || svcName == 'winbox') {
        if (s['disabled'] == 'true') {
          await _svc.setIpService(id, {'disabled': 'no'});
        }
      } else if (s['disabled'] != 'true') {
        await _svc.setIpService(id, {'disabled': 'yes'});
      }
    }
    step('الخدمات حصّنت: API/WinBox مفعّلة، البقية مغلقة');

    // 6) Admin password — the whole point after a reset.
    if (newAdminPassword.isNotEmpty) {
      final users = await _svc.systemUsers();
      for (final u in users) {
        if (u['name'] == 'admin' && u['.id'] != null) {
          await _svc.setUserPassword(u['.id']!, newAdminPassword);
          step('كلمة مرور المدير عُيّنت');
          break;
        }
      }
    }

    step('الإعداد اكتمل — الراوتر جاهز للانضمام');
    return ProvisionResult(identity: name);
  }

  /// Opens the API with the typed password; on auth failure retries
  /// with the blank factory password (freshly reset routers).
  static Future<RouterOsService> connectFlexible(
      MikrotikRouterConfig cfg) async {
    try {
      return await RouterOsService.connect(cfg);
    } catch (_) {
      if (cfg.password.isEmpty) rethrow;
      final blank = MikrotikRouterConfig(
        id: cfg.id,
        name: cfg.name,
        host: cfg.host,
        port: cfg.port,
        username: cfg.username,
        password: '',
        useSsl: cfg.useSsl,
        createdAt: cfg.createdAt,
      );
      return RouterOsService.connect(blank);
    }
  }
}

class ProvisionResult {
  final String identity;
  const ProvisionResult({required this.identity});
}
