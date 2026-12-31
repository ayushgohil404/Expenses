import '../models/expense_draft.dart';
import '../utils/money_utils.dart';

/// Recognize explicit outgoing INR payments only. Never use a reference ID,
/// phone number, account balance or a collect request as the expense amount.
class UpiReceiptParser {
  static final _blocked = RegExp(
    r'\b(failed|pending|reversed|refunded|refund|requested|request|received|credited|declined|processing|unsuccessful|cancelled|debited back)\b',
    caseSensitive: false,
  );
  static final _currency = RegExp(
    r'(?:₹|\bINR\b|\bRs\.?\s*)\s*(\d[\d,]*(?:\.\d{1,2})?)(?![\d.])',
    caseSensitive: false,
  );
  static final _recipient = RegExp(
    r'\b(?:paid|sent|transferred|payment|debited)?\s*to\s*:?\s+(.+?)(?=\s+(?:via|using|from|on|at|upi|ref|transaction|utr|amount|paid|INR|Rs\b|₹)(?=\s|[.:]|$)|[\n\r]|$)',
    caseSensitive: false,
  );

  static bool blocked(String text) => _blocked.hasMatch(text);
  static bool usesRupees(String text) => _currency.hasMatch(text);

  static ExpenseDraft? parse(String text, DateTime receivedAt) {
    if (MoneyUtils.currencyCode != 'INR' || blocked(text)) return null;
    if (!RegExp(
      r'\b(paid|sent|transferred|debited|payment successful|payment to)\b',
      caseSensitive: false,
    ).hasMatch(text)) {
      return null;
    }
    final matches = _currency.allMatches(text).toList();
    if (matches.length != 1) return null;
    final raw = matches.single.group(1)!;
    if (!RegExp(
      r'^(?:\d+|\d{1,3}(?:,\d{2})*,\d{3}|\d{1,3}(?:,\d{3})+)(?:\.\d{1,2})?$',
    ).hasMatch(raw)) {
      return null;
    }
    final amount = MoneyUtils.parseAmountToMinorUnits(raw);
    if (amount == null || amount <= 0) return null;
    final merchant = _recipient
        .firstMatch(text)
        ?.group(1)
        ?.trim()
        .replaceFirst(RegExp(r'[.,;:]+$'), '');
    if (merchant == null || merchant.isEmpty || merchant.length > 100) {
      return null;
    }
    return ExpenseDraft(
      title: merchant,
      totalPaise: amount,
      expenseDate: receivedAt,
      isSplit: false,
    );
  }
}
