import '../models/app_user.dart';
import '../models/expense.dart';

/// Structured draft extracted by AI from a natural-language sentence or bill photo.
class ExpenseDraft {
  final String? title;
  final int? totalPaise;
  final ExpenseCategory? category;
  final bool? isSplit;
  final SplitMode? splitMode;
  final List<AppUser>? participants;
  final String? paidByUid;
  final Map<String, double>? splitInputs;
  final DateTime? expenseDate;
  final String? receiptUrl;
  final List<String> unmatchedParticipantNames;

  const ExpenseDraft({
    this.title,
    this.totalPaise,
    this.category,
    this.isSplit,
    this.splitMode,
    this.participants,
    this.paidByUid,
    this.splitInputs,
    this.expenseDate,
    this.receiptUrl,
    this.unmatchedParticipantNames = const [],
  });

  ExpenseDraft copyWith({
    String? title,
    int? totalPaise,
    ExpenseCategory? category,
    bool? isSplit,
    SplitMode? splitMode,
    List<AppUser>? participants,
    String? paidByUid,
    Map<String, double>? splitInputs,
    DateTime? expenseDate,
    String? receiptUrl,
    List<String>? unmatchedParticipantNames,
  }) {
    return ExpenseDraft(
      title: title ?? this.title,
      totalPaise: totalPaise ?? this.totalPaise,
      category: category ?? this.category,
      isSplit: isSplit ?? this.isSplit,
      splitMode: splitMode ?? this.splitMode,
      participants: participants ?? this.participants,
      paidByUid: paidByUid ?? this.paidByUid,
      splitInputs: splitInputs ?? this.splitInputs,
      expenseDate: expenseDate ?? this.expenseDate,
      receiptUrl: receiptUrl ?? this.receiptUrl,
      unmatchedParticipantNames:
          unmatchedParticipantNames ?? this.unmatchedParticipantNames,
    );
  }
}

/// One extracted line item from an itemized restaurant or grocery receipt.
class BillLineItem {
  final String id;
  final String name;
  final int quantity;
  final int totalPaise;

  const BillLineItem({
    required this.id,
    required this.name,
    required this.quantity,
    required this.totalPaise,
  });
}

/// Complete itemized bill breakdown extracted by Gemini Vision.
class ItemizedBillDraft {
  final String? merchantTitle;
  final ExpenseCategory? category;
  final DateTime? billDate;
  final List<BillLineItem> items;
  final int taxAndFeesPaise;
  final int discountPaise;
  final int grandTotalPaise;
  final String? receiptUrl;

  const ItemizedBillDraft({
    this.merchantTitle,
    this.category,
    this.billDate,
    required this.items,
    required this.taxAndFeesPaise,
    required this.discountPaise,
    required this.grandTotalPaise,
    this.receiptUrl,
  });
}

/// Structured AI Spending Coach & Financial Insights report.
class AiSpendingInsights {
  final String headline;
  final String topCategorySummary;
  final String splitSummary;
  final List<String> tips;
  final DateTime generatedAt;

  const AiSpendingInsights({
    required this.headline,
    required this.topCategorySummary,
    required this.splitSummary,
    required this.tips,
    required this.generatedAt,
  });
}

/// Extracted details from a UPI payment confirmation screenshot.
class UpiScreenshotExtraction {
  final String? utr;
  final int? amountPaise;
  final String? payeeVpa;
  final String? statusText;

  const UpiScreenshotExtraction({
    this.utr,
    this.amountPaise,
    this.payeeVpa,
    this.statusText,
  });
}
