/// Arabic tafqeet — spells a numeric amount out in Arabic words,
/// e.g. 4646.25 -> «أربعة ألف وستمائة وستة وأربعون ريالاً وخمسة وعشرون فلساً»
class ArabicTafqeet {
  ArabicTafqeet._();

  static const _ones = [
    '', 'واحد', 'اثنان', 'ثلاثة', 'أربعة', 'خمسة',
    'ستة', 'سبعة', 'ثمانية', 'تسعة', 'عشرة',
    'أحد عشر', 'اثنا عشر', 'ثلاثة عشر', 'أربعة عشر', 'خمسة عشر',
    'ستة عشر', 'سبعة عشر', 'ثمانية عشر', 'تسعة عشر',
  ];
  static const _tens = [
    '', 'عشرة', 'عشرون', 'ثلاثون', 'أربعون', 'خمسون',
    'ستون', 'سبعون', 'ثمانون', 'تسعون',
  ];
  static const _hundreds = [
    '', 'مائة', 'مائتان', 'ثلاثمائة', 'أربعمائة', 'خمسمائة',
    'ستمائة', 'سبعمائة', 'ثمانمائة', 'تسعمائة',
  ];

  static String spell(double amount, {String unit = 'ريال', String subunit = 'فلس'}) {
    final whole = amount.floor();
    final frac = ((amount - whole) * 100).round();
    final parts = <String>[];
    if (whole > 0) {
      parts.add('${_threeDigits(whole)} $unit');
    }
    if (frac > 0) {
      parts.add('${_threeDigits(frac)} $subunit');
    }
    if (parts.isEmpty) return 'صفر $unit';
    return parts.join(' و');
  }

  static String _threeDigits(int n) {
    if (n == 0) return '';
    if (n >= 1000000) {
      final m = n ~/ 1000000;
      final rest = n % 1000000;
      final ms = m == 1 ? 'مليون' : (m == 2 ? 'مليونان' : '${_threeDigits(m)} ملايين');
      return [ms, if (rest > 0) _threeDigits(rest)].join(' و');
    }
    if (n >= 1000) {
      final t = n ~/ 1000;
      final rest = n % 1000;
      final ts = t == 1
          ? 'ألف'
          : t == 2
              ? 'ألفان'
              : '${_threeDigits(t)} آلاف';
      return [ts, if (rest > 0) _threeDigits(rest)].join(' و');
    }
    final h = n ~/ 100;
    final rem = n % 100;
    final parts = <String>[];
    if (h > 0) parts.add(_hundreds[h]);
    if (rem > 0) {
      if (rem < 20) {
        parts.add(_ones[rem]);
      } else {
        final o = rem % 10;
        final t = rem ~/ 10;
        parts.add(o > 0 ? '${_ones[o]} و${_tens[t]}' : _tens[t]);
      }
    }
    return parts.join(' و');
  }
}
