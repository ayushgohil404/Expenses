import 'package:expenses/utils/money_utils.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('MoneyUtils.formatInr', () {
    test('formats zero and sub-thousand amounts', () {
      expect(MoneyUtils.formatInr(0), '₹0.00');
      expect(MoneyUtils.formatInr(5), '₹0.05');
      expect(MoneyUtils.formatInr(50), '₹0.50');
      expect(MoneyUtils.formatInr(99999), '₹999.99');
    });

    test('formats Indian digit grouping for thousands, lakhs, and crores', () {
      expect(MoneyUtils.formatInr(100000), '₹1,000.00');
      expect(MoneyUtils.formatInr(1234567), '₹12,345.67');
      expect(MoneyUtils.formatInr(10000000), '₹1,00,000.00');
      expect(MoneyUtils.formatInr(123456789), '₹12,34,567.89');
      expect(MoneyUtils.formatInr(1000000000), '₹1,00,00,000.00');
      expect(MoneyUtils.formatInr(MoneyUtils.maxPaise), '₹9,99,99,999.99');
    });

    test('formats negative amounts with leading minus and Indian grouping', () {
      expect(MoneyUtils.formatInr(-505), '-₹5.05');
      expect(MoneyUtils.formatInr(-1234567), '-₹12,345.67');
      expect(MoneyUtils.formatInr(-10000000), '-₹1,00,000.00');
    });
  });

  group('MoneyUtils.formatInrCompact', () {
    test('formats small, thousand, lakh, and crore ranges', () {
      expect(MoneyUtils.formatInrCompact(0), '₹0');
      expect(MoneyUtils.formatInrCompact(99900), '₹999');
      expect(MoneyUtils.formatInrCompact(100000), '₹1.0k');
      expect(MoneyUtils.formatInrCompact(245000), '₹2.5k');
      expect(MoneyUtils.formatInrCompact(15000000), '₹1.5L');
      expect(MoneyUtils.formatInrCompact(1250000000), '₹1.3Cr');
    });

    test('preserves negative sign in compact formatting', () {
      expect(MoneyUtils.formatInrCompact(-50000), '-₹500');
      expect(MoneyUtils.formatInrCompact(-15000000), '-₹1.5L');
      expect(MoneyUtils.formatInrCompact(-1000000000), '-₹1.0Cr');
    });
  });

  group('MoneyUtils.formatForInput', () {
    test('formats plain decimal strings without currency symbol or commas', () {
      expect(MoneyUtils.formatForInput(0), '0.00');
      expect(MoneyUtils.formatForInput(105), '1.05');
      expect(MoneyUtils.formatForInput(10000000), '100000.00');
      expect(MoneyUtils.formatForInput(-505), '-5.05');
      expect(MoneyUtils.formatForInput(MoneyUtils.maxPaise), '99999999.99');
    });
  });

  group('MoneyUtils.parseRupeesToPaise', () {
    test('parses exact decimal strings without IEEE-754 drift', () {
      expect(MoneyUtils.parseRupeesToPaise('1.005'), 101);
      expect(MoneyUtils.parseRupeesToPaise('1.004'), 100);
      expect(MoneyUtils.parseRupeesToPaise('1.999'), 200);
      expect(MoneyUtils.parseRupeesToPaise('19.99'), 1999);
      expect(MoneyUtils.parseRupeesToPaise('0.1'), 10);
      expect(MoneyUtils.parseRupeesToPaise('.5'), 50);
      expect(MoneyUtils.parseRupeesToPaise('42.'), 4200);
      expect(MoneyUtils.parseRupeesToPaise('0'), 0);
    });

    test('strips currency symbol, commas, whitespace, and leading plus', () {
      expect(MoneyUtils.parseRupeesToPaise('₹ 1,234.50'), 123450);
      expect(MoneyUtils.parseRupeesToPaise('  ₹1,00,000.00  '), 10000000);
      expect(MoneyUtils.parseRupeesToPaise('+250.75'), 25075);
    });

    test('rejects invalid, scientific notation, and negative strings', () {
      expect(MoneyUtils.parseRupeesToPaise(''), isNull);
      expect(MoneyUtils.parseRupeesToPaise('   '), isNull);
      expect(MoneyUtils.parseRupeesToPaise('.'), isNull);
      expect(MoneyUtils.parseRupeesToPaise('1e307'), isNull);
      expect(MoneyUtils.parseRupeesToPaise('-10.00'), isNull);
      expect(MoneyUtils.parseRupeesToPaise('12.34.56'), isNull);
      expect(MoneyUtils.parseRupeesToPaise('abc'), isNull);
    });

    test('enforces max rupee and max paise bounds', () {
      expect(MoneyUtils.parseRupeesToPaise('99999999.99'), MoneyUtils.maxPaise);
      expect(MoneyUtils.parseRupeesToPaise('99999999'), 9999999900);
      expect(MoneyUtils.parseRupeesToPaise('99999999.999'), isNull);
      expect(MoneyUtils.parseRupeesToPaise('100000000'), isNull);
      expect(MoneyUtils.parseRupeesToPaise('999999999999'), isNull);
    });
  });

  group('MoneyUtils worldwide currencies', () {
    tearDown(() => MoneyUtils.setCurrencyByCode('INR'));

    test('formats USD, EUR, GBP with global 3-digit grouping', () {
      MoneyUtils.setCurrencyByCode('USD');
      expect(MoneyUtils.formatAmount(123456789), r'$1,234,567.89');
      expect(MoneyUtils.formatAmountCompact(150000000), r'$1.5M');

      MoneyUtils.setCurrencyByCode('EUR');
      expect(MoneyUtils.formatAmount(10000000), '€100,000.00');

      MoneyUtils.setCurrencyByCode('GBP');
      expect(MoneyUtils.formatAmount(-5050), '-£50.50');
    });

    test('formats zero-decimal JPY cleanly without decimal digits', () {
      MoneyUtils.setCurrencyByCode('JPY');
      expect(MoneyUtils.formatAmount(150000), '¥1,500');
      expect(MoneyUtils.formatForInput(150000), '1500');
      expect(MoneyUtils.parseAmountToMinorUnits('¥1,500'), 150000);
    });

    test('parses international symbols safely', () {
      expect(MoneyUtils.parseAmountToMinorUnits(r'$1,234.50'), 123450);
      expect(MoneyUtils.parseAmountToMinorUnits('€ 99.25'), 9925);
      expect(MoneyUtils.parseAmountToMinorUnits('GBP 42.10'), 4210);
      expect(MoneyUtils.parseAmountToMinorUnits('AED 500'), 50000);
    });

    test('detectCurrencyForCountry resolves major launch regions', () {
      expect(MoneyUtils.detectCurrencyForCountry('US').code, 'USD');
      expect(MoneyUtils.detectCurrencyForCountry('GB').code, 'GBP');
      expect(MoneyUtils.detectCurrencyForCountry('DE').code, 'EUR');
      expect(MoneyUtils.detectCurrencyForCountry('JP').code, 'JPY');
      expect(MoneyUtils.detectCurrencyForCountry('AE').code, 'AED');
      expect(MoneyUtils.detectCurrencyForCountry('SG').code, 'SGD');
      expect(MoneyUtils.detectCurrencyForCountry('IN').code, 'INR');
      expect(MoneyUtils.detectCurrencyForCountry(null).code, 'USD');
    });
  });
}
