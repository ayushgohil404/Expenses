import 'package:material_ui/material_ui.dart';

/// Supported global currency metadata for worldwide Monetra formatting & input.
@immutable
class AppCurrency {
  final String code;
  final String symbol;
  final String name;
  final int decimalDigits;
  final bool indianGrouping;

  const AppCurrency({
    required this.code,
    required this.symbol,
    required this.name,
    this.decimalDigits = 2,
    this.indianGrouping = false,
  });

  static const AppCurrency usd = AppCurrency(
    code: 'USD',
    symbol: r'$',
    name: 'US Dollar',
  );
  static const AppCurrency eur = AppCurrency(
    code: 'EUR',
    symbol: '€',
    name: 'Euro',
  );
  static const AppCurrency gbp = AppCurrency(
    code: 'GBP',
    symbol: '£',
    name: 'British Pound',
  );
  static const AppCurrency inr = AppCurrency(
    code: 'INR',
    symbol: '₹',
    name: 'Indian Rupee',
    indianGrouping: true,
  );
  static const AppCurrency aed = AppCurrency(
    code: 'AED',
    symbol: 'AED ',
    name: 'UAE Dirham',
  );
  static const AppCurrency sgd = AppCurrency(
    code: 'SGD',
    symbol: r'S$',
    name: 'Singapore Dollar',
  );
  static const AppCurrency aud = AppCurrency(
    code: 'AUD',
    symbol: r'A$',
    name: 'Australian Dollar',
  );
  static const AppCurrency cad = AppCurrency(
    code: 'CAD',
    symbol: r'C$',
    name: 'Canadian Dollar',
  );
  static const AppCurrency jpy = AppCurrency(
    code: 'JPY',
    symbol: '¥',
    name: 'Japanese Yen',
    decimalDigits: 0,
  );
  static const AppCurrency chf = AppCurrency(
    code: 'CHF',
    symbol: 'CHF ',
    name: 'Swiss Franc',
  );

  static const List<AppCurrency> catalog = <AppCurrency>[
    usd,
    eur,
    gbp,
    inr,
    aed,
    sgd,
    aud,
    cad,
    jpy,
    chf,
  ];

  static AppCurrency byCode(String? code) {
    final normalized = (code ?? '').trim().toUpperCase();
    for (final c in catalog) {
      if (c.code == normalized) return c;
    }
    return inr;
  }
}

/// Global formatting and exact minor-unit parsing helpers (`USD`, `EUR`, `GBP`,
/// `INR`, `AED`, `SGD`, `AUD`, `CAD`, `JPY`, `CHF`) avoiding IEEE-754 drift.
class MoneyUtils {
  MoneyUtils._();

  /// Active currency used across dashboards, charts, calculators, and AI prompts.
  /// Defaults to [AppCurrency.inr] until updated from user preferences or locale.
  static final ValueNotifier<AppCurrency> activeCurrency =
      ValueNotifier<AppCurrency>(AppCurrency.inr);

  static String get currencySymbol => activeCurrency.value.symbol;
  static String get currencyCode => activeCurrency.value.code;
  static bool get isInrActive => activeCurrency.value.code == 'INR';

  static void setCurrencyByCode(String? code) {
    final resolved = AppCurrency.byCode(code);
    if (activeCurrency.value.code != resolved.code) {
      activeCurrency.value = resolved;
    }
  }

  /// Resolves a sensible default global currency from device region code.
  static AppCurrency detectCurrencyForCountry(String? countryCode) {
    final cc = (countryCode ?? '').trim().toUpperCase();
    return switch (cc) {
      'IN' => AppCurrency.inr,
      'US' || 'PR' || 'EC' => AppCurrency.usd,
      'GB' => AppCurrency.gbp,
      'AE' => AppCurrency.aed,
      'SG' => AppCurrency.sgd,
      'AU' || 'NZ' => AppCurrency.aud,
      'CA' => AppCurrency.cad,
      'JP' => AppCurrency.jpy,
      'CH' => AppCurrency.chf,
      'DE' ||
      'FR' ||
      'IT' ||
      'ES' ||
      'NL' ||
      'BE' ||
      'AT' ||
      'IE' ||
      'PT' ||
      'FI' ||
      'GR' =>
        AppCurrency.eur,
      _ => AppCurrency.usd,
    };
  }

  /// Upper bound (99,999,999.99) prevents IEEE-754 Infinity / int overflow.
  static const int maxRupees = 99999999;
  static const int maxPaise = 9999999999;

  /// Formats integer minor units (e.g. cents/paise where `100 == 1.00`) using
  /// either [currency] or [activeCurrency]. Defaults to Indian grouping for `INR`
  /// and standard 3-digit grouping (`1,000,000.00`) worldwide.
  static String formatInr(int minorUnits, {AppCurrency? currency}) =>
      formatAmount(minorUnits, currency: currency);

  static String formatAmount(int minorUnits, {AppCurrency? currency}) {
    final c = currency ?? activeCurrency.value;
    final isNegative = minorUnits < 0;
    final absUnits = minorUnits.abs();
    final whole = absUnits ~/ 100;
    final groupedWhole = c.indianGrouping
        ? _formatIndianInteger(whole)
        : _formatStandardInteger(whole);

    if (c.decimalDigits == 0) {
      final roundedWhole = (absUnits + 50) ~/ 100;
      final grouped = c.indianGrouping
          ? _formatIndianInteger(roundedWhole)
          : _formatStandardInteger(roundedWhole);
      return isNegative ? '-${c.symbol}$grouped' : '${c.symbol}$grouped';
    }

    final decimals = (absUnits % 100).toString().padLeft(2, '0');
    return isNegative
        ? '-${c.symbol}$groupedWhole.$decimals'
        : '${c.symbol}$groupedWhole.$decimals';
  }

