class PriceFormatter {
  PriceFormatter._();

  /// Formats a price given in Lakhs:
  /// - `<= 0` or `null` -> `'Price N/A'`
  /// - `< 1.0` -> converts to exact rupees with Indian comma grouping (e.g. `0.91` -> `'Rs. 91,000'`)
  /// - `>= 1.0` -> `'Rs. X.XX Lakh'` (or `'Rs. X.XX L'` when [shortLakh] is true)
  static String formatLakh(double? lakh, {bool shortLakh = false}) {
    if (lakh == null || lakh <= 0 || !lakh.isFinite) {
      return 'Price N/A';
    }
    if (lakh < 1.0) {
      final rupees = (lakh * 100000).round();
      return 'Rs. ${_formatIndianInt(rupees)}';
    }
    final unit = shortLakh ? 'L' : 'Lakh';
    return 'Rs. ${lakh.toStringAsFixed(2)} $unit';
  }

  /// Formats a price range given in Lakhs.
  static String formatLakhRange(
    double? minLakh,
    double? maxLakh, {
    bool shortLakh = false,
  }) {
    if (minLakh == null || minLakh <= 0) return 'Price N/A';
    if (maxLakh == null || maxLakh <= minLakh) {
      return formatLakh(minLakh, shortLakh: shortLakh);
    }
    if (minLakh >= 1.0 && maxLakh >= 1.0) {
      final unit = shortLakh ? 'L' : 'Lakh';
      return 'Rs. ${minLakh.toStringAsFixed(2)} - ${maxLakh.toStringAsFixed(2)} $unit';
    }
    final minStr = formatLakh(minLakh, shortLakh: shortLakh);
    final maxStr = formatLakh(maxLakh, shortLakh: shortLakh)
        .replaceFirst('Rs. ', '');
    return '$minStr - $maxStr';
  }

  static String _formatIndianInt(int n) {
    final s = n.abs().toString();
    if (s.length <= 3) return n < 0 ? '-$s' : s;
    final last3 = s.substring(s.length - 3);
    var rest = s.substring(0, s.length - 3);
    final groups = <String>[];
    while (rest.length > 2) {
      groups.insert(0, rest.substring(rest.length - 2));
      rest = rest.substring(0, rest.length - 2);
    }
    if (rest.isNotEmpty) groups.insert(0, rest);
    final formatted = '${groups.join(',')},$last3';
    return n < 0 ? '-$formatted' : formatted;
  }
}
