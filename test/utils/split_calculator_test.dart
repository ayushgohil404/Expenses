import 'package:expenses/models/expense.dart';
import 'package:expenses/utils/money_utils.dart';
import 'package:expenses/utils/split_calculator.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('SplitCalculator defaults', () {
    test('defaultParts assigns 1.0 to each participant', () {
      final parts = SplitCalculator.defaultParts(['u1', 'u2', 'u3']);
      expect(parts, {'u1': 1.0, 'u2': 1.0, 'u3': 1.0});
    });

    test('defaultPercentages returns empty map for empty participants', () {
      expect(SplitCalculator.defaultPercentages(const []), isEmpty);
    });

    test('defaultPercentages sums cleanly to 100.00 for 3 participants', () {
      final pcts = SplitCalculator.defaultPercentages(['u1', 'u2', 'u3']);
      expect(pcts['u1'], 33.33);
      expect(pcts['u2'], 33.33);
      expect(pcts['u3'], 33.34);

      final sum = pcts.values.fold<double>(0, (acc, v) => acc + v);
      expect(sum, closeTo(100.0, 0.0001));
    });

    test('defaultPercentages always passes percentage validation for 1..12 users', () {
      for (var n = 1; n <= 12; n++) {
        final ids = List.generate(n, (i) => 'u$i');
        final pcts = SplitCalculator.defaultPercentages(ids);
        final sum = pcts.values.fold<double>(0, (acc, v) => acc + v);
        expect(sum, closeTo(100.0, 0.0001), reason: 'Failed sum for n=$n');

        final result = SplitCalculator.calculate(
          totalPaise: 10001,
          mode: SplitMode.percentage,
          participantIds: ids,
          inputs: pcts,
        );
        expect(result.isValid, isTrue, reason: 'Failed calculate for n=$n');
        final allocated = result.shares.values.fold<int>(0, (a, b) => a + b);
        expect(allocated, 10001);
      }
    });

    test('defaultAmountsInRupees distributes remainder and sums to total', () {
      final amounts = SplitCalculator.defaultAmountsInRupees(
        totalPaise: 100,
        participantIds: ['u1', 'u2', 'u3'],
      );
      expect(amounts, {'u1': 0.34, 'u2': 0.33, 'u3': 0.33});
    });
  });

  group('SplitCalculator top-level validation', () {
    test('rejects empty participants, negative total, and over-max total', () {
      final emptyResult = SplitCalculator.calculate(
        totalPaise: 1000,
        mode: SplitMode.parts,
        participantIds: const [],
        inputs: const {},
      );
      expect(emptyResult.isValid, isFalse);
      expect(emptyResult.errorMessage, 'Add at least one participant.');

      final negativeResult = SplitCalculator.calculate(
        totalPaise: -1,
        mode: SplitMode.parts,
        participantIds: const ['u1'],
        inputs: const {'u1': 1},
      );
      expect(negativeResult.isValid, isFalse);
      expect(negativeResult.errorMessage, 'Total amount cannot be negative.');

      final overMaxResult = SplitCalculator.calculate(
        totalPaise: MoneyUtils.maxPaise + 1,
        mode: SplitMode.parts,
        participantIds: const ['u1'],
        inputs: const {'u1': 1},
      );
      expect(overMaxResult.isValid, isFalse);
      expect(
        overMaxResult.errorMessage,
        'Total amount exceeds maximum supported limit.',
      );
    });
  });

  group('SplitCalculator.calculate - SplitMode.parts (Hamilton)', () {
    test('allocates 101 paise equally among 3 as [34, 34, 33]', () {
      final result = SplitCalculator.calculate(
        totalPaise: 101,
        mode: SplitMode.parts,
        participantIds: const ['u1', 'u2', 'u3'],
        inputs: const {'u1': 1, 'u2': 1, 'u3': 1},
      );

      expect(result.isValid, isTrue);
      expect(result.errorMessage, isNull);
      expect(result.shares, {'u1': 34, 'u2': 34, 'u3': 33});
    });

    test('allocates proportional 2:1 parts using largest remainder', () {
      final exact = SplitCalculator.calculate(
        totalPaise: 300,
        mode: SplitMode.parts,
        participantIds: const ['u1', 'u2'],
        inputs: const {'u1': 2, 'u2': 1},
      );
      expect(exact.isValid, isTrue);
      expect(exact.shares, {'u1': 200, 'u2': 100});

      final withRemainder = SplitCalculator.calculate(
        totalPaise: 100,
        mode: SplitMode.parts,
        participantIds: const ['u1', 'u2'],
        inputs: const {'u1': 2, 'u2': 1},
      );
      expect(withRemainder.isValid, isTrue);
      expect(withRemainder.shares, {'u1': 67, 'u2': 33});
    });

    test('handles zero total, zero-weight participant, and maxPaise safely', () {
      final zeroTotal = SplitCalculator.calculate(
        totalPaise: 0,
        mode: SplitMode.parts,
        participantIds: const ['u1', 'u2'],
        inputs: const {'u1': 1, 'u2': 2},
      );
      expect(zeroTotal.isValid, isTrue);
      expect(zeroTotal.shares, {'u1': 0, 'u2': 0});

      final zeroWeight = SplitCalculator.calculate(
        totalPaise: 500,
        mode: SplitMode.parts,
        participantIds: const ['u1', 'u2'],
        inputs: const {'u1': 1, 'u2': 0},
      );
      expect(zeroWeight.isValid, isTrue);
      expect(zeroWeight.shares, {'u1': 500, 'u2': 0});

      final maxSplit = SplitCalculator.calculate(
        totalPaise: MoneyUtils.maxPaise,
        mode: SplitMode.parts,
        participantIds: const ['u1', 'u2', 'u3'],
        inputs: const {'u1': 1, 'u2': 1, 'u3': 1},
      );
      expect(maxSplit.isValid, isTrue);
      expect(
        maxSplit.shares.values.fold<int>(0, (a, b) => a + b),
        MoneyUtils.maxPaise,
      );
    });

    test('rejects invalid or zero total parts with clear error messages', () {
      final zeroParts = SplitCalculator.calculate(
        totalPaise: 1000,
        mode: SplitMode.parts,
        participantIds: const ['u1', 'u2'],
        inputs: const {'u1': 0, 'u2': 0},
      );
      expect(zeroParts.isValid, isFalse);
      expect(zeroParts.errorMessage, 'Total parts must be greater than 0.');

      for (final bad in [-1.0, double.nan, double.infinity, 1e10]) {
        final badParts = SplitCalculator.calculate(
          totalPaise: 1000,
          mode: SplitMode.parts,
          participantIds: const ['u1', 'u2'],
          inputs: {'u1': bad, 'u2': 1},
        );
        expect(badParts.isValid, isFalse);
        expect(
          badParts.errorMessage,
          'Parts must be valid non-negative numbers.',
        );
      }
    });
  });

  group('SplitCalculator.calculate - SplitMode.percentage', () {
    test('allocates 70/30 percentages accurately', () {
      final result = SplitCalculator.calculate(
        totalPaise: 1000,
        mode: SplitMode.percentage,
        participantIds: const ['u1', 'u2'],
        inputs: const {'u1': 70, 'u2': 30},
      );

      expect(result.isValid, isTrue);
      expect(result.shares, {'u1': 700, 'u2': 300});
    });

    test('allows rounding within 0.01% tolerance', () {
      final result = SplitCalculator.calculate(
        totalPaise: 100,
        mode: SplitMode.percentage,
        participantIds: const ['u1', 'u2', 'u3'],
        inputs: const {'u1': 33.333, 'u2': 33.333, 'u3': 33.333},
      );

      expect(result.isValid, isTrue);
      expect(result.shares, {'u1': 34, 'u2': 33, 'u3': 33});
    });

    test('rejects percentages under/over 100% and negative values', () {
      final under = SplitCalculator.calculate(
        totalPaise: 1000,
        mode: SplitMode.percentage,
        participantIds: const ['u1', 'u2'],
        inputs: const {'u1': 60, 'u2': 30},
      );
      expect(under.isValid, isFalse);
      expect(
        under.errorMessage,
        'Percentages must total 100% (10.00% left to assign).',
      );

      final over = SplitCalculator.calculate(
        totalPaise: 1000,
        mode: SplitMode.percentage,
        participantIds: const ['u1', 'u2'],
        inputs: const {'u1': 70, 'u2': 40},
      );
      expect(over.isValid, isFalse);
      expect(
        over.errorMessage,
        'Percentages must total 100% (10.00% over 100%).',
      );

      final negative = SplitCalculator.calculate(
        totalPaise: 1000,
        mode: SplitMode.percentage,
        participantIds: const ['u1', 'u2'],
        inputs: const {'u1': -10, 'u2': 110},
      );
      expect(negative.isValid, isFalse);
      expect(negative.errorMessage, 'Percentages cannot be negative.');
    });
  });

  group('SplitCalculator.calculate - SplitMode.amount', () {
    test('accepts exact rupee amounts matching totalPaise', () {
      final result = SplitCalculator.calculate(
        totalPaise: 10000,
        mode: SplitMode.amount,
        participantIds: const ['u1', 'u2'],
        inputs: const {'u1': 60.50, 'u2': 39.50},
      );

      expect(result.isValid, isTrue);
      expect(result.shares, {'u1': 6050, 'u2': 3950});
    });

    test('reports exact remaining or overage hint when amounts do not match', () {
      final under = SplitCalculator.calculate(
        totalPaise: 10000,
        mode: SplitMode.amount,
        participantIds: const ['u1', 'u2'],
        inputs: const {'u1': 50, 'u2': 30},
      );
      expect(under.isValid, isFalse);
      expect(under.shares, {'u1': 5000, 'u2': 3000});
      expect(
        under.errorMessage,
        'Split amount must match total (₹20.00 left to assign).',
      );

      final over = SplitCalculator.calculate(
        totalPaise: 10000,
        mode: SplitMode.amount,
        participantIds: const ['u1', 'u2'],
        inputs: const {'u1': 60, 'u2': 50},
      );
      expect(over.isValid, isFalse);
      expect(over.shares, {'u1': 6000, 'u2': 5000});
      expect(
        over.errorMessage,
        'Split amount must match total (Over by ₹10.00).',
      );
    });

    test('rejects negative, NaN, or out-of-range exact amounts', () {
      for (final bad in [
        -1.0,
        double.nan,
        double.infinity,
        MoneyUtils.maxRupees + 1.0,
      ]) {
        final result = SplitCalculator.calculate(
          totalPaise: 1000,
          mode: SplitMode.amount,
          participantIds: const ['u1', 'u2'],
          inputs: {'u1': bad, 'u2': 10},
        );
        expect(result.isValid, isFalse);
        expect(
          result.errorMessage,
          'Amount cannot be negative or exceed limit.',
        );
      }
    });
  });
}