  /// Formats integer minor units into a compact display label
  /// (`₹1.5L` / `₹2.4k` for INR, `$1.5M` / `$2.4k` internationally).
  static String formatInrCompact(int minorUnits, {AppCurrency? currency}) =>
      formatAmountCompact(minorUnits, currency: currency);

  static String formatAmountCompact(int minorUnits, {AppCurrency? currency}) {
    final c = currency ?? activeCurrency.value;
    final absUnits = minorUnits.abs() / 100;
    final sign = minorUnits < 0 ? '-' : '';
    if (c.indianGrouping) {
      if (absUnits >= 10000000) {
        return '$sign${c.symbol}${(absUnits / 10000000).toStringAsFixed(1)}Cr';
      }
      if (absUnits >= 100000) {
        return '$sign${c.symbol}${(absUnits / 100000).toStringAsFixed(1)}L';
      }
    } else {
      if (absUnits >= 1000000000) {
        return '$sign${c.symbol}${(absUnits / 1000000000).toStringAsFixed(1)}B';
      }
      if (absUnits >= 1000000) {
        return '$sign${c.symbol}${(absUnits / 1000000).toStringAsFixed(1)}M';
      }
    }
    if (absUnits >= 1000) {
      return '$sign${c.symbol}${(absUnits / 1000).toStringAsFixed(1)}k';
    }
    return '$sign${c.symbol}${absUnits.toStringAsFixed(0)}';
  }

  /// Formats minor units as plain decimal string for editable `TextField`s.
  static String formatForInput(int minorUnits, {AppCurrency? currency}) {
    final c = currency ?? activeCurrency.value;
    final isNegative = minorUnits < 0;
    final absUnits = minorUnits.abs();
    if (c.decimalDigits == 0) {
      final roundedWhole = (absUnits + 50) ~/ 100;
      return isNegative ? '-$roundedWhole' : '$roundedWhole';
    }
    final whole = absUnits ~/ 100;
    final decimals = (absUnits % 100).toString().padLeft(2, '0');
    return isNegative ? '-$whole.$decimals' : '$whole.$decimals';
  }

  /// Parses user or AI amount text cleanly into integer 1/100th minor units
  /// without IEEE-754 float drift. Strips common global currency prefixes/symbols.
  static int? parseRupeesToPaise(String rawInput) =>
      parseAmountToMinorUnits(rawInput);

  static int? parseAmountToMinorUnits(String rawInput) {
    var cleaned = rawInput
        .replaceAll(RegExp(r'(?:₹|\$|€|£|¥|AED|SGD|AUD|CAD|CHF|S\$|A\$|C\$|Rs\.?|INR|USD|EUR|GBP)', caseSensitive: false), '')
        .replaceAll(',', '')
        .trim();
    if (cleaned.isEmpty) return null;
    if (cleaned.startsWith('+')) {
      cleaned = cleaned.substring(1).trim();
    }
    if (!RegExp(r'^\d*(?:\.\d*)?$').hasMatch(cleaned) || cleaned == '.') {
      return null;
    }

    final dotIndex = cleaned.indexOf('.');
    final wholeStr = dotIndex >= 0 ? cleaned.substring(0, dotIndex) : cleaned;
    final fracStr = dotIndex >= 0 ? cleaned.substring(dotIndex + 1) : '';

    final whole = wholeStr.isEmpty ? 0 : int.tryParse(wholeStr);
    if (whole == null || whole < 0 || whole > maxRupees) {
      return null;
    }

    var fracPart = 0;
    if (fracStr.isNotEmpty) {
      final padded = fracStr.padRight(2, '0');
      fracPart = int.tryParse(padded.substring(0, 2)) ?? 0;
      if (fracStr.length >= 3) {
        final thirdDigit = int.tryParse(fracStr[2]) ?? 0;
        if (thirdDigit >= 5) {
          fracPart += 1;
        }
      }
    }

    final total = whole * 100 + fracPart;
    if (total > maxPaise) return null;
    return total;
  }

  static String _formatIndianInteger(int value) {
    final digits = value.toString();
    if (digits.length <= 3) return digits;
    final lastThree = digits.substring(digits.length - 3);
    var remaining = digits.substring(0, digits.length - 3);
    final groups = <String>[];
    while (remaining.length > 2) {
      groups.insert(0, remaining.substring(remaining.length - 2));
      remaining = remaining.substring(0, remaining.length - 2);
    }
    if (remaining.isNotEmpty) {
      groups.insert(0, remaining);
    }
    return '${groups.join(',')},$lastThree';
  }

  static String _formatStandardInteger(int value) {
    final digits = value.toString();
    if (digits.length <= 3) return digits;
    final groups = <String>[];
    var i = digits.length;
    while (i > 3) {
      groups.insert(0, digits.substring(i - 3, i));
      i -= 3;
    }
    if (i > 0) {
      groups.insert(0, digits.substring(0, i));
    }
    return groups.join(',');
  }
}
