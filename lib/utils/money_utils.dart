class MoneyUtils {
  MoneyUtils._();

  static String formatInr(int paise) {
    final isNegative = paise < 0;
    final formattedRupees = (paise.abs() / 100).toStringAsFixed(2);
    return isNegative ? '-₹$formattedRupees' : '₹$formattedRupees';
  }

  static String formatForInput(int paise) {
    return (paise / 100).toStringAsFixed(2);
  }

  static int? parseRupeesToPaise(String rawInput) {
    final cleaned = rawInput.replaceAll('₹', '').replaceAll(',', '').trim();
    if (cleaned.isEmpty) return null;
    final rupees = double.tryParse(cleaned);
    if (rupees == null || rupees.isNaN || rupees.isInfinite || rupees < 0) {
      return null;
    }
    return (rupees * 100).round();
  }
}
