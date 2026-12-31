import '../models/expense.dart';
import 'money_utils.dart';

/// Result returned by [SplitCalculator.calculate].
class SplitCalculationResult {
  final Map<String, int> shares;
  final String? errorMessage;

  const SplitCalculationResult({required this.shares, this.errorMessage});

  bool get isValid => errorMessage == null;
}

/// Deterministic, integer-paise bill-splitting engine supporting proportional
/// parts, percentages, and exact rupee amounts.
class SplitCalculator {
  SplitCalculator._();

  static Map<String, double> defaultParts(List<String> participantIds) {
    return {for (final uid in participantIds) uid: 1.0};
  }

  static Map<String, double> defaultPercentages(List<String> participantIds) {
    if (participantIds.isEmpty) return {};
    final count = participantIds.length;
    final basePercent = ((100 / count) * 100).floor() / 100;
    final result = <String, double>{};
    double used = 0;
    for (int i = 0; i < count; i++) {
      final uid = participantIds[i];
      if (i == count - 1) {
        final remaining = ((100 - used) * 100).round() / 100;
        result[uid] = remaining;
      } else {
        result[uid] = basePercent;
        used += basePercent;
      }
    }
    return result;
  }

  static Map<String, double> defaultAmountsInRupees({
    required int totalPaise,
    required List<String> participantIds,
  }) {
    final equalSplit = calculate(
      totalPaise: totalPaise,
      mode: SplitMode.parts,
      participantIds: participantIds,
      inputs: defaultParts(participantIds),
    );
    return equalSplit.shares.map(
      (uid, paise) => MapEntry(uid, paise / 100),
    );
  }

  static SplitCalculationResult calculate({
    required int totalPaise,
    required SplitMode mode,
    required List<String> participantIds,
    required Map<String, double> inputs,
  }) {
    if (participantIds.isEmpty) {
      return const SplitCalculationResult(
        shares: {},
        errorMessage: 'Add at least one participant.',
      );
    }
    if (totalPaise < 0) {
      return const SplitCalculationResult(
        shares: {},
        errorMessage: 'Total amount cannot be negative.',
      );
    }
    if (totalPaise > MoneyUtils.maxPaise) {
      return const SplitCalculationResult(
        shares: {},
        errorMessage: 'Total amount exceeds maximum supported limit.',
      );
    }

    switch (mode) {
      case SplitMode.parts:
        return _calculateByParts(totalPaise, participantIds, inputs);
      case SplitMode.amount:
        return _calculateByExactAmount(totalPaise, participantIds, inputs);
      case SplitMode.percentage:
        return _calculateByPercentage(totalPaise, participantIds, inputs);
    }
  }

  static SplitCalculationResult _calculateByParts(
    int totalPaise,
    List<String> participantIds,
    Map<String, double> inputs,
  ) {
    final weights = <String, double>{};
    double totalParts = 0;
    for (final uid in participantIds) {
      final part = inputs[uid] ?? 1.0;
      if (part < 0 || part.isNaN || part.isInfinite || part > 1e9) {
        return const SplitCalculationResult(
          shares: {},
          errorMessage: 'Parts must be valid non-negative numbers.',
        );
      }
      weights[uid] = part;
      totalParts += part;
    }
    if (totalParts <= 0) {
      return const SplitCalculationResult(
        shares: {},
        errorMessage: 'Total parts must be greater than 0.',
      );
    }
    final shares = _allocateLargestRemainder(
      totalPaise: totalPaise,
      participantIds: participantIds,
      weights: weights,
    );
    return SplitCalculationResult(shares: shares);
  }

