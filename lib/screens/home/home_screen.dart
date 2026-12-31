import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../../models/app_user.dart';
import '../../models/budget_models.dart';
import '../../models/expense.dart';
import '../../services/budget_service.dart';
import '../../services/rate_limit_service.dart';
import '../../services/voice_assistant_service.dart';
import '../../theme/app_theme.dart';
import '../../utils/money_utils.dart';
import '../../widgets/coach_tour_overlay.dart';
import '../../widgets/dynamic_analytics_card.dart';
import '../../widgets/expense_tile.dart';
import '../../widgets/monetra_kit.dart';
import '../../widgets/motion_primitives.dart';
import '../expense/add_edit_expense_screen.dart';
import '../expense/ai_quick_entry_sheet.dart';
import '../tools/wrapped_and_calculators_sheet.dart';

/// Controls which ledger view toggle is active on the Home Dashboard.
enum AppMode { personal, split }

/// Date scope filter for ledger rows & summary card.
enum LedgerDateFilter { allTime, thisMonth, lastMonth }

enum _SplitSortOrder { newest, highest }

/// Monetra Home Dashboard (Tab 0) + Splits Calendar & Settlement View (Tab 1)
/// with floating bottom dock, Obsidian action shelves, interactive bar chart,
/// weekly calendar strip, and full voice/AI/UPI workflows.
class HomeScreen extends StatefulWidget {
  final AppUser? currentUser;
  final List<AppUser>? availableFriends;
  final List<Expense>? expenses;

  final Future<void> Function(Expense expense)? onSaveExpense;
  final Future<void> Function(String expenseId)? onDeleteExpense;
  final Future<AppUser?> Function(
    BuildContext context,
    List<AppUser> alreadySelected,
  )?
  onPickFriend;
  final Future<String?> Function()? onAttachReceipt;
  final Future<String?> Function(ImageSource source)? onAttachReceiptWithSource;
  final Future<ExpenseDraft?> Function(String sentence)? onParseSentence;
  final Future<List<ExpenseDraft>> Function(String text)?
  onParseMultipleSentences;
  final Future<ExpenseDraft?> Function()? onParseBillImage;
  final Future<ExpenseDraft?> Function(ImageSource source)?
  onParseBillImageWithSource;
  final Future<RateLimitStatus> Function(RateLimitedAction action)? onPeekQuota;
  final Future<void> Function()? onOpenItemizedSplit;
  final Future<void> Function()? onOpenAiCoach;
  final VoidCallback? onOpenProPlan;
  final VoidCallback? onOpenSettings;
  final Future<void> Function(AppUser friend, int amountPaise)?
  onLaunchSettleUpi;
  final Future<void> Function()? onRefresh;
  final Future<void> Function()? onSignOut;
  final String Function()? generateExpenseId;
  final bool showSpotlightTip;
  final int tourReplayNonce;
  final VoidCallback? onDismissSpotlightTip;
  final VoiceAssistantService? voiceService;
  final Future<ExpenseDraft?> Function()? onVoiceEntry;
  final BudgetService? budgetService;
  final VoidCallback? onOpenCalculators;

  const HomeScreen({
    super.key,
    this.currentUser,
    this.availableFriends,
    this.expenses,
    this.onSaveExpense,
    this.onDeleteExpense,
    this.onPickFriend,
    this.onAttachReceipt,
    this.onAttachReceiptWithSource,
    this.onParseSentence,
    this.onParseMultipleSentences,
    this.onParseBillImage,
    this.onParseBillImageWithSource,
    this.onPeekQuota,
    this.onOpenItemizedSplit,
    this.onOpenAiCoach,
    this.onOpenProPlan,
    this.onOpenSettings,
    this.onLaunchSettleUpi,
    this.onRefresh,
    this.onSignOut,
    this.generateExpenseId,
    this.showSpotlightTip = false,
    this.tourReplayNonce = 0,
    this.onDismissSpotlightTip,
    this.voiceService,
    this.onVoiceEntry,
    this.budgetService,
    this.onOpenCalculators,
  });

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int _dockTab = 0; // 0 = Home Dashboard, 1 = Splits Calendar & Settlement
  AppMode _mode = AppMode.personal;
  LedgerDateFilter _dateFilter = LedgerDateFilter.allTime;
  ExpenseCategory? _categoryFilter;
  String _searchQuery = '';
  bool _showSearchBar = false;
  int? _selectedBarIndex;
  bool _friendsBreakdownExpanded = true;

  bool _openSplitsOnly = true;
  _SplitSortOrder _splitSort = _SplitSortOrder.newest;
  late DateTime _selectedCalendarDay;
  bool _filterSplitsBySelectedDay = false;

  final TextEditingController _searchController = TextEditingController();
  final ScrollController _homeScrollController = ScrollController();
  final ScrollController _splitsScrollController = ScrollController();

  late final BudgetService _budgetService;
  BudgetConfig _budgetConfig = const BudgetConfig();
  List<RecurringBill> _recurringBills = const [];
  final Set<String> _collapsingExpenseIds = <String>{};

  bool _tourActive = false;
  final GlobalKey _tourHeaderActionsKey = GlobalKey();
  final GlobalKey _tourModeRowKey = GlobalKey();
  final GlobalKey _tourChartKey = GlobalKey();
  final GlobalKey _tourAddBtnKey = GlobalKey();
  final GlobalKey _tourAiBtnKey = GlobalKey();
  final GlobalKey _tourBudgetBtnKey = GlobalKey();
  final GlobalKey _tourDockKey = GlobalKey();

  static const AppUser _dummyMe = AppUser(
    uid: 'me',
    email: 'me@example.com',
    username: 'you',
    displayName: 'You',
    friendUids: ['friend_a', 'friend_b'],
  );

  static const List<AppUser> _dummyFriends = [
    AppUser(
      uid: 'friend_a',
      email: 'rahul@example.com',
      username: 'rahul',
      displayName: 'Rahul',
      friendUids: ['me'],
    ),
    AppUser(
      uid: 'friend_b',
      email: 'priya@example.com',
      username: 'priya',
      displayName: 'Priya',
      friendUids: ['me'],
    ),
  ];

  late final List<Expense> _localExpenses = [
    Expense(
      id: 'demo_1',
      title: 'Canteen Lunch',
      totalPaise: 6000,
      category: ExpenseCategory.food,
      createdAt: DateTime.now().subtract(const Duration(hours: 2)),
      isSplit: false,
      paidByUid: 'me',
      participantIds: const ['me'],
      shares: const {'me': 6000},
    ),
    Expense(
      id: 'demo_2',
      title: 'Team Coffee',
      totalPaise: 10000,
      category: ExpenseCategory.food,
      createdAt: DateTime.now().subtract(const Duration(hours: 5)),
      isSplit: true,
      paidByUid: 'me',
      splitMode: SplitMode.parts,
      participantIds: const ['me', 'friend_a'],
      shares: const {'me': 5000, 'friend_a': 5000},
    ),
    Expense(
      id: 'demo_3',
      title: 'Auto Ride',
      totalPaise: 8000,
      category: ExpenseCategory.travel,
      createdAt: DateTime.now().subtract(const Duration(days: 1)),
      isSplit: true,
      paidByUid: 'friend_b',
      splitMode: SplitMode.parts,
      participantIds: const ['me', 'friend_b'],
      shares: const {'me': 4000, 'friend_b': 4000},
    ),
  ];

  AppUser get _activeUser => widget.currentUser ?? _dummyMe;
  List<AppUser> get _activeFriends => widget.availableFriends ?? _dummyFriends;
  List<Expense> get _allExpenses => widget.expenses ?? _localExpenses;

  @override
  void initState() {
    super.initState();
    _budgetService = widget.budgetService ?? BudgetService();
    _selectedCalendarDay = _initialCalendarDay();
    _tourActive = widget.showSpotlightTip;
    unawaited(_loadLocalFinanceState());
  }

  @override
  void didUpdateWidget(covariant HomeScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if ((!oldWidget.showSpotlightTip && widget.showSpotlightTip) ||
        widget.tourReplayNonce != oldWidget.tourReplayNonce) {
      if (widget.showSpotlightTip ||
          widget.tourReplayNonce != oldWidget.tourReplayNonce) {
        setState(() {
          _dockTab = 0;
          _tourActive = true;
        });
      }
    }
  }

  Future<void> _loadLocalFinanceState() async {
    final uid = _activeUser.uid;
    final config = await _budgetService.loadBudgetConfig(uid);
    final bills = await _budgetService.loadRecurringBills(uid);
    if (!mounted) return;
    setState(() {
      _budgetConfig = config;
      _recurringBills = bills;
    });
  }

