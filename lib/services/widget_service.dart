import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:home_widget/home_widget.dart';

import '../utils/money_utils.dart';

/// Actions triggered when the user taps a button on the home-screen widget.
enum WidgetLaunchAction { addExpense, addSplit }

/// Bridges Flutter with native Android/iOS home-screen widgets using `home_widget`.
class WidgetService {
  WidgetService({
    this.urlScheme = 'expensetracker',
    this.androidWidgetName = 'ExpenseTrackerWidgetProvider',
    this.iOSWidgetName = 'ExpenseTrackerWidget',
    this.appGroupId,
  });

  final String urlScheme;
  final String androidWidgetName;
  final String iOSWidgetName;
  final String? appGroupId;

  static const String keyPersonalTotalText = 'personal_total_text';
  static const String keySplitNetText = 'split_net_text';
  static const String keyPersonalTotalPaise = 'personal_total_paise';
  static const String keySplitNetPaise = 'split_net_paise';

  StreamSubscription<Uri?>? _clickSubscription;

  bool get _isSupportedPlatform {
    if (kIsWeb) return false;
    return defaultTargetPlatform == TargetPlatform.android ||
        (defaultTargetPlatform == TargetPlatform.iOS &&
            appGroupId != null &&
            appGroupId!.trim().isNotEmpty);
  }

  Future<void> init({
    required void Function(WidgetLaunchAction action) onWidgetAction,
  }) async {
    if (!_isSupportedPlatform) return;

    if (defaultTargetPlatform == TargetPlatform.iOS &&
        appGroupId != null &&
        appGroupId!.trim().isNotEmpty) {
      try {
        await HomeWidget.setAppGroupId(appGroupId!.trim());
      } catch (error) {
        debugPrint('WidgetService: failed to set App Group ID: $error');
      }
    }

    await _clickSubscription?.cancel();

    _clickSubscription = HomeWidget.widgetClicked.listen(
      (Uri? uri) {
        final action = parseActionFromUri(uri);
        if (action != null) {
          onWidgetAction(action);
        }
      },
      onError: (Object error) {
        debugPrint('WidgetService: widgetClicked stream error: $error');
      },
    );
  }

  Future<WidgetLaunchAction?> getInitialAction() async {
    if (!_isSupportedPlatform) return null;

    try {
      final uri = await HomeWidget.initiallyLaunchedFromHomeWidget();
      return parseActionFromUri(uri);
    } catch (error) {
      debugPrint('WidgetService: failed to read initial widget URI: $error');
      return null;
    }
  }

  WidgetLaunchAction? parseActionFromUri(Uri? uri) {
    if (uri == null) return null;
    if (uri.scheme.toLowerCase() != urlScheme.toLowerCase()) return null;

    final candidates = <String>[
      uri.host,
      uri.path.replaceAll('/', ''),
      uri.queryParameters['action'] ?? '',
    ];

    for (final raw in candidates) {
      final normalized = raw.trim().toLowerCase().replaceAll('-', '_');
      if (normalized == 'add_expense' || normalized == 'expense') {
        return WidgetLaunchAction.addExpense;
      }
      if (normalized == 'add_split' || normalized == 'split') {
        return WidgetLaunchAction.addSplit;
      }
    }

    return null;
  }

  // Keep ownership, formatting metadata and balances in one Android write.
  // A launcher can refresh between any two plugin calls.
  static const String keySnapshot = 'monetra_widget_snapshot';

  Future<void> _refreshAndroid() async {
    await Future.wait([
      for (final name in {
        androidWidgetName,
        'BunnyBalanceProvider',
        'BunnyBarProvider',
      })
        HomeWidget.updateWidget(androidName: name),
    ]);
  }

  Future<void> updateSummary({
    required String ownerUid,
    required int personalTotalPaise,
    required int splitNetPaise,
  }) async {
    if (!_isSupportedPlatform) return;

    final personalText = MoneyUtils.formatInr(personalTotalPaise);
    final splitText = _formatSplitSummary(splitNetPaise);

    try {
      if (defaultTargetPlatform == TargetPlatform.android) {
        final currency = MoneyUtils.activeCurrency.value;
        await HomeWidget.saveWidgetData<String>(
          keySnapshot,
          jsonEncode({
            'uid': ownerUid,
            'symbol': currency.symbol,
            'digits': currency.decimalDigits,
            'indianGrouping': currency.indianGrouping,
            'personal': personalTotalPaise,
            'split': splitNetPaise,
          }),
        );
        await _refreshAndroid();
        return;
      }
      await Future.wait([
        HomeWidget.saveWidgetData<String>(keyPersonalTotalText, personalText),
        HomeWidget.saveWidgetData<String>(keySplitNetText, splitText),
        HomeWidget.saveWidgetData<int>(
          keyPersonalTotalPaise,
          personalTotalPaise,
        ),
        HomeWidget.saveWidgetData<int>(keySplitNetPaise, splitNetPaise),
      ]);

      await HomeWidget.updateWidget(
        androidName: androidWidgetName,
        iOSName: iOSWidgetName,
      );
    } catch (error) {
      debugPrint('WidgetService: failed to update widget data: $error');
    }
  }

  /// Clears stored summary totals on sign-out so the previous user's balances
  /// are never left visible on the home-screen widget.
  Future<void> clearSummary() async {
    if (!_isSupportedPlatform) return;

    try {
      await Future.wait([
        HomeWidget.saveWidgetData<String>(keySnapshot, null),
        HomeWidget.saveWidgetData<String>('dynamic_insight_text', null),
        HomeWidget.saveWidgetData<String>(
          keyPersonalTotalText,
          MoneyUtils.formatAmount(0),
        ),
        HomeWidget.saveWidgetData<String>(keySplitNetText, 'Sign in to sync'),
        HomeWidget.saveWidgetData<int>(keyPersonalTotalPaise, 0),
        HomeWidget.saveWidgetData<int>(keySplitNetPaise, 0),
      ]);

      if (defaultTargetPlatform == TargetPlatform.android) {
        await _refreshAndroid();
        return;
      }
      await HomeWidget.updateWidget(
        androidName: androidWidgetName,
        iOSName: iOSWidgetName,
      );
    } catch (error) {
      debugPrint('WidgetService: failed to clear widget data: $error');
    }
  }

  String _formatSplitSummary(int netPaise) {
    if (netPaise > 0) {
      return 'You get ${MoneyUtils.formatInr(netPaise)}';
    }
    if (netPaise < 0) {
      return 'You owe ${MoneyUtils.formatInr(netPaise.abs())}';
    }
    return 'All settled';
  }

  Future<void> dispose() async {
    await _clickSubscription?.cancel();
    _clickSubscription = null;
  }
}
