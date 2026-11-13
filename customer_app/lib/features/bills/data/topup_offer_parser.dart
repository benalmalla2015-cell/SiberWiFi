/// Shared parsing helpers for provider offer lists — used by the offers
/// screen and the inline packages section in the payment screen.
class TopupOfferParser {
  TopupOfferParser._();

  /// Find the first list-of-maps anywhere in the provider response.
  static List<Map<String, dynamic>> extract(Map<String, dynamic> data) {
    List<Map<String, dynamic>> found = [];
    void walk(dynamic node) {
      if (found.isNotEmpty) return;
      if (node is List && node.isNotEmpty && node.first is Map) {
        found = node.map((e) => (e as Map).cast<String, dynamic>()).toList();
        return;
      }
      if (node is Map) {
        for (final v in node.values) {
          walk(v);
        }
      }
    }

    walk(data['offers'] ?? data);
    return found;
  }

  static String title(Map<String, dynamic> o) {
    for (final k in ['name', 'title', 'offername', 'desc', 'offerName']) {
      if (o[k] != null && o[k].toString().isNotEmpty) return o[k].toString();
    }
    return 'عرض';
  }

  static String? price(Map<String, dynamic> o) {
    for (final k in ['price', 'amount', 'cost']) {
      if (o[k] != null) return o[k].toString();
    }
    return null;
  }

  static String? id(Map<String, dynamic> o) {
    for (final k in ['offerid', 'offerId', 'id']) {
      if (o[k] != null) return o[k].toString();
    }
    return null;
  }

  static String? key(Map<String, dynamic> o) {
    for (final k in ['offerkey', 'offerKey', 'key']) {
      if (o[k] != null) return o[k].toString();
    }
    return null;
  }

  static const fieldLabels = {
    'offerId': 'معرّف العرض',
    'offerid': 'معرّف العرض',
    'offerKey': 'رمز العرض',
    'offerkey': 'رمز العرض',
    'offerStartDate': 'تاريخ البدء',
    'offerEndDate': 'تاريخ الانتهاء',
    'monthlyFee': 'الرسوم الشهرية',
    'BusiFee': 'رسوم الخدمة',
    'price': 'السعر',
    'amount': 'المبلغ',
    'cost': 'التكلفة',
  };

  static String fieldLabel(String key) => fieldLabels[key] ?? key;

  /// "20261021092443" → "2026-10-21"; anything else passes through.
  static String fieldValue(String key, Object? v) {
    final s = v?.toString() ?? '';
    if (key.toLowerCase().contains('date') &&
        RegExp(r'^\d{14}$').hasMatch(s)) {
      return '${s.substring(0, 4)}-${s.substring(4, 6)}-${s.substring(6, 8)}';
    }
    return s;
  }

  static const _titleKeys = {'name', 'title', 'offername', 'offerName', 'desc'};

  /// Detail rows worth showing under a card title.
  static Iterable<MapEntry<String, dynamic>> details(Map<String, dynamic> o) =>
      o.entries.where((e) =>
          !_titleKeys.contains(e.key) &&
          e.value != null &&
          e.value.toString().isNotEmpty);
}