  Future<void> _openBudgetCapEditor() async {
    final tokens = AppTheme.tokensOf(context);
    final amountField = GlobalKey<FormFieldState<String>>();
    final updatedPaise = await showDialog<int>(
      context: context,
      builder: (ctx) => AlertDialog(
        scrollable: true,
        title: const Text('Monthly Budget Cap'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Used to compute your Safe-to-Spend daily allowance.',
              style: TextStyle(color: tokens.textSecondary, fontSize: 13),
            ),
            const SizedBox(height: 12),
            TextFormField(
              key: amountField,
              initialValue: MoneyUtils.formatForInput(
                _budgetConfig.monthlyLimitPaise,
              ),
              validator: _validateAmount,
              autovalidateMode: AutovalidateMode.onUserInteraction,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: InputDecoration(
                prefixText: '${MoneyUtils.currencySymbol.trim()} ',
                labelText: 'Monthly target (${MoneyUtils.currencyCode})',
                hintText: '20000',
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              final field = amountField.currentState!;
              if (field.validate()) {
                Navigator.pop(
                  ctx,
                  MoneyUtils.parseAmountToMinorUnits(field.value!),
                );
              }
            },
            child: const Text('Save Cap'),
          ),
        ],
      ),
    );
    if (updatedPaise == null || !mounted) return;
    final nextConfig = _budgetConfig.copyWith(monthlyLimitPaise: updatedPaise);
    await _budgetService.saveBudgetConfig(_activeUser.uid, nextConfig);
    if (!mounted) return;
    setState(() => _budgetConfig = nextConfig);
    _showMessage('Budget updated to ${MoneyUtils.formatInr(updatedPaise)}/mo');
  }

  Future<void> _openWeeklyWrapped() async {
    final pacing = _budgetService.computePacing(
      expenses: _allExpenses,
      currentUid: _activeUser.uid,
      config: _budgetConfig,
    );
    final wrapped = _budgetService.buildWeeklyWrapped(
      expenses: _allExpenses,
      currentUid: _activeUser.uid,
    );
    await WeeklyWrappedSheet.show(
      context,
      summary: wrapped,
      pacing: pacing,
      voiceService: widget.voiceService,
      isProUser: _activeUser.isProActive,
      onOpenProPlan: _handleOpenProPlan,
    );
  }

  Future<void> _openCalculators() async {
    if (widget.onOpenCalculators != null) {
      widget.onOpenCalculators!();
      return;
    }
    await FinanceCalculatorsSheet.show(
      context,
      isProUser: _activeUser.isProActive,
      onOpenProPlan: _handleOpenProPlan,
    );
  }

  Future<void> _openBudgetAndAnalyticsSheet(List<Expense> modeExpenses) async {
    final tokens = AppTheme.tokensOf(context);
    final isPersonal = _mode == AppMode.personal;
    final myUid = _activeUser.uid;
    final pacing = _budgetService.computePacing(
      expenses: _allExpenses,
      currentUid: myUid,
      config: _budgetConfig,
    );

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (ctx) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Budget & Category Report',
                      style: TextStyle(
                        color: tokens.textPrimary,
                        fontSize: 19,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.35,
                      ),
                    ),
                  ),
                  TextButton.icon(
                    onPressed: () {
                      Navigator.pop(ctx);
                      unawaited(_openWeeklyWrapped());
                    },
                    style: TextButton.styleFrom(
                      minimumSize: const Size(48, 48),
                    ),
                    icon: const Icon(Icons.auto_stories_rounded, size: 18),
                    label: const Text('Wrapped'),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              MonetraDailyPacingCard(
                pacing: pacing,
                onEditBudget: () {
                  Navigator.pop(ctx);
                  unawaited(_openBudgetCapEditor());
                },
                onOpenWrapped: () {
                  Navigator.pop(ctx);
                  unawaited(_openWeeklyWrapped());
                },
              ),
              const SizedBox(height: 14),
              DynamicAnalyticsCard(
                expenses: modeExpenses,
                currentUid: myUid,
                isPersonalMode: isPersonal,
                selectedCategory: _categoryFilter,
                onCategoryTap: (cat) {
                  setState(() => _categoryFilter = cat);
                  Navigator.pop(ctx);
                },
                initiallyExpanded: true,
                margin: EdgeInsets.zero,
              ),
              const SizedBox(height: 14),
              OutlinedButton.icon(
                onPressed: () {
                  Navigator.pop(ctx);
                  unawaited(_openCalculators());
                },
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size.fromHeight(48),
                  shape: const StadiumBorder(),
                ),
                icon: const Icon(Icons.calculate_rounded, size: 18),
                label: const Text('EMI, SIP & Tax Calculators'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  static String? _validateAmount(String? value) {
    final amount = MoneyUtils.parseAmountToMinorUnits(value ?? '');
    return amount == null || amount <= 0
        ? 'Enter a valid amount above zero'
        : null;
  }

  Future<void> _openAddBillSheet() async {
    final form = GlobalKey<FormState>();
    var title = '';
    var amount = 0;
    var dueDay = DateTime.now().day.clamp(1, 28);
    var cadence = RecurringCadence.monthly;

    final created = await showModalBottomSheet<RecurringBill>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) {
          final bottomInset = MediaQuery.of(ctx).viewInsets.bottom;
          return Padding(
            padding: EdgeInsets.fromLTRB(20, 4, 20, 20 + bottomInset),
            child: SingleChildScrollView(
              child: Form(
                key: form,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Text(
                      'Add Recurring Bill',
                      style: TextStyle(
                        fontSize: 19,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      validator: (value) => (value ?? '').trim().isEmpty
                          ? 'Enter a bill name'
                          : null,
                      onSaved: (value) => title = value!.trim(),
                      decoration: const InputDecoration(
                        labelText: 'Subscription / Bill name',
                        hintText: 'e.g. Wi-Fi Fiber, Gym, EMI',
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextFormField(
                      validator: _validateAmount,
                      onSaved: (value) =>
                          amount = MoneyUtils.parseAmountToMinorUnits(value!)!,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: InputDecoration(
                        prefixText: '${MoneyUtils.currencySymbol.trim()} ',
                        labelText: 'Amount',
                        hintText: '999',
                      ),
                    ),
                    const SizedBox(height: 12),
                    MonetraPillSegment<RecurringCadence>(
                      value: cadence,
                      options: const [
                        (value: RecurringCadence.monthly, label: 'Monthly'),
                        (value: RecurringCadence.yearly, label: 'Yearly'),
                        (value: RecurringCadence.weekly, label: 'Weekly'),
                      ],
                      onChanged: (v) => setSheetState(() => cadence = v),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        const Expanded(child: Text('Billing day of month')),
                        DropdownButton<int>(
                          value: dueDay,
                          items: List.generate(
                            28,
                            (i) => DropdownMenuItem(
                              value: i + 1,
                              child: Text('Day ${i + 1}'),
                            ),
                          ),
                          onChanged: (v) {
                            if (v != null) setSheetState(() => dueDay = v);
                          },
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    FilledButton(
                      onPressed: () {
                        if (!form.currentState!.validate()) return;
                        form.currentState!.save();
                        Navigator.pop(
                          ctx,
                          RecurringBill(
                            id: 'bill_${DateTime.now().microsecondsSinceEpoch}',
                            title: title,
                            amountPaise: amount,
                            dueDay: dueDay,
                            category: ExpenseCategory.bills,
                            cadence: cadence,
                          ),
                        );
                      },
                      child: const Text('Save Bill'),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );

    if (created == null || !mounted) return;
    final nextBills = <RecurringBill>[..._recurringBills, created]
      ..sort((a, b) => a.dueDay.compareTo(b.dueDay));
    await _budgetService.saveRecurringBills(_activeUser.uid, nextBills);
    if (!mounted) return;
    setState(() => _recurringBills = nextBills);
    AnimatedSuccessOverlay.show(context, message: 'Added "${created.title}"!');
  }

  Future<void> _removeBill(RecurringBill bill) async {
    final next = _recurringBills.where((b) => b.id != bill.id).toList();
    await _budgetService.saveRecurringBills(_activeUser.uid, next);
    if (!mounted) return;
    setState(() => _recurringBills = next);
  }

  Future<void> _reorderBills(int oldIndex, int newIndex) async {
    final next = List<RecurringBill>.from(_recurringBills);
    final moved = next.removeAt(oldIndex);
    next.insert(newIndex, moved);
    unawaited(HapticFeedback.selectionClick());
    setState(() => _recurringBills = next);
    await _budgetService.saveRecurringBills(_activeUser.uid, next);
  }

  List<String> _participantNamesFor(Expense expense) {
    if (!expense.isSplit) return const <String>[];
    return expense.participantIds.map((uid) {
      if (uid == _activeUser.uid) {
        return _activeUser.displayName.isNotEmpty
            ? _activeUser.displayName
            : 'Y';
      }
      return _resolveFriend(uid).displayName;
    }).toList();
  }

  Future<void> _swipeDeleteWithUndo(Expense expense) async {
    if (widget.onDeleteExpense == null) return;
    unawaited(HapticFeedback.mediumImpact());
    try {
      await widget.onDeleteExpense!(expense.id);
      if (!mounted) return;
      MonetraToastStack.show(
        context,
        message: 'Removed "${expense.title}"',
        actionLabel: widget.onSaveExpense != null ? 'Undo' : null,
        onAction: widget.onSaveExpense == null
            ? null
            : () {
                if (mounted) {
                  setState(() => _collapsingExpenseIds.remove(expense.id));
                }
                unawaited(widget.onSaveExpense!(expense));
              },
      );
    } catch (e) {
      if (mounted) {
        setState(() => _collapsingExpenseIds.remove(expense.id));
      }
      _showMessage('Could not delete expense: $e');
    }
  }

  DateTime _initialCalendarDay() {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final splits = _allExpenses.where((e) => e.isSplit).toList()
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    if (splits.isEmpty) return today;

    final mondayOffset = (today.weekday - DateTime.monday) % 7;
    final weekStart = today.subtract(Duration(days: mondayOffset));
    final weekEnd = weekStart.add(const Duration(days: 7));
    final hasInCurrentWeek = splits.any(
      (e) => !e.createdAt.isBefore(weekStart) && e.createdAt.isBefore(weekEnd),
    );
    if (hasInCurrentWeek) return today;
    final latest = splits.first.createdAt;
    return DateTime(latest.year, latest.month, latest.day);
  }

  @override
  void dispose() {
    _searchController.dispose();
    _homeScrollController.dispose();
    _splitsScrollController.dispose();
    super.dispose();
  }

  Future<void> _openExpenseForm({
    bool? initialIsSplit,
    Expense? existingExpense,
    ExpenseDraft? aiDraft,
  }) async {
    final result = await Navigator.push<ExpenseFormResult>(
      context,
      SmoothPageRoute(
        builder: (_) => AddEditExpenseScreen(
          currentUser: _activeUser,
          availableFriends: _activeFriends,
          initialIsSplit: initialIsSplit ?? (_mode == AppMode.split),
          existingExpense: existingExpense,
          aiDraft: aiDraft,
          onPickFriend: widget.onPickFriend,
          onAttachReceipt: widget.onAttachReceipt,
          onAttachReceiptWithSource: widget.onAttachReceiptWithSource,
          onSaveExpense: _saveExpenseHandler(),
          onDeleteExpense: _deleteExpenseHandler(),
          generateExpenseId: widget.generateExpenseId,
        ),
      ),
    );

    if (result == null || !mounted) return;

    if (result.deletedExpenseId != null) {
      if (widget.expenses == null) {
        setState(() {
          _localExpenses.removeWhere((e) => e.id == result.deletedExpenseId);
        });
      }
      _showMessage('Expense deleted');
    } else if (result.savedExpense != null) {
      final saved = result.savedExpense!;
      if (widget.expenses == null) {
        setState(() {
          final index = _localExpenses.indexWhere((e) => e.id == saved.id);
          if (index >= 0) {
            _localExpenses[index] = saved;
          } else {
            _localExpenses.insert(0, saved);
          }
        });
      }
      AnimatedSuccessOverlay.show(context, message: 'Saved "${saved.title}"!');
    }
  }

  Future<void> Function(Expense expense)? _saveExpenseHandler() {
    if (widget.onSaveExpense == null) return null;
    return widget.onSaveExpense!;
  }

  Future<void> Function(String expenseId)? _deleteExpenseHandler() {
    if (widget.onDeleteExpense == null) return null;
    return widget.onDeleteExpense!;
  }

  Future<void> _openAiQuickEntry() async {
    final outcome = await AiQuickEntrySheet.show(
      context,
      onParseSentence: widget.onParseSentence,
      onParseMultipleSentences: widget.onParseMultipleSentences,
      onParseBillImage: widget.onParseBillImage,
      onParseBillImageWithSource: widget.onParseBillImageWithSource,
      onPeekQuota: widget.onPeekQuota,
      isProUser: _activeUser.isProActive,
      voiceService: widget.voiceService,
    );

    if (outcome == null || !mounted) return;

    if (outcome.openProPlan) {
      _handleOpenProPlan();
      return;
    }
    if (outcome.openItemizedBill) {
      await _handleOpenItemizedSplit();
      return;
    }
    if (outcome.batchDrafts.isNotEmpty) {
      await _saveBatchDrafts(outcome.batchDrafts);
      return;
    }
    if (outcome.openManualWithSentence) {
      await _openExpenseForm(aiDraft: ExpenseDraft(title: outcome.rawSentence));
      return;
    }
    if (outcome.draft != null) {
      await _openExpenseForm(aiDraft: outcome.draft);
    }
  }

  Future<void> _saveBatchDrafts(List<ExpenseDraft> drafts) async {
    var savedCount = 0;
    ExpenseDraft? incompleteDraft;
    final myUid = _activeUser.uid;
    final baseTime = DateTime.now();

    for (var i = 0; i < drafts.length; i++) {
      final d = drafts[i];
      final paise = d.totalPaise ?? 0;
      if (paise <= 0) {
        incompleteDraft ??= d;
        continue;
      }
      final title = (d.title ?? '').trim().isNotEmpty
          ? d.title!.trim()
          : 'Expense ${i + 1}';

      // Resolve any matched participant UIDs while keeping owner included.
      final matchedUids = <String>[myUid];
      if (d.isSplit == true) {
        if (d.participants != null) {
          for (final p in d.participants!) {
            if (p.uid != myUid && !matchedUids.contains(p.uid)) {
              matchedUids.add(p.uid);
            }
          }
        }
        for (final hint in d.unmatchedParticipantNames) {
          final clean = hint.trim().toLowerCase();
          if (clean.isEmpty) continue;
          for (final friend in _activeFriends) {
            if (friend.uid != myUid &&
                !matchedUids.contains(friend.uid) &&
                friend.matchesFriendSearch(clean)) {
              matchedUids.add(friend.uid);
              break;
            }
          }
        }
      }

      final isSplit = d.isSplit == true && matchedUids.length >= 2;
      final shares = <String, int>{};
      if (isSplit) {
        final perPerson = paise ~/ matchedUids.length;
        var rem = paise % matchedUids.length;
        for (final uid in matchedUids) {
          final extra = rem > 0 ? 1 : 0;
          if (rem > 0) rem--;
          shares[uid] = perPerson + extra;
        }
      } else {
        shares[myUid] = paise;
      }

      final id = widget.generateExpenseId != null
          ? widget.generateExpenseId!()
          : 'batch_${baseTime.microsecondsSinceEpoch}_$i';
      final expense = Expense(
        id: id,
        title: title,
        totalPaise: paise,
        category: d.category ?? ExpenseCategory.other,
        createdAt: d.expenseDate ?? baseTime.add(Duration(milliseconds: i)),
        isSplit: isSplit,
        paidByUid: d.paidByUid ?? myUid,
        splitMode: SplitMode.parts,
        participantIds: matchedUids,
        shares: shares,
        receiptUrl: d.receiptUrl,
      );

      if (widget.onSaveExpense != null) {
        await widget.onSaveExpense!(expense);
      } else {
        _localExpenses.insert(0, expense);
      }
      savedCount++;
    }

    if (!mounted) return;
    setState(() {});
    if (savedCount > 0) {
      AnimatedSuccessOverlay.show(
        context,
        message: savedCount == 1
            ? 'Saved 1 expense!'
            : 'Saved $savedCount expenses!',
      );
    }
    if (incompleteDraft != null) {
      await _openExpenseForm(aiDraft: incompleteDraft);
    }
  }

  Future<void> _runVoiceEntry() async {
    if (widget.onVoiceEntry == null) {
      await _openAiQuickEntry();
      return;
    }
    try {
      final draft = await widget.onVoiceEntry!();
      if (!mounted || draft == null) return;
      await _openExpenseForm(aiDraft: draft);
    } catch (e) {
      _showMessage('Voice entry could not complete: $e');
    }
  }

  Future<void> _handleAiAndVoiceAction() async {
    if (widget.onVoiceEntry == null) {
      await _openAiQuickEntry();
      return;
    }
    final tokens = AppTheme.tokensOf(context);
    final choice = await showModalBottomSheet<String>(
      context: context,
      useSafeArea: true,
      showDragHandle: true,
      builder: (ctx) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'AI & Voice Entry',
              style: TextStyle(
                color: tokens.textPrimary,
                fontSize: 18,
                fontWeight: FontWeight.w800,
                letterSpacing: -0.3,
              ),
            ),
            const SizedBox(height: 12),
            _QuickSheetActionTile(
              icon: Icons.mic_rounded,
              title: 'Speak Expense',
              subtitle: 'Hands-free voice logging with Bunny Assistant',
              accent: true,
              onTap: () => Navigator.pop(ctx, 'voice'),
            ),
            const SizedBox(height: 8),
            _QuickSheetActionTile(
              icon: Icons.auto_awesome_rounded,
              title: 'Type or Scan Receipt',
              subtitle: 'Parse natural text or camera/gallery bills',
              onTap: () => Navigator.pop(ctx, 'ai'),
            ),
          ],
        ),
      ),
    );
    if (!mounted || choice == null) return;
    if (choice == 'voice') {
      await _runVoiceEntry();
    } else {
      await _openAiQuickEntry();
    }
  }

  Future<void> _handleOpenItemizedSplit() async {
    if (widget.onOpenItemizedSplit != null) {
      await widget.onOpenItemizedSplit!();
    } else {
      await _openAiQuickEntry();
    }
  }

  Future<void> _handleOpenAiCoach() async {
    if (widget.onOpenAiCoach != null) {
      await widget.onOpenAiCoach!();
    } else {
      await _openAiQuickEntry();
    }
  }

  void _handleOpenProPlan() {
    if (widget.onOpenProPlan != null) {
      widget.onOpenProPlan!();
    } else {
      unawaited(_showProPreviewSheet());
    }
  }

  Future<void> _showProPreviewSheet() async {
    final tokens = AppTheme.tokensOf(context);
    await showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      showDragHandle: true,
      builder: (ctx) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const BunnyMascotStage(pose: BunnyMascotPose.proVip, size: 64),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _activeUser.isProActive
                            ? 'Monetra Pro Active'
                            : 'Monetra Pro VIP',
                        style: TextStyle(
                          color: tokens.textPrimary,
                          fontSize: 19,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -0.3,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        'Unlimited AI bill scans, Daily AI Spending Coach & Priority cloud sync.',
                        style: TextStyle(
                          color: tokens.textSecondary,
                          fontSize: 13,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: () => Navigator.pop(ctx),
              style: FilledButton.styleFrom(
                minimumSize: const Size(double.infinity, 50),
                backgroundColor: AppTheme.cobalt,
                foregroundColor: Colors.white,
              ),
              child: const Text('Got it'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _openQuickActionsMenu() async {
    final tokens = AppTheme.tokensOf(context);
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    final selected = await showGeneralDialog<String>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Close quick actions menu',
      barrierColor: Colors.black54,
      transitionDuration: disableAnimations
          ? Duration.zero
          : const Duration(milliseconds: 200),
      transitionBuilder: (ctx, animation, _, child) {
        if (disableAnimations) return child;
        final curved = MotionSprings.easeOutExpo.transform(animation.value);
        return BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 2.2 * curved, sigmaY: 2.2 * curved),
          child: FadeTransition(
            opacity: animation,
            child: Transform.scale(
              scale: 0.95 + (0.05 * curved),
              alignment: Alignment.bottomRight,
              child: child,
            ),
          ),
        );
      },
      pageBuilder: (ctx, _, _) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 76),
          child: Align(
            alignment: Alignment.bottomRight,
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: 360,
                maxHeight: MediaQuery.of(ctx).size.height * 0.72,
              ),
              child: Material(
                color: tokens.surface,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(24),
                  side: BorderSide(color: tokens.hairline),
                ),
                clipBehavior: Clip.antiAlias,
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        'Quick Actions',
                        style: TextStyle(
                          color: tokens.textPrimary,
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -0.35,
                        ),
                      ),
                      const SizedBox(height: 12),
                      _QuickSheetActionTile(
                        icon: Icons.account_balance_wallet_rounded,
                        title: 'New Personal Expense',
                        subtitle: 'Log solo spending in seconds',
                        accent: true,
                        onTap: () => Navigator.pop(ctx, 'personal'),
                      ),
                      const SizedBox(height: 8),
                      _QuickSheetActionTile(
                        icon: Icons.group_add_rounded,
                        title: 'New Split Expense',
                        subtitle: 'Split equally, by parts, % or exact amounts',
                        onTap: () => Navigator.pop(ctx, 'split'),
                      ),
                      const SizedBox(height: 8),
                      _QuickSheetActionTile(
                        icon: widget.onVoiceEntry != null
                            ? Icons.mic_rounded
                            : Icons.auto_awesome_rounded,
                        title: 'Quick AI & Voice Entry',
                        subtitle: 'Speak or paste payment alerts & receipts',
                        onTap: () => Navigator.pop(
                          ctx,
                          widget.onVoiceEntry != null ? 'voice' : 'ai',
                        ),
                      ),
                      const SizedBox(height: 8),
                      _QuickSheetActionTile(
                        icon: Icons.document_scanner_rounded,
                        title: 'Scan Receipt Photo',
                        subtitle: 'Auto-extract merchant, amount & category',
                        onTap: () => Navigator.pop(ctx, 'scan'),
                      ),
                      const SizedBox(height: 8),
                      _QuickSheetActionTile(
                        icon: Icons.receipt_long_rounded,
                        title: 'Itemized Bill Split',
                        subtitle: 'Assign items per friend + tax split',
                        onTap: () => Navigator.pop(ctx, 'itemized'),
                      ),
                      const SizedBox(height: 8),
                      _QuickSheetActionTile(
                        icon: Icons.auto_stories_rounded,
                        title: 'Weekly Wrapped',
                        subtitle: '7-day spend story + voice summary',
                        onTap: () => Navigator.pop(ctx, 'wrapped'),
                      ),
                      const SizedBox(height: 8),
                      _QuickSheetActionTile(
                        icon: Icons.calculate_rounded,
                        title: MoneyUtils.isInrActive
                            ? 'EMI, SIP & Tax Calculators'
                            : 'EMI, SIP & Budget Planner',
                        subtitle: MoneyUtils.isInrActive
                            ? 'New vs Old Tax Regime & wealth planner'
                            : 'Loan EMI, SIP wealth & 50/30/20 allocator',
                        onTap: () => Navigator.pop(ctx, 'calc'),
                      ),
                      const SizedBox(height: 8),
                      _QuickSheetActionTile(
                        icon: Icons.explore_outlined,
                        title: 'Interactive Button Tour',
                        subtitle: 'Step-by-step guide to every control',
                        onTap: () => Navigator.pop(ctx, 'tour'),
                      ),
                      const SizedBox(height: 8),
                      _QuickSheetActionTile(
                        icon: Icons.calendar_today_rounded,
                        title: 'Add Recurring Bill',
                        subtitle: 'Track monthly subs, EMIs & yearly cost',
                        onTap: () => Navigator.pop(ctx, 'bill'),
                      ),
                      const SizedBox(height: 8),
                      _QuickSheetActionTile(
                        icon: Icons.workspace_premium_rounded,
                        title: _activeUser.isProActive
                            ? 'Monetra Pro Active'
                            : 'Monetra Pro VIP',
                        subtitle: _activeUser.isProActive
                            ? 'View active benefits & AI Coach access'
                            : 'Unlock unlimited AI scans & daily coach',
                        onTap: () => Navigator.pop(ctx, 'pro'),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );

    if (!mounted || selected == null) return;

    switch (selected) {
      case 'personal':
        await _openExpenseForm(initialIsSplit: false);
      case 'split':
        await _openExpenseForm(initialIsSplit: true);
      case 'voice':
        await _runVoiceEntry();
      case 'ai':
        await _openAiQuickEntry();
      case 'wrapped':
        await _openWeeklyWrapped();
      case 'calc':
        await _openCalculators();
      case 'tour':
        _startCoachTour();
      case 'bill':
        await _openAddBillSheet();
      case 'scan':
        if (widget.onParseBillImageWithSource != null) {
          try {
            final draft = await widget.onParseBillImageWithSource!(
              ImageSource.camera,
            );
            if (!mounted) return;
            if (draft != null) {
              await _openExpenseForm(aiDraft: draft);
            }
          } catch (_) {
            if (mounted) await _openAiQuickEntry();
          }
        } else if (widget.onParseBillImage != null) {
          try {
            final draft = await widget.onParseBillImage!();
            if (!mounted) return;
            if (draft != null) {
              await _openExpenseForm(aiDraft: draft);
            }
          } catch (_) {
            if (mounted) await _openAiQuickEntry();
          }
        } else {
          await _openAiQuickEntry();
        }
      case 'itemized':
        await _handleOpenItemizedSplit();
      case 'pro':
        _handleOpenProPlan();
    }
  }

  Future<void> _openSettleUpDialog(AppUser friend, int netPaise) async {
    // netPaise > 0: friend owes me. netPaise < 0: I owe friend.
    final iOweFriend = netPaise < 0;
    final amountPaise = netPaise.abs();
    final payerUid = iOweFriend ? _activeUser.uid : friend.uid;
    final receiverUid = iOweFriend ? friend.uid : _activeUser.uid;

    final action = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Settle Up with ${friend.displayName}'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              iOweFriend
                  ? 'You owe ${friend.displayName} ${MoneyUtils.formatInr(amountPaise)}.'
                  : '${friend.displayName} owes you ${MoneyUtils.formatInr(amountPaise)}.',
              style: AppTheme.tabular(Theme.of(ctx).textTheme.bodyMedium),
            ),
            const SizedBox(height: 10),
            Text(
              'Recording a settlement adds a balancing split entry so your ledger stays accurate.',
              style: Theme.of(ctx).textTheme.bodySmall
                  ?.copyWith(color: Theme.of(ctx).colorScheme.onSurfaceVariant),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
            child: const Text('Cancel'),
          ),
          if (iOweFriend &&
              friend.upiId != null &&
              friend.upiId!.trim().isNotEmpty &&
              widget.onLaunchSettleUpi != null)
            OutlinedButton.icon(
              onPressed: () => Navigator.pop(ctx, 'upi'),
              style: OutlinedButton.styleFrom(minimumSize: const Size(48, 48)),
              icon: const Icon(Icons.qr_code_2, size: 18),
              label: const Text('Pay via UPI'),
            ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, 'record'),
            style: FilledButton.styleFrom(minimumSize: const Size(48, 48)),
            child: const Text('Record Settlement'),
          ),
        ],
      ),
    );

    if (action == null || !mounted) return;

    if (action == 'upi' && widget.onLaunchSettleUpi != null) {
      await widget.onLaunchSettleUpi!(friend, amountPaise);
      if (!mounted) return;
    }

    final settlement = Expense(
      id:
          widget.generateExpenseId?.call() ??
          'settle_${DateTime.now().microsecondsSinceEpoch}',
      title: 'Settlement with ${friend.displayName}',
      totalPaise: amountPaise,
      category: ExpenseCategory.other,
      createdAt: DateTime.now(),
      isSplit: true,
      isSettlement: true,
      paidByUid: payerUid,
      splitMode: SplitMode.amount,
      participantIds: [payerUid, receiverUid],
      shares: {payerUid: 0, receiverUid: amountPaise},
      createdByUid: _activeUser.uid,
    );

    try {
      if (widget.onSaveExpense != null) {
        await widget.onSaveExpense!(settlement);
      } else {
        setState(() => _localExpenses.insert(0, settlement));
      }
      if (!mounted) return;
      AnimatedSuccessOverlay.show(
        context,
        message: 'Saved "${settlement.title}"!',
      );
    } catch (e) {
      _showMessage('Could not record settlement: $e');
    }
  }

  Future<void> _openQuickSettleSheet(Map<String, int> friendBalances) async {
    if (friendBalances.isEmpty) {
      _showMessage('All split balances are already settled!');
      return;
    }
    if (friendBalances.length == 1) {
      final entry = friendBalances.entries.first;
      await _openSettleUpDialog(_resolveFriend(entry.key), entry.value);
      return;
    }
    final tokens = AppTheme.tokensOf(context);
    final entries = friendBalances.entries.toList()
      ..sort((a, b) => b.value.abs().compareTo(a.value.abs()));

    final chosen = await showModalBottomSheet<MapEntry<String, int>>(
      context: context,
      useSafeArea: true,
      showDragHandle: true,
      builder: (ctx) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Choose Friend to Settle',
              style: TextStyle(
                color: tokens.textPrimary,
                fontSize: 18,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 12),
            ...entries.map((entry) {
              final friend = _resolveFriend(entry.key);
              final owesMe = entry.value > 0;
              final amountStr = MoneyUtils.formatInr(entry.value.abs());
              return Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: _QuickSheetActionTile(
                  icon: owesMe
                      ? Icons.south_west_rounded
                      : Icons.north_east_rounded,
                  title: friend.displayName,
                  subtitle: owesMe
                      ? 'Owes you $amountStr'
                      : 'You owe $amountStr',
                  onTap: () => Navigator.pop(ctx, entry),
                ),
              );
            }),
          ],
        ),
      ),
    );
    if (!mounted || chosen == null) return;
    await _openSettleUpDialog(_resolveFriend(chosen.key), chosen.value);
  }

  Future<void> _openRemindFriendsSheet(Map<String, int> friendBalances) async {
    final owedEntries =
        friendBalances.entries.where((e) => e.value > 0).toList()
          ..sort((a, b) => b.value.compareTo(a.value));

    if (owedEntries.isEmpty) {
      _showMessage('No friends currently owe you a balance.');
      return;
    }

    final tokens = AppTheme.tokensOf(context);
    final chosen = await showModalBottomSheet<MapEntry<String, int>>(
      context: context,
      useSafeArea: true,
      showDragHandle: true,
      builder: (ctx) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Copy Split Reminder',
              style: TextStyle(
                color: tokens.textPrimary,
                fontSize: 18,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              'Select a friend to copy a clear settle-up note.',
              style: TextStyle(color: tokens.textSecondary, fontSize: 13),
            ),
            const SizedBox(height: 12),
            ...owedEntries.map((entry) {
              final friend = _resolveFriend(entry.key);
              final amountStr = MoneyUtils.formatInr(entry.value);
              return Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: _QuickSheetActionTile(
                  icon: Icons.content_copy_rounded,
                  title: friend.displayName,
                  subtitle: 'Owes you $amountStr · Tap to copy message',
                  onTap: () => Navigator.pop(ctx, entry),
                ),
              );
            }),
          ],
        ),
      ),
    );
    if (!mounted || chosen == null) return;
    final friend = _resolveFriend(chosen.key);
    final amountStr = MoneyUtils.formatInr(chosen.value);
    final upiPart = (_activeUser.upiId != null && _activeUser.upiId!.isNotEmpty)
        ? ' (UPI: ${_activeUser.upiId})'
        : '';
    await Clipboard.setData(
      ClipboardData(
        text:
            'Hi ${friend.displayName}, quick reminder on our Monetra split balance of $amountStr$upiPart.',
      ),
    );
    _showMessage('Copied reminder for ${friend.displayName}');
  }

  Future<void> _openSplitsGuideSheet() async {
    final tokens = AppTheme.tokensOf(context);
    await showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      showDragHandle: true,
      builder: (ctx) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const BunnyMascotStage(
                  pose: BunnyMascotPose.calendar,
                  size: 62,
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'How Splits & Calendar Work',
                        style: TextStyle(
                          color: tokens.textPrimary,
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        'Net balances automatically offset across every shared bill.',
                        style: TextStyle(
                          color: tokens.textSecondary,
                          fontSize: 13,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            Text(
              '• Tap any day pill on the calendar strip to inspect splits from that day.\n'
              '• Green amounts show what friends owe you; crimson shows what you owe.\n'
              '• Use Pay via UPI or Settle Up to record a balancing settlement.',
              style: TextStyle(
                color: tokens.textPrimary,
                fontSize: 13.5,
                height: 1.5,
              ),
            ),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: () => Navigator.pop(ctx),
              style: FilledButton.styleFrom(
                minimumSize: const Size(double.infinity, 48),
              ),
              child: const Text('Got it'),
            ),
          ],
        ),
      ),
    );
  }

  Map<String, int> _computeFriendNetBalances(List<Expense> splitExpenses) {
    final myUid = _activeUser.uid;
    final byFriend = <String, int>{};

    for (final e in splitExpenses) {
      if (!e.isSplit) continue;
      if (e.paidByUid == myUid) {
        for (final uid in e.participantIds) {
          if (uid == myUid) continue;
          byFriend[uid] = (byFriend[uid] ?? 0) + e.sharePaiseFor(uid);
        }
      } else if (e.participantIds.contains(myUid)) {
        final payer = e.paidByUid;
        byFriend[payer] = (byFriend[payer] ?? 0) - e.sharePaiseFor(myUid);
      }
    }

    byFriend.removeWhere((_, val) => val == 0);
    return byFriend;
  }

  AppUser _resolveFriend(String uid) {
    for (final f in _activeFriends) {
      if (f.uid == uid) return f;
    }
    return AppUser(uid: uid, email: '', displayName: 'Split Member');
  }

  String _resolvePaidByLabel(String paidByUid) {
    if (paidByUid == _activeUser.uid) return 'You';
    for (final friend in _activeFriends) {
      if (friend.uid == paidByUid) return friend.displayName;
    }
    return 'Split Member';
  }

  bool _matchesDateFilter(DateTime dt) {
    final now = DateTime.now();
    switch (_dateFilter) {
      case LedgerDateFilter.allTime:
        return true;
      case LedgerDateFilter.thisMonth:
        return dt.year == now.year && dt.month == now.month;
      case LedgerDateFilter.lastMonth:
        final prevMonth = DateTime(now.year, now.month - 1, 1);
        return dt.year == prevMonth.year && dt.month == prevMonth.month;
    }
  }

  /// Builds 7 monthly bar points anchored to current month (or latest expense
  /// month if all expenses are in an earlier period).
  ({List<MonetraBarPoint> points, List<DateTime> months}) _buildMonthlyBars(
    List<Expense> source, {
    required bool isPersonal,
  }) {
    final myUid = _activeUser.uid;
    final now = DateTime.now();
    var anchor = DateTime(now.year, now.month, 1);

    if (source.isNotEmpty) {
      final newest = source.fold<DateTime>(
        source.first.createdAt,
        (best, e) => e.createdAt.isAfter(best) ? e.createdAt : best,
      );
      final oldestWindowStart = DateTime(now.year, now.month - 6, 1);
      if (newest.isBefore(oldestWindowStart)) {
        anchor = DateTime(newest.year, newest.month, 1);
      }
    }

    const shortMonths = <String>[
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];

    final months = List<DateTime>.generate(
      7,
      (i) => DateTime(anchor.year, anchor.month - (6 - i), 1),
    );

    final points = months.map((m) {
      var sumPaise = 0;
      var count = 0;
      for (final e in source) {
        if (e.createdAt.year == m.year && e.createdAt.month == m.month) {
          final value = isPersonal ? e.sharePaiseFor(myUid) : e.totalPaise;
          sumPaise += value.abs();
          count++;
        }
      }
      return MonetraBarPoint(
        label: shortMonths[m.month - 1],
        paise: sumPaise,
        hint: '$count ${count == 1 ? 'entry' : 'entries'}',
      );
    }).toList();

    return (points: points, months: months);
  }

  void _startCoachTour() {
    setState(() {
      _dockTab = 0;
      _tourActive = true;
    });
  }

  void _finishCoachTour() {
    setState(() => _tourActive = false);
    widget.onDismissSpotlightTip?.call();
  }

  List<CoachTourStep> _buildCoachTourSteps(bool isPersonal) {
    return [
      CoachTourStep(
        id: 'header',
        targetKey: _tourHeaderActionsKey,
        title: 'Monetra Pro & Global Settings',
        description: 'Choose your currency, theme and reminders in Settings. The crown opens Pro.',
        voiceScript: 'Welcome to Monetra! Start in Settings to choose your currency and set reminders.',
        icon: Icons.tune_rounded,
        mascotPose: BunnyMascotPose.proVip,
      ),
      CoachTourStep(
        id: 'mode',
        targetKey: _tourModeRowKey,
        title: 'Personal | Split & Search',
        description: 'Personal shows your share. Split shows shared bills. Search by keyword or category.',
        voiceScript: 'Use Personal and Split to view either your own share or shared bills, and tap the search icon to filter your ledger.',
        icon: Icons.swap_horiz_rounded,
        mascotPose: BunnyMascotPose.handleBadge,
      ),
      CoachTourStep(
        id: 'chart',
        targetKey: _tourChartKey,
        title: 'Spend Chart & AI Insights',
        description: 'Tap any month bar to inspect that month\'s spend total, or tap View AI insights to chat with Bunny AI Coach about your habits.',
        voiceScript: 'Tap any bar to check monthly totals, or tap View AI insights to ask Bunny AI Coach about your spending.',
        icon: Icons.bar_chart_rounded,
        mascotPose: BunnyMascotPose.hero,
      ),
      CoachTourStep(
        id: 'add',
        targetKey: _tourAddBtnKey,
        title: isPersonal ? 'Add Expense' : 'Add Split',
        description: 'Add a purchase here, or share a receipt with Monetra from your photo gallery.',
        voiceScript: 'Tap Add Expense anytime to log a purchase or split a bill with friends, or share a receipt photo directly to Monetra.',
        icon: Icons.add_rounded,
        mascotPose: BunnyMascotPose.voiceGuide,
      ),
      CoachTourStep(
        id: 'ai',
        targetKey: _tourAiBtnKey,
        title: 'AI & Voice Quick Entry',
        description: 'Speak hands-free, paste natural sentences like "Dinner 48 with Maya", or scan receipts and itemized restaurant bills in seconds.',
        voiceScript: 'Tap AI and Voice to speak expenses out loud, type natural notes, or scan receipt photos automatically.',
        icon: Icons.auto_awesome_rounded,
        mascotPose: BunnyMascotPose.voiceGuide,
      ),
      CoachTourStep(
        id: 'budget',
        targetKey: _tourBudgetBtnKey,
        title: 'Budget, Wrapped & Calculators',
        description: 'Track your daily Safe-to-Spend cap, top categories, 7-day Weekly Wrapped story, Loan EMI, SIP, and 50/30/20 or Tax planners.',
        voiceScript: 'Tap Budget and Stats for your Safe to Spend cap, category breakdown, Weekly Wrapped, and smart finance planners.',
        icon: Icons.pie_chart_outline_rounded,
        mascotPose: BunnyMascotPose.calendar,
      ),
      CoachTourStep(
        id: 'dock',
        targetKey: _tourDockKey,
        title: 'Navigation Dock & Quick Menu',
        description: 'Jump between Home, Splits Calendar & Bills, Bunny AI Coach, Pro VIP, or tap the Grid button for Quick Actions and to replay this tour anytime.',
        voiceScript: 'Down here, switch tabs across Home, Calendar Bills, AI Coach, and Pro, or tap the grid icon to replay this tour anytime.',
        icon: Icons.grid_view_rounded,
        mascotPose: BunnyMascotPose.hero,
      ),
    ];
  }

  void _showMessage(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  @override
  Widget build(BuildContext context) {
    final tokens = AppTheme.tokensOf(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final topBg = isDark ? tokens.canvas : tokens.surface;
    final isPersonal = _mode == AppMode.personal;

    return Stack(
      children: [
        ExcludeSemantics(
          excluding: _tourActive && _dockTab == 0,
          child: IgnorePointer(
            ignoring: _tourActive && _dockTab == 0,
            child: Scaffold(
              backgroundColor: topBg,
              extendBody: true,
              bottomNavigationBar: KeyedSubtree(
                key: _tourDockKey,
                child: MonetraFloatingBottomDock(
                  currentIndex: _dockTab,
                  onSelectTab: (idx) {
                    if (idx == 0 || idx == 1) {
                      if (_dockTab != idx) {
                        setState(() => _dockTab = idx);
                      }
                    } else if (idx == 2) {
                      unawaited(_handleOpenAiCoach());
                    } else if (idx == 3) {
                      _handleOpenProPlan();
                    }
                  },
                  onQuickMenu: () => unawaited(_openQuickActionsMenu()),
                ),
              ),
              body: FocusTraversalGroup(
                policy: OrderedTraversalPolicy(),
                child: SafeArea(
                  bottom: false,
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 720),
                      child: DirectionalSlideSwitcher(
                        orderIndex: _dockTab,
                        child: KeyedSubtree(
                          key: ValueKey('dock_tab_$_dockTab'),
                          child: _dockTab == 0
                              ? _buildHomeDashboard(context, tokens, topBg)
                              : _buildSplitsCalendarView(
                                  context,
                                  tokens,
                                  topBg,
                                ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        if (_tourActive && _dockTab == 0)
          Positioned.fill(
            child: MonetraCoachTourOverlay(
              steps: _buildCoachTourSteps(isPersonal),
              voiceService: widget.voiceService,
              onComplete: _finishCoachTour,
              onSkip: _finishCoachTour,
            ),
          ),
      ],
    );
  }

  Widget _buildHomeDashboard(
    BuildContext context,
    MonetraColors tokens,
    Color topBg,
  ) {
    final isPersonal = _mode == AppMode.personal;
    final myUid = _activeUser.uid;
    final query = _searchQuery.trim().toLowerCase();

    final modeExpenses = isPersonal
        ? _allExpenses
              .where((e) => e.participantIds.contains(myUid) && !e.isSettlement)
              .toList()
        : _allExpenses.where((e) => e.isSplit).toList();

    final filteredExpenses = modeExpenses.where((e) {
      if (!_matchesDateFilter(e.createdAt)) return false;
      if (_categoryFilter != null && e.category != _categoryFilter) {
        return false;
      }
      if (query.isNotEmpty) {
        final inTitle = e.title.toLowerCase().contains(query);
        final inCategory = e.category.name.toLowerCase().contains(query);
        final inParticipants = e.participantIds.any((uid) {
          if (uid == myUid) return 'you'.contains(query);
          return _resolveFriend(uid).matchesFriendSearch(query);
        });
        if (!inTitle && !inCategory && !inParticipants) return false;
      }
      return true;
    }).toList()..sort((a, b) => b.createdAt.compareTo(a.createdAt));

    final summaryPaise = isPersonal
        ? filteredExpenses.fold<int>(
            0,
            (sum, e) => sum + e.sharePaiseFor(myUid),
          )
        : filteredExpenses.fold<int>(
            0,
            (sum, e) => sum + e.netBalancePaiseFor(myUid),
          );

    final friendBalances = isPersonal
        ? const <String, int>{}
        : _computeFriendNetBalances(modeExpenses);
    final hasOffsettingBalances =
        friendBalances.values.any((v) => v > 0) &&
        friendBalances.values.any((v) => v < 0);

    final barData = _buildMonthlyBars(modeExpenses, isPersonal: isPersonal);
    final defaultBarIdx = _defaultActiveBarIndex(barData.points);
    final activeBarIndex = (_selectedBarIndex ?? defaultBarIdx).clamp(
      0,
      barData.points.length - 1,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // 1. Clean Monetra Header
        _buildHomeHeader(tokens),

        // 2. Pinned Mode Pill (`Personal` | `Split`) + Search toggle
        _buildHomeModeRow(tokens),

        // 3. Unified Scrollable Monetra Canvas -> Obsidian Shelf -> White Sheet
        Expanded(
          child: RefreshIndicator(
            onRefresh: widget.onRefresh ?? () async {},
            child: CustomScrollView(
              key: const PageStorageKey<String>('home_dashboard_scroll'),
              controller: _homeScrollController,
              physics: const BouncingScrollPhysics(
                parent: AlwaysScrollableScrollPhysics(),
              ),
              slivers: [
                SliverToBoxAdapter(
                  child: ColoredBox(
                    color: topBg,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _buildHeroKpiRow(
                            tokens,
                            isPersonal: isPersonal,
                            amountPaise: summaryPaise,
                            hasOffsettingBalances: hasOffsettingBalances,
                            selectedBar: barData.points[activeBarIndex],
                            prevBar: activeBarIndex > 0
                                ? barData.points[activeBarIndex - 1]
                                : null,
                            entryCount: filteredExpenses.length,
                          ),
                          const SizedBox(height: 12),
                          KeyedSubtree(
                            key: _tourChartKey,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                LayoutBuilder(
                                  builder: (context, constraints) {
                                    // Keep all seven months, with the newest one
                                    // visible and touch targets at least 48 dp wide.
                                    final barWidth = math.max(
                                      48.0,
                                      MediaQuery.textScalerOf(context)
                                          .scale(36),
                                    );
                                    return SingleChildScrollView(
                                      scrollDirection: Axis.horizontal,
                                      reverse: true,
                                      child: SizedBox(
                                        width: math.max(
                                          constraints.maxWidth,
                                          barData.points.length * barWidth,
                                        ),
                                        child: MonetraBarChart(
                                          points: barData.points,
                                          selectedIndex: activeBarIndex,
                                          height: 134,
                                          onSelect: (i) => setState(
                                            () => _selectedBarIndex = i,
                                          ),
                                        ),
                                      ),
                                    );
                                  },
                                ),
                                const SizedBox(height: 10),
                                _buildAiInsightsRow(tokens),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),

                // Signature Obsidian Shelf bridging chart & Elevated White Sheet
                SliverToBoxAdapter(
                  child: Container(
                    decoration: BoxDecoration(
                      color: tokens.obsidian,
                      borderRadius: const BorderRadius.vertical(
                        top: Radius.circular(26),
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        MonetraObsidianShelf(
                          itemKeys: [
                            _tourAddBtnKey,
                            _tourAiBtnKey,
                            _tourBudgetBtnKey,
                          ],
                          actions: [
                            (
                              icon: Icons.add_rounded,
                              label: isPersonal ? 'Add Expense' : 'Add Split',
                              onTap: () => unawaited(
                                _openExpenseForm(initialIsSplit: !isPersonal),
                              ),
                              accent: true,
                            ),
                            (
                              icon: Icons.auto_awesome_rounded,
                              label: 'AI & Voice',
                              onTap: () => unawaited(_handleAiAndVoiceAction()),
                              accent: false,
                            ),
                            (
                              icon: Icons.pie_chart_outline_rounded,
                              label: 'Budget & Stats',
                              onTap: () => unawaited(
                                _openBudgetAndAnalyticsSheet(modeExpenses),
                              ),
                              accent: false,
                            ),
                          ],
                        ),
                        MonetraElevatedSheet(
                          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              if (!_activeUser.isProActive) ...[
                                MonetraProSpotlightRow(
                                  title: 'Upgrade to Monetra Pro',
                                  subtitle: '100/day AI scans & Coach insights',
                                  isProActive: false,
                                  onTap: _handleOpenProPlan,
                                ),
                                const SizedBox(height: 14),
                              ],
                              if (!isPersonal && friendBalances.isNotEmpty) ...[
                                _buildFriendBalancesBlock(
                                  tokens,
                                  friendBalances,
                                ),
                                const SizedBox(height: 14),
                              ],
                              _buildRecentActivityHeader(
                                tokens,
                                filteredExpenses.length,
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),

                if (filteredExpenses.isEmpty)
                  SliverFillRemaining(
                    hasScrollBody: false,
                    child: ColoredBox(
                      color: tokens.surface,
                      child: _buildEmptyState(tokens, isPersonal),
                    ),
                  )
                else ...[
                  DecoratedSliver(
                    decoration: BoxDecoration(color: tokens.surface),
                    sliver: SliverPadding(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                      sliver: SliverList.builder(
                        itemCount: filteredExpenses.length,
                        itemBuilder: (context, index) {
                          final expense = filteredExpenses[index];
                          final collapsed = _collapsingExpenseIds.contains(
                            expense.id,
                          );
                          final tile = ExpenseTile(
                            key: expense.id.isNotEmpty
                                ? ValueKey('${_mode.name}_${expense.id}')
                                : null,
                            animationIndex: index,
                            expense: expense,
                            currentUid: myUid,
                            isPersonalMode: isPersonal,
                            paidByLabel: _resolvePaidByLabel(expense.paidByUid),
                            participantNames: _participantNamesFor(expense),
                            showDivider: index < filteredExpenses.length - 1,
                            onTap: () => unawaited(
                              _openExpenseForm(existingExpense: expense),
                            ),
                          );
                          final wrappedTile = DeleteCollapseRow(
                            collapsed: collapsed,
                            child: tile,
                          );
                          if (widget.onDeleteExpense == null ||
                              expense.id.isEmpty) {
                            return wrappedTile;
                          }
                          return Dismissible(
                            key: ValueKey('swipe_${_mode.name}_${expense.id}'),
                            direction: DismissDirection.endToStart,
                            resizeDuration: const Duration(milliseconds: 220),
                            background: Container(
                              alignment: Alignment.centerRight,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 20,
                              ),
                              decoration: BoxDecoration(
                                color: tokens.negativeBg,
                                borderRadius: BorderRadius.circular(14),
                              ),
                              child: Icon(
                                Icons.delete_outline_rounded,
                                color: tokens.negative,
                              ),
                            ),
                            onDismissed: (_) =>
                                unawaited(_swipeDeleteWithUndo(expense)),
                            child: wrappedTile,
                          );
                        },
                      ),
                    ),
                  ),
                  SliverFillRemaining(
                    hasScrollBody: false,
                    child: ColoredBox(
                      color: tokens.surface,
                      child: const SizedBox(height: 112),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }

  int _defaultActiveBarIndex(List<MonetraBarPoint> points) {
    for (var i = points.length - 1; i >= 0; i--) {
      if (points[i].paise > 0) return i;
    }
    return math.max(0, points.length - 1);
  }

  Widget _buildHomeHeader(MonetraColors tokens) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
      child: Row(
        children: [
          const MonetraLogoMark(size: 32, heroTag: 'brand_logo_hero'),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              'Monetra',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: tokens.textPrimary,
                fontSize: 20,
                fontWeight: FontWeight.w800,
                letterSpacing: -0.45,
              ),
            ),
          ),
          const SizedBox(width: 6),
          KeyedSubtree(
            key: _tourHeaderActionsKey,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                MonetraHeaderIconButton(
                  icon: Icons.workspace_premium_rounded,
                  tooltip: _activeUser.isProActive
                      ? 'Monetra Pro Active'
                      : 'Upgrade to Monetra Pro',
                  highlighted: _activeUser.isProActive,
                  onPressed: _handleOpenProPlan,
                ),
                const SizedBox(width: 6),
                if (widget.onOpenSettings != null)
                  MonetraHeaderIconButton(
                    icon: Icons.tune_rounded,
                    tooltip: 'Account & Settings',
                    onPressed: widget.onOpenSettings,
                  )
                else if (widget.onSignOut != null)
                  MonetraHeaderIconButton(
                    icon: Icons.logout_rounded,
                    tooltip: 'Sign out',
                    onPressed: () => unawaited(widget.onSignOut!()),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildHomeModeRow(MonetraColors tokens) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Padding(
          key: _tourModeRowKey,
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
          child: Row(
            children: [
              Expanded(
                child: Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 270),
                    child: MonetraPillSegment<AppMode>(
                      value: _mode,
                      options: const [
                        (value: AppMode.personal, label: 'Personal'),
                        (value: AppMode.split, label: 'Split'),
                      ],
                      onChanged: (next) {
                        setState(() {
                          _mode = next;
                          _selectedBarIndex = null;
                        });
                      },
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              MonetraHeaderIconButton(
                icon: _showSearchBar
                    ? Icons.search_off_rounded
                    : Icons.search_rounded,
                tooltip: _showSearchBar ? 'Hide search' : 'Search expenses',
                highlighted: _showSearchBar,
                onPressed: () {
                  setState(() {
                    _showSearchBar = !_showSearchBar;
                    if (!_showSearchBar) {
                      _searchController.clear();
                      _searchQuery = '';
                      _categoryFilter = null;
                    }
                  });
                },
              ),
            ],
          ),
        ),
        AnimatedSwitcher(
          duration: MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : const Duration(milliseconds: 240),
          reverseDuration: MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : const Duration(milliseconds: 160),
          switchInCurve: MotionSprings.easeOutExpo,
          switchOutCurve: MotionSprings.easeInFast,
          transitionBuilder: (child, anim) {
            if (MediaQuery.disableAnimationsOf(context)) return child;
            return ClipRect(
              child: Align(
                alignment: Alignment.centerRight,
                widthFactor: anim.value.clamp(0.0, 1.0),
                child: FadeTransition(opacity: anim, child: child),
              ),
            );
          },
          child: _showSearchBar
              ? Padding(
                  key: const ValueKey('search_unrolled'),
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                  child: TextField(
                    controller: _searchController,
                    decoration: InputDecoration(
                      isDense: true,
                      hintText: 'Search by title, category, or friend...',
                      prefixIcon: const Icon(Icons.search_rounded),
                      suffixIcon: _searchQuery.isNotEmpty
                          ? IconButton(
                              icon: const Icon(Icons.clear_rounded),
                              tooltip: 'Clear search',
                              onPressed: () {
                                _searchController.clear();
                                setState(() => _searchQuery = '');
                              },
                            )
                          : null,
                    ),
                    onChanged: (v) => setState(() => _searchQuery = v),
                  ),
                )
              : const SizedBox.shrink(key: ValueKey('search_collapsed')),
        ),
      ],
    );
  }

  Widget _buildHeroKpiRow(
    MonetraColors tokens, {
    required bool isPersonal,
    required int amountPaise,
    required bool hasOffsettingBalances,
    required MonetraBarPoint selectedBar,
    required MonetraBarPoint? prevBar,
    required int entryCount,
  }) {
    final isLargeText = MediaQuery.textScalerOf(context).scale(14) > 22;
    final disableAnimations = MediaQuery.disableAnimationsOf(context);

    final String label;
    final Color amountColor;
    if (isPersonal) {
      label = switch (_dateFilter) {
        LedgerDateFilter.allTime => 'Your Total Spend',
        LedgerDateFilter.thisMonth => 'This Month Spend',
        LedgerDateFilter.lastMonth => 'Last Month Spend',
      };
      amountColor = tokens.textPrimary;
    } else if (amountPaise > 0) {
      label = 'Overall You Get';
      amountColor = tokens.positive;
    } else if (amountPaise < 0) {
      label = 'Overall You Owe';
      amountColor = tokens.negative;
    } else {
      label = hasOffsettingBalances ? 'Offsetting Balances' : 'All Settled';
      amountColor = tokens.textSecondary;
    }

    final labelWidget = AnimatedSwitcher(
      duration: disableAnimations
          ? Duration.zero
          : const Duration(milliseconds: 200),
      child: Text(
        label,
        key: ValueKey(label),
        style: TextStyle(
          color: tokens.textSecondary,
          fontSize: 13.5,
          fontWeight: FontWeight.w600,
          letterSpacing: -0.1,
        ),
      ),
    );

    final counterWidget = Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.baseline,
      textBaseline: TextBaseline.alphabetic,
      children: [
        if (!isPersonal && amountPaise < 0)
          Text(
            '-',
            style: AppTheme.tabular(
              TextStyle(
                fontSize: 32,
                fontWeight: FontWeight.w800,
                letterSpacing: -1.0,
                color: amountColor,
              ),
            ),
          ),
        Flexible(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: AlignmentDirectional.centerStart,
            child: AnimatedCounterText(
              paise: amountPaise.abs(),
              semanticsPrefix: label,
              animateOnMount: true,
              style: TextStyle(
                fontSize: 32,
                fontWeight: FontWeight.w800,
                letterSpacing: -1.0,
                height: 1.08,
                color: amountColor,
              ),
            ),
          ),
        ),
      ],
    );

    final badge = _buildKpiTrendBadge(
      tokens,
      isPersonal: isPersonal,
      amountPaise: amountPaise,
      selectedBar: selectedBar,
      prevBar: prevBar,
      entryCount: entryCount,
    );

    if (isLargeText) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          labelWidget,
          const SizedBox(height: 4),
          counterWidget,
          const SizedBox(height: 8),
          badge,
        ],
      );
    }

    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [labelWidget, const SizedBox(height: 3), counterWidget],
          ),
        ),
        const SizedBox(width: 12),
        badge,
      ],
    );
  }

  Widget _buildKpiTrendBadge(
    MonetraColors tokens, {
    required bool isPersonal,
    required int amountPaise,
    required MonetraBarPoint selectedBar,
    required MonetraBarPoint? prevBar,
    required int entryCount,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final String pillText;
    final String captionText;
    final Color pillBg;
    final Color pillFg;
    final IconData pillIcon;

    if (!isPersonal) {
      if (amountPaise > 0) {
        pillText = '+${MoneyUtils.formatInrCompact(amountPaise)}';
        pillBg = tokens.positiveBg;
        pillFg = tokens.positive;
        pillIcon = Icons.arrow_upward_rounded;
      } else if (amountPaise < 0) {
        pillText = '-${MoneyUtils.formatInrCompact(amountPaise.abs())}';
        pillBg = tokens.negativeBg;
        pillFg = tokens.negative;
        pillIcon = Icons.arrow_downward_rounded;
      } else {
        pillText = '$entryCount splits';
        pillBg = tokens.surfaceSubtle;
        pillFg = tokens.textSecondary;
        pillIcon = Icons.check_circle_outline_rounded;
      }
      captionText =
          '${selectedBar.label}: ${MoneyUtils.formatInrCompact(selectedBar.paise)}';
    } else if (prevBar != null && prevBar.paise > 0 && selectedBar.paise > 0) {
      final deltaPct =
          (((selectedBar.paise - prevBar.paise) / prevBar.paise) * 100).round();
      final isLower = deltaPct <= 0;
      pillText = '${deltaPct > 0 ? '+' : ''}$deltaPct%';
      pillBg = isLower ? tokens.positiveBg : tokens.negativeBg;
      pillFg = isLower ? tokens.positive : tokens.negative;
      pillIcon = isLower
          ? Icons.arrow_downward_rounded
          : Icons.arrow_upward_rounded;
      captionText = '${selectedBar.label} vs ${prevBar.label}';
    } else {
      pillText =
          '${selectedBar.label} · ${MoneyUtils.formatInrCompact(selectedBar.paise)}';
      pillBg = tokens.cobaltTint;
      pillFg = isDark ? const Color(0xFFDBEAFE) : tokens.cobalt;
      pillIcon = Icons.bar_chart_rounded;
      captionText = selectedBar.hint ?? '$entryCount entries';
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.end,
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          decoration: BoxDecoration(
            color: pillBg,
            borderRadius: BorderRadius.circular(999),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(pillIcon, size: 13, color: pillFg),
              const SizedBox(width: 4),
              Flexible(
                child: Text(
                  pillText,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTheme.tabular(
                    TextStyle(
                      color: pillFg,
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 4),
        Text(
          captionText,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: AppTheme.tabular(
            TextStyle(
              color: tokens.textSecondary,
              fontSize: 12,
              fontWeight: FontWeight.w500,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildAiInsightsRow(MonetraColors tokens) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Semantics(
      button: true,
      label: 'View AI insights',
      child: SpringTapScale(
        pressedScale: 0.985,
        onTap: () => unawaited(_handleOpenAiCoach()),
        child: Container(
          constraints: const BoxConstraints(minHeight: 48),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: tokens.surfaceSubtle,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: tokens.hairline),
          ),
          child: Row(
            children: [
              Container(
                width: 32,
                height: 32,
                decoration: BoxDecoration(
                  color: tokens.cobaltTint,
                  borderRadius: BorderRadius.circular(10),
                ),
                alignment: Alignment.center,
                child: Icon(
                  Icons.insights_rounded,
                  size: 18,
                  color: isDark ? const Color(0xFFDBEAFE) : tokens.cobalt,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'View AI insights',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: tokens.textPrimary,
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    letterSpacing: -0.15,
                  ),
                ),
              ),
              Icon(
                Icons.chevron_right_rounded,
                size: 20,
                color: tokens.textSecondary,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildRecentActivityHeader(MonetraColors tokens, int itemCount) {
    final periodLabel = switch (_dateFilter) {
      LedgerDateFilter.allTime => 'All Time',
      LedgerDateFilter.thisMonth => 'This Month',
      LedgerDateFilter.lastMonth => 'Last Month',
    };
    final catLabel = _categoryFilter == null
        ? 'Category'
        : _categoryFilter!.name[0].toUpperCase() +
              _categoryFilter!.name.substring(1);

    return Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 8,
      runSpacing: 6,
      children: [
        Text(
          'Recent Activity ($itemCount)',
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: AppTheme.tabular(
            TextStyle(
              color: tokens.textPrimary,
              fontSize: 16,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.3,
            ),
          ),
        ),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            PopupMenuButton<LedgerDateFilter>(
              tooltip: 'Filter by period',
              initialValue: _dateFilter,
              onSelected: (v) => setState(() => _dateFilter = v),
              itemBuilder: (_) => const [
                PopupMenuItem(
                  value: LedgerDateFilter.allTime,
                  child: Text('All Time'),
                ),
                PopupMenuItem(
                  value: LedgerDateFilter.thisMonth,
                  child: Text('This Month'),
                ),
                PopupMenuItem(
                  value: LedgerDateFilter.lastMonth,
                  child: Text('Last Month'),
                ),
              ],
              child: _CompactDropdownChip(
                label: periodLabel,
                active: _dateFilter != LedgerDateFilter.allTime,
                tokens: tokens,
              ),
            ),
            // A null menu result means cancellation. Wrap a cleared category
            // in a non-null record so "All Categories" still fires onSelected.
            PopupMenuButton<({ExpenseCategory? category})>(
              tooltip: 'Filter by category',
              initialValue: (category: _categoryFilter),
              onSelected: (v) => setState(() => _categoryFilter = v.category),
              itemBuilder: (_) => [
                const PopupMenuItem<({ExpenseCategory? category})>(
                  value: (category: null),
                  child: Text('All Categories'),
                ),
                for (final c in ExpenseCategory.values)
                  PopupMenuItem<({ExpenseCategory? category})>(
                    value: (category: c),
                    child: Text(c.name[0].toUpperCase() + c.name.substring(1)),
                  ),
              ],
              child: _CompactDropdownChip(
                label: catLabel,
                active: _categoryFilter != null,
                tokens: tokens,
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildFriendBalancesBlock(
    MonetraColors tokens,
    Map<String, int> friendBalances, {
    bool showUpiButton = true,
  }) {
    final entries = friendBalances.entries.toList()
      ..sort((a, b) => b.value.abs().compareTo(a.value.abs()));
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    final isLargeText = MediaQuery.textScalerOf(context).scale(14) > 22;

    final hasOwedFriends = friendBalances.values.any((v) => v > 0);
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 6, 14, 10),
      decoration: BoxDecoration(
        color: tokens.canvas,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: tokens.hairline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: () => setState(
                    () =>
                        _friendsBreakdownExpanded = !_friendsBreakdownExpanded,
                  ),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 48),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Flexible(
                          child: Text(
                            'Friend Balances (${entries.length})',
                            style: AppTheme.tabular(
                              TextStyle(
                                color: tokens.textPrimary,
                                fontSize: 15,
                                fontWeight: FontWeight.w700,
                                letterSpacing: -0.2,
                              ),
                            ),
                          ),
                        ),
                        AnimatedRotation(
                          turns: _friendsBreakdownExpanded ? 0.5 : 0.0,
                          duration: disableAnimations
                              ? Duration.zero
                              : const Duration(milliseconds: 220),
                          curve: MotionSprings.easeOutExpo,
                          child: Icon(
                            Icons.expand_more_rounded,
                            color: tokens.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              if (hasOwedFriends) ...[
                const SizedBox(width: 4),
                IconButton(
                  tooltip: 'Copy Split Reminder',
                  constraints: const BoxConstraints(
                    minWidth: 48,
                    minHeight: 48,
                  ),
                  onPressed: () =>
                      unawaited(_openRemindFriendsSheet(friendBalances)),
                  icon: Icon(
                    Icons.notifications_active_outlined,
                    size: 20,
                    color: tokens.cobalt,
                  ),
                ),
              ],
            ],
          ),
          SafeAnimatedSize(
            duration: const Duration(milliseconds: 220),
            curve: MotionSprings.easeOutExpo,
            alignment: Alignment.topCenter,
            child: _friendsBreakdownExpanded
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (var i = 0; i < entries.length; i++) ...[
                        if (i > 0)
                          Divider(
                            height: 1,
                            thickness: 1,
                            color: tokens.hairline,
                          ),
                        _buildFriendBalanceRow(
                          tokens,
                          friend: _resolveFriend(entries[i].key),
                          netPaise: entries[i].value,
                          isLargeText: isLargeText,
                          showUpiButton: showUpiButton,
                        ),
                      ],
                    ],
                  )
                : const SizedBox(width: double.infinity, height: 0),
          ),
        ],
      ),
    );
  }

  Widget _buildFriendBalanceRow(
    MonetraColors tokens, {
    required AppUser friend,
    required int netPaise,
    required bool isLargeText,
    required bool showUpiButton,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final owesMe = netPaise > 0;
    final color = owesMe ? tokens.positive : tokens.negative;
    final signedAmount =
        '${owesMe ? '+' : '-'}${MoneyUtils.formatInr(netPaise.abs())}';
    final hasUpi =
        showUpiButton &&
        !owesMe &&
        friend.upiId != null &&
        friend.upiId!.trim().isNotEmpty &&
        widget.onLaunchSettleUpi != null;

    final initials = friend.displayName.trim().isNotEmpty
        ? friend.displayName.trim()[0].toUpperCase()
        : 'F';

    final avatar = Container(
      width: 40,
      height: 40,
      decoration: BoxDecoration(
        color: owesMe ? tokens.positiveBg : tokens.negativeBg,
        shape: BoxShape.circle,
      ),
      alignment: Alignment.center,
      child: Text(
        initials,
        style: TextStyle(
          color: color,
          fontWeight: FontWeight.w800,
          fontSize: 15,
        ),
      ),
    );

    final infoColumn = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          friend.displayName,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: tokens.textPrimary,
            fontSize: 14.5,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          '${owesMe ? 'Owes you' : 'You owe'} · $signedAmount',
          maxLines: isLargeText ? 2 : 1,
          overflow: TextOverflow.ellipsis,
          style: AppTheme.tabular(
            TextStyle(color: color, fontSize: 13, fontWeight: FontWeight.w600),
          ),
        ),
      ],
    );

    final actionsWrap = Wrap(
      spacing: 8,
      runSpacing: 6,
      alignment: WrapAlignment.end,
      children: [
        if (hasUpi)
          FilledButton.icon(
            onPressed: () =>
                unawaited(widget.onLaunchSettleUpi!(friend, netPaise.abs())),
            style: FilledButton.styleFrom(
              backgroundColor: AppTheme.cobalt,
              foregroundColor: Colors.white,
              minimumSize: const Size(48, 48),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              textStyle: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
              ),
            ),
            icon: const Icon(Icons.qr_code_2_rounded, size: 17),
            label: const Text('Pay via UPI'),
          ),
        OutlinedButton(
          onPressed: () => unawaited(_openSettleUpDialog(friend, netPaise)),
          style: OutlinedButton.styleFrom(
            foregroundColor: isDark ? Colors.white : tokens.obsidian,
            minimumSize: const Size(48, 48),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            side: BorderSide(color: tokens.hairline, width: 1.2),
            textStyle: const TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
            ),
          ),
          child: const Text('Settle Up'),
        ),
      ],
    );

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final shouldStack =
              isLargeText ||
              (hasUpi && constraints.maxWidth < 430) ||
              constraints.maxWidth < 330;
          if (shouldStack) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    avatar,
                    const SizedBox(width: 10),
                    Expanded(child: infoColumn),
                  ],
                ),
                const SizedBox(height: 8),
                Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: actionsWrap,
                ),
              ],
            );
          }
          return Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              avatar,
              const SizedBox(width: 10),
              Expanded(child: infoColumn),
              const SizedBox(width: 8),
              Flexible(child: actionsWrap),
            ],
          );
        },
      ),
    );
  }

  Widget _buildSplitsCalendarView(
    BuildContext context,
    MonetraColors tokens,
    Color topBg,
  ) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final allSplits = _allExpenses.where((e) => e.isSplit).toList();
    final friendBalances = _computeFriendNetBalances(allSplits);

    final normalizedSelected = DateTime(
      _selectedCalendarDay.year,
      _selectedCalendarDay.month,
      _selectedCalendarDay.day,
    );
    final mondayOffset = (normalizedSelected.weekday - DateTime.monday) % 7;
    final weekStart = normalizedSelected.subtract(Duration(days: mondayOffset));

    // Build real dot colors for the visible 7-day strip.
    final weekDotColors = <int, List<Color>>{};
    final myUid = _activeUser.uid;
    var weekSplitCount = 0;
    for (var i = 0; i < 7; i++) {
      final day = weekStart.add(Duration(days: i));
      final daySplits = allSplits.where(
        (e) =>
            e.createdAt.year == day.year &&
            e.createdAt.month == day.month &&
            e.createdAt.day == day.day,
      );
      if (daySplits.isNotEmpty) {
        weekSplitCount += daySplits.length;
        final dayNet = daySplits.fold<int>(
          0,
          (sum, e) => sum + e.netBalancePaiseFor(myUid),
        );
        final dotColor = dayNet > 0
            ? tokens.positive
            : (dayNet < 0 ? tokens.negative : tokens.cobalt);
        weekDotColors[day.day] = [dotColor];
      }
      final dayBills = _recurringBills.where((b) => b.dueDay == day.day);
      if (dayBills.isNotEmpty) {
        weekDotColors.putIfAbsent(day.day, () => []).add(tokens.cobalt);
      }
    }

    final scopedSplits = allSplits.where((e) {
      if (_openSplitsOnly && e.isSettlement) return false;
      if (_filterSplitsBySelectedDay) {
        return e.createdAt.year == normalizedSelected.year &&
            e.createdAt.month == normalizedSelected.month &&
            e.createdAt.day == normalizedSelected.day;
      }
      return true;
    }).toList();

    scopedSplits.sort((a, b) {
      if (_splitSort == _SplitSortOrder.highest) {
        return b.totalPaise.compareTo(a.totalPaise);
      }
      return b.createdAt.compareTo(a.createdAt);
    });

    final openFriendCount = friendBalances.length;
    final summaryText = openFriendCount > 0
        ? 'You have $openFriendCount open ${openFriendCount == 1 ? 'friend balance' : 'friend balances'}'
        : '$weekSplitCount split ${weekSplitCount == 1 ? 'entry' : 'entries'} this week';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // 1. Header (`Splits & Ledger` + Help & Settings buttons)
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  'Splits & Ledger',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: tokens.textPrimary,
                    fontSize: 22,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.5,
                  ),
                ),
              ),
              MonetraHeaderIconButton(
                icon: Icons.help_outline_rounded,
                tooltip: 'How splits work',
                onPressed: () => unawaited(_openSplitsGuideSheet()),
              ),
              const SizedBox(width: 6),
              if (widget.onOpenSettings != null)
                MonetraHeaderIconButton(
                  icon: Icons.tune_rounded,
                  tooltip: 'Account & Settings',
                  onPressed: widget.onOpenSettings,
                )
              else if (widget.onSignOut != null)
                MonetraHeaderIconButton(
                  icon: Icons.logout_rounded,
                  tooltip: 'Sign out',
                  onPressed: () => unawaited(widget.onSignOut!()),
                ),
            ],
          ),
        ),

        // 2. Scrollable Calendar -> Obsidian Shelf -> Elevated Balances & Splits
        Expanded(
          child: RefreshIndicator(
            onRefresh: widget.onRefresh ?? () async {},
            child: CustomScrollView(
              key: const PageStorageKey<String>('splits_calendar_scroll'),
              controller: _splitsScrollController,
              physics: const BouncingScrollPhysics(
                parent: AlwaysScrollableScrollPhysics(),
              ),
              slivers: [
                SliverToBoxAdapter(
                  child: ColoredBox(
                    color: topBg,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _buildSplitsFilterBar(tokens),
                          const SizedBox(height: 12),
                          Text(
                            summaryText,
                            style: AppTheme.tabular(
                              TextStyle(
                                color: tokens.textSecondary,
                                fontSize: 13.5,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ),
                          const SizedBox(height: 8),
                          _buildCalendarSection(
                            tokens,
                            isDark: isDark,
                            weekStart: weekStart,
                            normalizedSelected: normalizedSelected,
                            weekDotColors: weekDotColors,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),

                SliverToBoxAdapter(
                  child: Container(
                    decoration: BoxDecoration(
                      color: tokens.obsidian,
                      borderRadius: const BorderRadius.vertical(
                        top: Radius.circular(26),
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        MonetraObsidianShelf(
                          actions: [
                            (
                              icon: Icons.group_add_rounded,
                              label: 'Add Split',
                              onTap: () => unawaited(
                                _openExpenseForm(initialIsSplit: true),
                              ),
                              accent: true,
                            ),
                            (
                              icon: Icons.handshake_outlined,
                              label: 'Settle Up',
                              onTap: () => unawaited(
                                _openQuickSettleSheet(friendBalances),
                              ),
                              accent: false,
                            ),
                            (
                              icon: Icons.calendar_today_rounded,
                              label: 'Add Bill',
                              onTap: () => unawaited(_openAddBillSheet()),
                              accent: false,
                            ),
                          ],
                        ),
                        MonetraElevatedSheet(
                          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              if (_recurringBills.isNotEmpty) ...[
                                Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        'Upcoming bills',
                                        style: TextStyle(
                                          color: tokens.textPrimary,
                                          fontWeight: FontWeight.w800,
                                          fontSize: 16,
                                          letterSpacing: -0.3,
                                        ),
                                      ),
                                    ),
                                    Text(
                                      '${MoneyUtils.formatInrCompact(_recurringBills.fold<int>(0, (s, b) => s + b.projectedYearlyPaise))}/yr',
                                      style: AppTheme.tabular(
                                        TextStyle(
                                          color: tokens.cobalt,
                                          fontWeight: FontWeight.w700,
                                          fontSize: 12.5,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 6),
                                ReorderableListView.builder(
                                  shrinkWrap: true,
                                  physics: const NeverScrollableScrollPhysics(),
                                  itemCount: _recurringBills.length,
                                  onReorderItem: _reorderBills,
                                  proxyDecorator: (child, index, animation) {
                                    final disable =
                                        MediaQuery.disableAnimationsOf(context);
                                    return AnimatedBuilder(
                                      animation: animation,
                                      builder: (ctx, _) {
                                        final lift = disable
                                            ? 1.0
                                            : (1.0 + 0.03 * animation.value);
                                        return Transform.scale(
                                          scale: lift,
                                          child: Material(
                                            elevation: 6 * animation.value,
                                            color: tokens.surface,
                                            borderRadius: BorderRadius.circular(
                                              14,
                                            ),
                                            shadowColor: tokens.cobalt
                                                .withValues(alpha: 0.25),
                                            child: child,
                                          ),
                                        );
                                      },
                                    );
                                  },
                                  itemBuilder: (ctx, i) {
                                    final bill = _recurringBills[i];
                                    return Column(
                                      key: ValueKey('bill_${bill.id}'),
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        if (i > 0)
                                          Divider(
                                            height: 1,
                                            color: tokens.hairline,
                                          ),
                                        Padding(
                                          padding: const EdgeInsets.symmetric(
                                            vertical: 6,
                                          ),
                                          child: Row(
                                            children: [
                                              ReorderableDragStartListener(
                                                index: i,
                                                child: Padding(
                                                  padding:
                                                      const EdgeInsets.only(
                                                        right: 8,
                                                      ),
                                                  child: Icon(
                                                    Icons
                                                        .drag_indicator_rounded,
                                                    size: 18,
                                                    color: tokens.textSecondary,
                                                  ),
                                                ),
                                              ),
                                              Expanded(
                                                child: Text(
                                                  '${bill.title} · Day ${bill.dueDay}',
                                                  maxLines: 1,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style: TextStyle(
                                                    color: tokens.textPrimary,
                                                    fontSize: 14,
                                                    fontWeight: FontWeight.w600,
                                                  ),
                                                ),
                                              ),
                                              const SizedBox(width: 8),
                                              Text(
                                                MoneyUtils.formatInr(
                                                  bill.amountPaise,
                                                ),
                                                style: AppTheme.tabular(
                                                  TextStyle(
                                                    color: tokens.textPrimary,
                                                    fontWeight: FontWeight.w700,
                                                    fontSize: 14,
                                                  ),
                                                ),
                                              ),
                                              IconButton(
                                                tooltip: 'Remove ${bill.title}',
                                                constraints:
                                                    const BoxConstraints(
                                                      minWidth: 48,
                                                      minHeight: 48,
                                                    ),
                                                onPressed: () => unawaited(
                                                  _removeBill(bill),
                                                ),
                                                icon: Icon(
                                                  Icons.close_rounded,
                                                  size: 18,
                                                  color: tokens.textSecondary,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ],
                                    );
                                  },
                                ),
                                const SizedBox(height: 14),
                              ],
                              if (friendBalances.isNotEmpty) ...[
                                _buildFriendBalancesBlock(
                                  tokens,
                                  friendBalances,
                                  showUpiButton: true,
                                ),
                                const SizedBox(height: 14),
                              ] else ...[
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 14,
                                    vertical: 12,
                                  ),
                                  decoration: BoxDecoration(
                                    color: tokens.positiveBg,
                                    borderRadius: BorderRadius.circular(16),
                                  ),
                                  child: Row(
                                    children: [
                                      Icon(
                                        Icons.check_circle_rounded,
                                        color: tokens.positive,
                                        size: 20,
                                      ),
                                      const SizedBox(width: 10),
                                      Expanded(
                                        child: Text(
                                          'All friend split balances are settled.',
                                          style: TextStyle(
                                            color: tokens.positive,
                                            fontWeight: FontWeight.w700,
                                            fontSize: 13.5,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(height: 14),
                              ],
                              Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  Expanded(
                                    child: Text(
                                      _filterSplitsBySelectedDay
                                          ? 'Activity on ${_formatShortDateLabel(normalizedSelected)}'
                                          : (_openSplitsOnly
                                                ? 'Open Split Activity'
                                                : 'All Split Activity'),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color: tokens.textPrimary,
                                        fontSize: 16,
                                        fontWeight: FontWeight.w800,
                                        letterSpacing: -0.3,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Text(
                                    '${scopedSplits.length} ${scopedSplits.length == 1 ? 'item' : 'items'}',
                                    style: AppTheme.tabular(
                                      TextStyle(
                                        color: tokens.textSecondary,
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),

                if (scopedSplits.isEmpty)
                  SliverFillRemaining(
                    hasScrollBody: false,
                    child: ColoredBox(
                      color: tokens.surface,
                      child: _buildSplitsEmptyState(
                        tokens,
                        dayFiltered: _filterSplitsBySelectedDay,
                        selectedDay: normalizedSelected,
                      ),
                    ),
                  )
                else ...[
                  DecoratedSliver(
                    decoration: BoxDecoration(color: tokens.surface),
                    sliver: SliverPadding(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                      sliver: SliverList.builder(
                        itemCount: scopedSplits.length,
                        itemBuilder: (context, index) {
                          final expense = scopedSplits[index];
                          final collapsed = _collapsingExpenseIds.contains(
                            expense.id,
                          );
                          final tile = DeleteCollapseRow(
                            collapsed: collapsed,
                            child: ExpenseTile(
                              key: expense.id.isNotEmpty
                                  ? ValueKey(
                                      'splits_${_splitSort.name}_${expense.id}',
                                    )
                                  : null,
                              animationIndex: index,
                              expense: expense,
                              currentUid: myUid,
                              isPersonalMode: false,
                              paidByLabel: _resolvePaidByLabel(
                                expense.paidByUid,
                              ),
                              participantNames: _participantNamesFor(expense),
                              showDivider: index < scopedSplits.length - 1,
                              onTap: () => unawaited(
                                _openExpenseForm(existingExpense: expense),
                              ),
                            ),
                          );
                          if (widget.onDeleteExpense == null ||
                              expense.id.isEmpty) {
                            return tile;
                          }
                          return Dismissible(
                            key: ValueKey('swipe_split_${expense.id}'),
                            direction: DismissDirection.endToStart,
                            resizeDuration: const Duration(milliseconds: 220),
                            background: Container(
                              alignment: Alignment.centerRight,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 20,
                              ),
                              decoration: BoxDecoration(
                                color: tokens.negativeBg,
                                borderRadius: BorderRadius.circular(14),
                              ),
                              child: Icon(
                                Icons.delete_outline_rounded,
                                color: tokens.negative,
                              ),
                            ),
                            onDismissed: (_) =>
                                unawaited(_swipeDeleteWithUndo(expense)),
                            child: tile,
                          );
                        },
                      ),
                    ),
                  ),
                  SliverFillRemaining(
                    hasScrollBody: false,
                    child: ColoredBox(
                      color: tokens.surface,
                      child: const SizedBox(height: 112),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildSplitsFilterBar(MonetraColors tokens) {
    final isLargeText = MediaQuery.textScalerOf(context).scale(14) > 22;
    final segment = FittedBox(
      fit: BoxFit.scaleDown,
      alignment: AlignmentDirectional.centerStart,
      child: MonetraPillSegment<bool>(
        value: _openSplitsOnly,
        options: const [
          (value: true, label: 'Open Splits'),
          (value: false, label: 'All Activity'),
        ],
        onChanged: (v) => setState(() => _openSplitsOnly = v),
      ),
    );
    final sortPill = _buildSortPill(tokens);

    if (isLargeText) {
      return Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 8,
        runSpacing: 8,
        children: [segment, sortPill],
      );
    }

    return Row(
      children: [
        Expanded(
          child: Align(
            alignment: AlignmentDirectional.centerStart,
            child: segment,
          ),
        ),
        const SizedBox(width: 8),
        sortPill,
      ],
    );
  }

  Widget _buildCalendarSection(
    MonetraColors tokens, {
    required bool isDark,
    required DateTime weekStart,
    required DateTime normalizedSelected,
    required Map<int, List<Color>> weekDotColors,
  }) {
    final isLargeText = MediaQuery.textScalerOf(context).scale(14) > 22;

    final weekLabel = Text(
      _formatWeekRangeLabel(weekStart),
      style: AppTheme.tabular(
        TextStyle(
          color: tokens.textPrimary,
          fontSize: 14,
          fontWeight: FontWeight.w700,
        ),
      ),
    );

    final navControls = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (_filterSplitsBySelectedDay)
          Flexible(
            child: Padding(
              padding: const EdgeInsets.only(right: 4),
              child: _MonetraFilterPill(
                label: 'All days',
                selected: false,
                tokens: tokens,
                isDark: isDark,
                onTap: () => setState(() => _filterSplitsBySelectedDay = false),
              ),
            ),
          ),
        MonetraHeaderIconButton(
          icon: Icons.chevron_left_rounded,
          tooltip: 'Previous week',
          onPressed: () => setState(() {
            _selectedCalendarDay = _selectedCalendarDay.subtract(
              const Duration(days: 7),
            );
          }),
        ),
        const SizedBox(width: 6),
        MonetraHeaderIconButton(
          icon: Icons.chevron_right_rounded,
          tooltip: 'Next week',
          onPressed: () => setState(() {
            _selectedCalendarDay = _selectedCalendarDay.add(
              const Duration(days: 7),
            );
          }),
        ),
      ],
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (isLargeText)
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              weekLabel,
              const SizedBox(height: 6),
              Align(
                alignment: AlignmentDirectional.centerEnd,
                child: navControls,
              ),
            ],
          )
        else
          Row(
            children: [
              Expanded(child: weekLabel),
              const SizedBox(width: 8),
              navControls,
            ],
          ),
        const SizedBox(height: 8),
        MonetraWeekCalendarStrip(
          selectedDay: normalizedSelected,
          dayDotColors: weekDotColors,
          onSelectDay: (day) {
            setState(() {
              final sameDay =
                  day.year == normalizedSelected.year &&
                  day.month == normalizedSelected.month &&
                  day.day == normalizedSelected.day;
              if (sameDay && _filterSplitsBySelectedDay) {
                _filterSplitsBySelectedDay = false;
              } else {
                _selectedCalendarDay = day;
                _filterSplitsBySelectedDay = true;
              }
            });
          },
        ),
      ],
    );
  }

  Widget _buildSortPill(MonetraColors tokens) {
    return PopupMenuButton<_SplitSortOrder>(
      initialValue: _splitSort,
      tooltip: 'Sort split entries',
      onSelected: (value) => setState(() => _splitSort = value),
      itemBuilder: (ctx) => [
        const PopupMenuItem(
          value: _SplitSortOrder.newest,
          child: Text('Newest first'),
        ),
        PopupMenuItem(
          value: _SplitSortOrder.highest,
          child: Text('Highest ${MoneyUtils.currencySymbol.trim()} first'),
        ),
      ],
      child: Container(
        constraints: const BoxConstraints(minHeight: 48, minWidth: 84),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: tokens.surfaceSubtle,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: tokens.hairline),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: Text(
                _splitSort == _SplitSortOrder.newest
                    ? 'Sort'
                    : 'Highest ${MoneyUtils.currencySymbol.trim()}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: tokens.textPrimary,
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            const SizedBox(width: 4),
            Icon(
              Icons.keyboard_arrow_down_rounded,
              size: 18,
              color: tokens.textSecondary,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildEmptyState(MonetraColors tokens, bool isPersonal) {
    final hasActiveFilters =
        _searchQuery.trim().isNotEmpty ||
        _categoryFilter != null ||
        _dateFilter != LedgerDateFilter.allTime;

    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 16, 24, 128),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const BunnyMascotStage(pose: BunnyMascotPose.hero, size: 120),
          const SizedBox(height: 14),
          Text(
            hasActiveFilters
                ? 'No matching expenses found'
                : (isPersonal
                      ? 'No personal expenses yet'
                      : 'No split expenses yet'),
            textAlign: TextAlign.center,
            style: TextStyle(
              color: tokens.textPrimary,
              fontSize: 17,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.3,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            hasActiveFilters
                ? 'Try clearing your search, category, or month filter.'
                : 'Log your first expense manually or use AI & Voice to parse a payment.',
            textAlign: TextAlign.center,
            style: TextStyle(color: tokens.textSecondary, fontSize: 13.5),
          ),
          const SizedBox(height: 16),
          Wrap(
            spacing: 10,
            runSpacing: 8,
            alignment: WrapAlignment.center,
            children: [
              if (hasActiveFilters)
                FilledButton(
                  onPressed: () {
                    _searchController.clear();
                    setState(() {
                      _searchQuery = '';
                      _categoryFilter = null;
                      _dateFilter = LedgerDateFilter.allTime;
                    });
                  },
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(48, 48),
                  ),
                  child: const Text('Clear Filters'),
                )
              else ...[
                FilledButton.icon(
                  onPressed: () =>
                      unawaited(_openExpenseForm(initialIsSplit: !isPersonal)),
                  style: FilledButton.styleFrom(
                    backgroundColor: AppTheme.cobalt,
                    foregroundColor: Colors.white,
                    minimumSize: const Size(48, 48),
                  ),
                  icon: const Icon(Icons.add_rounded),
                  label: const Text('Log first expense'),
                ),
                OutlinedButton.icon(
                  onPressed: () => unawaited(_handleAiAndVoiceAction()),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(48, 48),
                  ),
                  icon: const Icon(Icons.auto_awesome_rounded),
                  label: const Text('AI & Voice'),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildSplitsEmptyState(
    MonetraColors tokens, {
    required bool dayFiltered,
    required DateTime selectedDay,
  }) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 16, 24, 128),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const BunnyMascotStage(pose: BunnyMascotPose.calendar, size: 112),
          const SizedBox(height: 12),
          Text(
            dayFiltered
                ? 'No splits on ${_formatShortDateLabel(selectedDay)}'
                : 'No split expenses yet',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: tokens.textPrimary,
              fontSize: 16.5,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            dayFiltered
                ? 'Pick another calendar day or view all recorded splits.'
                : 'Add a split bill or scan an itemized receipt to track shared balances.',
            textAlign: TextAlign.center,
            style: TextStyle(color: tokens.textSecondary, fontSize: 13.5),
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 10,
            runSpacing: 8,
            alignment: WrapAlignment.center,
            children: [
              if (dayFiltered)
                OutlinedButton(
                  onPressed: () =>
                      setState(() => _filterSplitsBySelectedDay = false),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(48, 48),
                  ),
                  child: const Text('Show all splits'),
                ),
              FilledButton.icon(
                onPressed: () =>
                    unawaited(_openExpenseForm(initialIsSplit: true)),
                style: FilledButton.styleFrom(
                  backgroundColor: AppTheme.cobalt,
                  foregroundColor: Colors.white,
                  minimumSize: const Size(48, 48),
                ),
                icon: const Icon(Icons.group_add_rounded),
                label: const Text('Add Split'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  String _formatShortDateLabel(DateTime dt) {
    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    return '${dt.day} ${months[dt.month - 1]}';
  }

  String _formatWeekRangeLabel(DateTime weekStart) {
    final weekEnd = weekStart.add(const Duration(days: 6));
    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    if (weekStart.month == weekEnd.month) {
      return '${weekStart.day}–${weekEnd.day} ${months[weekStart.month - 1]} ${weekStart.year}';
    }
    return '${weekStart.day} ${months[weekStart.month - 1]} – ${weekEnd.day} ${months[weekEnd.month - 1]}';
  }
}

class _MonetraFilterPill extends StatelessWidget {
  final String label;
  final bool selected;
  final MonetraColors tokens;
  final bool isDark;
  final VoidCallback onTap;

  const _MonetraFilterPill({
    required this.label,
    required this.selected,
    required this.tokens,
    required this.isDark,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    final bg = selected
        ? (isDark ? AppTheme.cobalt : tokens.obsidian)
        : tokens.surfaceSubtle;
    final fg = selected ? Colors.white : tokens.textPrimary;

    return Semantics(
      button: true,
      selected: selected,
      label: label,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () {
          unawaited(HapticFeedback.selectionClick());
          onTap();
        },
        child: AnimatedContainer(
          duration: disableAnimations
              ? Duration.zero
              : const Duration(milliseconds: 180),
          curve: MotionSprings.easeOutExpo,
          constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(999),
            border: Border.all(
              color: selected ? Colors.transparent : tokens.hairline,
            ),
          ),
          alignment: Alignment.center,
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: fg,
              fontSize: 13,
              fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
            ),
          ),
        ),
      ),
    );
  }
}

class _CompactDropdownChip extends StatelessWidget {
  final String label;
  final bool active;
  final MonetraColors tokens;

  const _CompactDropdownChip({
    required this.label,
    required this.active,
    required this.tokens,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = active
        ? (isDark ? AppTheme.cobalt : tokens.obsidian)
        : tokens.surfaceSubtle;
    final fg = active ? Colors.white : tokens.textPrimary;

    return Container(
      constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(
          color: active ? Colors.transparent : tokens.hairline,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: fg,
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          const SizedBox(width: 2),
          Icon(Icons.keyboard_arrow_down_rounded, size: 16, color: fg),
        ],
      ),
    );
  }
}

class _QuickSheetActionTile extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  final bool accent;

  const _QuickSheetActionTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.accent = false,
  });

  @override
  Widget build(BuildContext context) {
    final tokens = AppTheme.tokensOf(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final iconBg = accent ? AppTheme.cobalt : tokens.surfaceSubtle;
    final iconFg = accent ? Colors.white : tokens.textPrimary;

    return SpringTapScale(
      pressedScale: 0.985,
      onTap: onTap,
      child: Container(
        constraints: const BoxConstraints(minHeight: 60),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: isDark ? tokens.obsidianSurface : tokens.canvas,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: tokens.hairline),
        ),
        child: Row(
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: iconBg,
                borderRadius: BorderRadius.circular(12),
              ),
              alignment: Alignment.center,
              child: Icon(icon, size: 20, color: iconFg),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: tokens.textPrimary,
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.2,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: tokens.textSecondary,
                      fontSize: 12.5,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Icon(
              Icons.chevron_right_rounded,
              color: tokens.textSecondary,
              size: 20,
            ),
          ],
        ),
      ),
    );
  }
}
