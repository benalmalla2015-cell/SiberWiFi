// Models for the instant top-up (TaizTel) feature.

class TopupFieldSpec {
  final String key;
  final String type; // number | amount | select | text | email
  final String label;
  final int len;
  final List<Map<String, String>> options;

  const TopupFieldSpec({
    required this.key,
    required this.type,
    required this.label,
    this.len = 0,
    this.options = const [],
  });

  factory TopupFieldSpec.fromJson(Map<String, dynamic> j) {
    return TopupFieldSpec(
      key: j['key']?.toString() ?? '',
      type: j['type']?.toString() ?? 'text',
      label: j['label']?.toString() ?? '',
      len: int.tryParse('${j['len'] ?? 0}') ?? 0,
      options: ((j['options'] as List?) ?? [])
          .map((o) => {'v': '${o['v']}', 'l': '${o['l']}'})
          .toList(),
    );
  }
}

class TopupPackage {
  final String name;
  final String code;
  final double price;
  final String note;
  final String group; // collapsible section (باقات سوا / فوري — فئات …)
  final String network; // south | north | both — gateway filter
  final String paytype; // prepaid | postpaid | both — line-type filter
  final String activation; // amount | offeryem | billoffer | mtnoffer | sabaoffer
  final String data;
  final String days;
  final String minutes;
  final String sms;

  const TopupPackage({
    required this.name,
    required this.code,
    required this.price,
    this.note = '',
    this.group = '',
    this.network = 'both',
    this.paytype = 'both',
    this.activation = 'amount',
    this.data = '',
    this.days = '',
    this.minutes = '',
    this.sms = '',
  });

  bool get isFory => group.contains('فوري');

  /// Spec chips shown under the package name (data · days · minutes · sms).
  List<String> get specs => [
        if (data.isNotEmpty) data,
        if (days.isNotEmpty) '$days أيام',
        if (minutes.isNotEmpty) '$minutes دقيقة',
        if (sms.isNotEmpty) '$sms رسالة',
      ];

  factory TopupPackage.fromJson(Map<String, dynamic> j) => TopupPackage(
        name: j['name']?.toString() ?? '',
        code: j['code']?.toString() ?? '',
        price: double.tryParse('${j['price'] ?? 0}') ?? 0,
        note: j['note']?.toString() ?? '',
        group: j['group']?.toString() ?? '',
        network: j['network']?.toString() ?? 'both',
        paytype: j['paytype']?.toString() ?? 'both',
        activation: j['activation']?.toString() ?? 'amount',
        data: j['data']?.toString() ?? '',
        days: j['days']?.toString() ?? '',
        minutes: j['minutes']?.toString() ?? '',
        sms: j['sms']?.toString() ?? '',
      );
}

class TopupService {
  final String code;
  final String nameAr;
  final String category; // mobile | landline | utility | game | wholesale
  final String feeType; // none | percent | fixed
  final double feeValue;
  final List<TopupFieldSpec> fields;
  final List<Map<String, String>> amountOptions;
  final List<TopupPackage> packages;
  final String defaultAccount; // 'south' | 'north' — which provider gateway
  final String? offersEndpoint;
  final bool hasQuery;
  final List<String> tabs; // rasid | fory | packages | gomla
  final double unitPrice; // >0 → unit-count billing (Sabafon)
  final String unitLabel;
  final double netRatio; // delivered-credit estimate factor
  final String colorHex; // operator accent color

  const TopupService({
    required this.code,
    required this.nameAr,
    required this.category,
    required this.feeType,
    required this.feeValue,
    required this.fields,
    this.amountOptions = const [],
    this.packages = const [],
    this.defaultAccount = 'south',
    this.offersEndpoint,
    this.hasQuery = false,
    this.tabs = const [],
    this.unitPrice = 0,
    this.unitLabel = 'وحدة',
    this.netRatio = 0,
    this.colorHex = '',
  });