  static SplitCalculationResult _calculateByPercentage(
    int totalPaise,
    List<String> participantIds,
    Map<String, double> inputs,
  ) {
    final weights = <String, double>{};
    double totalPercent = 0;
    for (final uid in participantIds) {
      final percent = inputs[uid] ?? 0;
      if (percent < 0 || percent.isNaN || percent.isInfinite) {
        return const SplitCalculationResult(
          shares: {},
          errorMessage: 'Percentages cannot be negative.',
        );
      }
      weights[uid] = percent;
      totalPercent += percent;
    }
    if ((totalPercent - 100.0).abs() > 0.01) {
      final diff = 100.0 - totalPercent;
      final hint = diff > 0
          ? '${diff.toStringAsFixed(2)}% left to assign'
          : '${diff.abs().toStringAsFixed(2)}% over 100%';
      return SplitCalculationResult(
        shares: const {},
        errorMessage: 'Percentages must total 100% ($hint).',
      );
    }
    final shares = _allocateLargestRemainder(
      totalPaise: totalPaise,
      participantIds: participantIds,
      weights: weights,
    );
    return SplitCalculationResult(shares: shares);
  }

  static SplitCalculationResult _calculateByExactAmount(
    int totalPaise,
    List<String> participantIds,
    Map<String, double> inputs,
  ) {
    final shares = <String, int>{};
    int assignedPaise = 0;
    for (final uid in participantIds) {
      final rupees = inputs[uid] ?? 0;
      if (rupees < 0 ||
          rupees.isInfinite ||
          rupees.isNaN ||
          rupees > MoneyUtils.maxRupees) {
        return const SplitCalculationResult(
          shares: {},
          errorMessage: 'Amount cannot be negative or exceed limit.',
        );
      }
      final paise = MoneyUtils.parseRupeesToPaise(rupees.toStringAsFixed(2)) ??
          (rupees * 100).round();
      shares[uid] = paise;
      assignedPaise += paise;
    }
    final diffPaise = totalPaise - assignedPaise;
    if (diffPaise != 0) {
      final hint = diffPaise > 0
          ? '${MoneyUtils.formatInr(diffPaise)} left to assign'
          : 'Over by ${MoneyUtils.formatInr(diffPaise.abs())}';
      return SplitCalculationResult(
        shares: shares,
        errorMessage: 'Split amount must match total ($hint).',
      );
    }
    return SplitCalculationResult(shares: shares);
  }

  /// Largest-remainder (Hamilton) integer paise allocation.
  /// Keeps every participant within at most 1 paisa of exact proportionality
  /// and handles arbitrarily large amounts without double overflow.
  static Map<String, int> _allocateLargestRemainder({
    required int totalPaise,
    required List<String> participantIds,
    required Map<String, double> weights,
  }) {
    const scale = 10000;
    final scaledWeights = <String, BigInt>{};
    var totalScaled = BigInt.zero;

    for (final uid in participantIds) {
      final raw = weights[uid] ?? 0;
      final scaled = BigInt.from((raw * scale).round());
      scaledWeights[uid] = scaled > BigInt.zero ? scaled : BigInt.zero;
      totalScaled += scaledWeights[uid]!;
    }

    if (totalScaled == BigInt.zero) {
      return {for (final uid in participantIds) uid: 0};
    }

    final totalBig = BigInt.from(totalPaise);
    final shares = <String, int>{};
    final remainders = <({int index, String uid, BigInt rem})>[];
    var allocated = 0;

    for (var i = 0; i < participantIds.length; i++) {
      final uid = participantIds[i];
      final w = scaledWeights[uid] ?? BigInt.zero;
      if (w == BigInt.zero) {
        shares[uid] = 0;
        continue;
      }
      final numerator = totalBig * w;
      final floorVal = (numerator ~/ totalScaled).toInt();
      final rem = numerator % totalScaled;
      shares[uid] = floorVal;
      allocated += floorVal;
      remainders.add((index: i, uid: uid, rem: rem));
    }

    var leftover = totalPaise - allocated;
    if (leftover > 0 && remainders.isNotEmpty) {
      remainders.sort((a, b) {
        final cmp = b.rem.compareTo(a.rem);
        return cmp != 0 ? cmp : a.index.compareTo(b.index);
      });
      for (var i = 0; i < leftover; i++) {
        final target = remainders[i % remainders.length].uid;
        shares[target] = (shares[target] ?? 0) + 1;
      }
    }

    return {for (final uid in participantIds) uid: shares[uid] ?? 0};
  }
}
