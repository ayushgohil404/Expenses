import 'dart:convert';

import 'package:expenses/services/widget_service.dart';
import 'package:expenses/utils/money_utils.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('home_widget');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late WidgetService service;
  late List<MethodCall> calls;
  void expectRefreshes() {
    expect(
      calls
          .where((c) => c.method == 'updateWidget')
          .map((c) => c.arguments['android']),
      unorderedEquals([
        'ExpenseTrackerWidgetProvider',
        'BunnyBalanceProvider',
        'BunnyBarProvider',
      ]),
    );
  }

  setUp(() {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    service = WidgetService();
    calls = [];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return call.method == 'getWidgetData' ? null : true;
    });
  });

  tearDown(() async {
    messenger.setMockMethodCallHandler(channel, null);
    debugDefaultTargetPlatformOverride = null;
    MoneyUtils.setCurrencyByCode('INR');
    await service.dispose();
  });

  test('each Android snapshot binds ledger balances and currency to the same account', () async {
    for (final currency in AppCurrency.catalog) {
      MoneyUtils.setCurrencyByCode(currency.code);
      calls.clear();
      await service.updateSummary(
        ownerUid: 'owner',
        personalTotalPaise: 9999999999,
        splitNetPaise: -125,
      );
      expect(calls.map((call) => call.method), [
        'saveWidgetData',
        'updateWidget',
        'updateWidget',
        'updateWidget',
      ]);
      expect(calls.first.arguments['id'], 'monetra_widget_snapshot');
      expect(jsonDecode(calls.first.arguments['data'] as String), {
        'uid': 'owner',
        'symbol': currency.symbol,
        'digits': currency.decimalDigits,
        'indianGrouping': currency.indianGrouping,
        'personal': 9999999999,
        'split': -125,
      });
      expectRefreshes();
    }
  });

  test('sign out clears Android snapshot, old insights and amounts before refreshing', () async {
    await service.clearSummary();
    final writes = {
      for (final call in calls.where((call) => call.method == 'saveWidgetData'))
        call.arguments['id']: call.arguments['data'],
    };
    expect(writes, containsPair('monetra_widget_snapshot', null));
    expect(writes, containsPair('dynamic_insight_text', null));
    expect(writes, containsPair('personal_total_paise', 0));
    expect(writes, containsPair('split_net_paise', 0));
    expectRefreshes();
  });

  test(
    'action links distinguish Personal and Split and ignore unrelated intents',
    () {
      expect(
        service.parseActionFromUri(Uri.parse('expensetracker://add-expense')),
        WidgetLaunchAction.addExpense,
      );
      expect(
        service.parseActionFromUri(Uri.parse('expensetracker://add-split')),
        WidgetLaunchAction.addSplit,
      );
      expect(
        service.parseActionFromUri(Uri.parse('https://add-expense')),
        isNull,
      );
      expect(
        service.parseActionFromUri(Uri.parse('expensetracker://')),
        isNull,
      );
    },
  );
}