  factory TopupService.fromJson(Map<String, dynamic> j) {
    final meta = (j['meta'] as Map?)?.cast<String, dynamic>() ?? {};
    final fields = ((meta['fields'] as List?) ?? [])
        .map((f) => TopupFieldSpec.fromJson((f as Map).cast<String, dynamic>()))
        .toList();
    return TopupService(
      code: j['code']?.toString() ?? '',
      nameAr: j['name_ar']?.toString() ?? '',
      category: j['category']?.toString() ?? 'mobile',
      feeType: j['fee_type']?.toString() ?? 'none',
      feeValue: double.tryParse('${j['fee_value'] ?? 0}') ?? 0,
      fields: fields,
      amountOptions: ((meta['amount_options'] as List?) ?? [])
          .map((o) => {'v': '${(o as Map)['v']}', 'l': '${o['l']}'})
          .toList(),
      packages: ((j['packages'] as List?) ?? [])
          .map((p) => TopupPackage.fromJson((p as Map).cast<String, dynamic>()))
          .toList(),
      defaultAccount: j['account']?.toString() == 'north' ? 'north' : 'south',
      offersEndpoint: meta['offers']?.toString(),
      hasQuery: meta['query'] == true,
      tabs: ((meta['tabs'] as List?) ?? []).map((t) => t.toString()).toList(),
      unitPrice: double.tryParse('${meta['unit_price'] ?? 0}') ?? 0,
      unitLabel: meta['unit_label']?.toString() ?? 'وحدة',
      netRatio: double.tryParse('${meta['net_ratio'] ?? 0}') ?? 0,
      colorHex: meta['color']?.toString() ?? '',
    );
  }

  /// Client-side fee preview shown before confirming.
  double feeFor(double amount) {
    switch (feeType) {
      case 'percent':
        return amount * feeValue / 100;
      case 'fixed':
        return feeValue;
      default:
        return 0;
    }
  }

  /// Tabs to render — defaults to رصيد (+ باقات when any exist).
  List<String> get visibleTabs => tabs.isNotEmpty
      ? tabs
      : ['rasid', if (packages.isNotEmpty) 'packages'];

  /// Packages filtered by gateway + line type.
  List<TopupPackage> packagesFor({required String account, String paytype = 'prepaid'}) {
    return packages
        .where((p) =>
            (p.network == 'both' || p.network == account) &&
            (p.paytype == 'both' || p.paytype == paytype))
        .toList();
  }

  /// فوري denominations for the selected gateway.
  List<TopupPackage> foryFor(String account) =>
      packages.where((p) => p.isFory && (p.network == 'both' || p.network == account)).toList();

  /// Non-فوري packages grouped by section title (insertion order preserved).
  Map<String, List<TopupPackage>> groupedPackages({
    required String account,
    String paytype = 'prepaid',
  }) {
    final map = <String, List<TopupPackage>>{};
    for (final p in packagesFor(account: account, paytype: paytype)) {
      if (p.isFory) continue;
      map.putIfAbsent(p.group.isEmpty ? 'الباقات' : p.group, () => []).add(p);
    }
    return map;
  }
}

class TopupOrder {
  final int id;
  final String serviceCode;
  final String target;
  final double amount;
  final double fee;
  final double totalCharged;
  final String transid;
  final String status; // pending | done | failed | banned
  final String? resultDesc;
  final DateTime? createdAt;

  const TopupOrder({
    required this.id,
    required this.serviceCode,
    required this.target,
    required this.amount,
    required this.fee,
    required this.totalCharged,
    required this.transid,
    required this.status,
    this.resultDesc,
    this.createdAt,
  });

  factory TopupOrder.fromJson(Map<String, dynamic> j) {
    return TopupOrder(
      id: int.tryParse('${j['id'] ?? 0}') ?? 0,
      serviceCode: j['service_code']?.toString() ?? '',
      target: j['target']?.toString() ?? '',
      amount: double.tryParse('${j['amount'] ?? 0}') ?? 0,
      fee: double.tryParse('${j['fee'] ?? 0}') ?? 0,
      totalCharged: double.tryParse('${j['total_charged'] ?? 0}') ?? 0,
      transid: j['transid']?.toString() ?? '',
      status: j['status']?.toString() ?? 'pending',
      resultDesc: j['result_desc']?.toString(),
      createdAt: DateTime.tryParse(j['created_at']?.toString() ?? ''),
    );
  }

  bool get isPending => status == 'pending';
  bool get isDone => status == 'done';
}
