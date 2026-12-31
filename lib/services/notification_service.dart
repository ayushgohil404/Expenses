import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/data/latest_all.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

/// Manages local reminders (daily "log your expenses" nudge and instant alerts)
/// using the user's real device IANA timezone and persisted reminder preferences.
class NotificationService {
  NotificationService({
    FlutterLocalNotificationsPlugin? plugin,
    this.fallbackTimeZone = 'Asia/Kolkata',
    Future<SharedPreferences> Function()? prefsProvider,
  })  : _plugin = plugin ?? FlutterLocalNotificationsPlugin(),
        _prefsProvider = prefsProvider ?? SharedPreferences.getInstance;

  final FlutterLocalNotificationsPlugin _plugin;
  final String fallbackTimeZone;
  final Future<SharedPreferences> Function() _prefsProvider;

  static const int dailyReminderId = 1001;
  static const String addExpensePayload = 'add_expense';

  static const String _dailyChannelId = 'daily_expense_reminder';
  static const String _dailyChannelName = 'Daily Expense Reminders';
  static const String _dailyChannelDescription =
      'Reminds you to log today\'s personal and split expenses.';

  static const String _alertsChannelId = 'expense_alerts';
  static const String _alertsChannelName = 'Expense Alerts';
  static const String _alertsChannelDescription =
      'Instant notifications for saved or updated expenses.';

  static const String _prefEnabled = 'notif_daily_enabled';
  static const String _prefHour = 'notif_daily_hour';
  static const String _prefMinute = 'notif_daily_minute';

  bool _isInitialized = false;
  Future<void>? _initFuture;
  String _resolvedTimeZone = 'Asia/Kolkata';

  bool get isInitialized => _isInitialized;
  String get resolvedTimeZone => _resolvedTimeZone;
  Future<void> get ready => _initFuture ?? Future.value();

  bool get isSchedulingSupported {
    if (kIsWeb) return false;
    return defaultTargetPlatform == TargetPlatform.android ||
        defaultTargetPlatform == TargetPlatform.iOS ||
        defaultTargetPlatform == TargetPlatform.macOS;
  }

  /// Initializes timezone DB (via `flutter_timezone`) and notification plugin.
  Future<void> init({
    void Function(String? payload)? onNotificationTap,
  }) {
    if (_isInitialized) return Future.value();
    return _initFuture ??= _initInternal(onNotificationTap: onNotificationTap);
  }

  Future<void> _initInternal({
    void Function(String? payload)? onNotificationTap,
  }) async {
    tz_data.initializeTimeZones();

    String zoneName = fallbackTimeZone;
    if (!kIsWeb) {
      try {
        final info = await FlutterTimezone.getLocalTimezone();
        if (info.identifier.trim().isNotEmpty) {
          zoneName = info.identifier.trim();
        }
      } catch (error) {
        debugPrint('NotificationService timezone lookup fallback: $error');
      }
    }

    try {
      tz.setLocalLocation(tz.getLocation(zoneName));
      _resolvedTimeZone = zoneName;
    } catch (_) {
      try {
        tz.setLocalLocation(tz.getLocation(fallbackTimeZone));
        _resolvedTimeZone = fallbackTimeZone;
      } catch (_) {
        tz.setLocalLocation(tz.UTC);
        _resolvedTimeZone = 'UTC';
      }
    }

    if (kIsWeb || defaultTargetPlatform == TargetPlatform.windows) {
      // Windows/Web scheduled notifications are skipped gracefully.
      _isInitialized = true;
      return;
    }

    const androidSettings = AndroidInitializationSettings('@mipmap/ic_launcher');
    const darwinSettings = DarwinInitializationSettings(
      requestAlertPermission: false,
      requestBadgePermission: false,
      requestSoundPermission: false,
    );
    const linuxSettings = LinuxInitializationSettings(
      defaultActionName: 'Open Monetra',
    );

    const initSettings = InitializationSettings(
      android: androidSettings,
      iOS: darwinSettings,
      macOS: darwinSettings,
      linux: linuxSettings,
    );

    await _plugin.initialize(
      initSettings,
      onDidReceiveNotificationResponse: (NotificationResponse response) {
        onNotificationTap?.call(response.payload);
      },
    );

    _isInitialized = true;
  }

  Future<String?> getLaunchPayload() async {
    if (!_isInitialized ||
        kIsWeb ||
        defaultTargetPlatform == TargetPlatform.windows) {
      return null;
    }
    final details = await _plugin.getNotificationAppLaunchDetails();
    if (details == null || !details.didNotificationLaunchApp) {
      return null;
    }
    return details.notificationResponse?.payload;
  }

  Future<bool> requestPermissions() async {
    _assertInitialized();
    if (!isSchedulingSupported) return false;

    final androidPlugin = _plugin.resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin>();
    if (androidPlugin != null) {
      final granted = await androidPlugin.requestNotificationsPermission();
      return granted ?? false;
    }

    final iosPlugin = _plugin.resolvePlatformSpecificImplementation<
        IOSFlutterLocalNotificationsPlugin>();
    if (iosPlugin != null) {
      final granted = await iosPlugin.requestPermissions(
        alert: true,
        badge: true,
        sound: true,
      );
      return granted ?? false;
    }

    final macPlugin = _plugin.resolvePlatformSpecificImplementation<
        MacOSFlutterLocalNotificationsPlugin>();
    if (macPlugin != null) {
      final granted = await macPlugin.requestPermissions(
        alert: true,
        badge: true,
        sound: true,
      );
      return granted ?? false;
    }

    return true;
  }

  /// Reads saved reminder schedule settings (`enabled`, `hour`, `minute`).
  Future<({bool enabled, int hour, int minute})> getSavedReminderSettings() async {
    final prefs = await _prefsProvider();
    return (
      enabled: prefs.getBool(_prefEnabled) ?? false,
      hour: prefs.getInt(_prefHour) ?? 21,
      minute: prefs.getInt(_prefMinute) ?? 0,
    );
  }

  /// Applies saved reminder preference on app launch without pushing a pending
  /// reminder forward if one is already scheduled.
  Future<void> syncSavedReminderOnLaunch() async {
    await ready;
    if (!_isInitialized || !isSchedulingSupported) return;
    final settings = await getSavedReminderSettings();
    if (!settings.enabled) return;

    final pending = await _plugin.pendingNotificationRequests();
    final alreadyScheduled = pending.any((r) => r.id == dailyReminderId);
    if (alreadyScheduled) return;

    await scheduleDailyReminder(
      hour: settings.hour,
      minute: settings.minute,
      persistPreference: false,
    );
  }

  Future<void> scheduleDailyReminder({
    int hour = 21,
    int minute = 0,
    String title = 'Log today\'s expenses',
    String body = 'Tap to quickly add any personal or split payments.',
    String payload = addExpensePayload,
    bool persistPreference = true,
  }) async {
    _assertInitialized();
    RangeError.checkValueInInterval(hour, 0, 23, 'hour');
    RangeError.checkValueInInterval(minute, 0, 59, 'minute');

    if (persistPreference) {
      final prefs = await _prefsProvider();
      await prefs.setBool(_prefEnabled, true);
      await prefs.setInt(_prefHour, hour);
      await prefs.setInt(_prefMinute, minute);
    }

    if (!isSchedulingSupported) return;

    await _plugin.cancel(dailyReminderId);
    final scheduledDate = _nextInstanceOfTime(hour, minute);

    const details = NotificationDetails(
      android: AndroidNotificationDetails(
        _dailyChannelId,
        _dailyChannelName,
        channelDescription: _dailyChannelDescription,
        importance: Importance.defaultImportance,
        priority: Priority.defaultPriority,
      ),
      iOS: DarwinNotificationDetails(),
      macOS: DarwinNotificationDetails(),
    );

    await _plugin.zonedSchedule(
      dailyReminderId,
      title,
      body,
      scheduledDate,
      details,
      androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
      matchDateTimeComponents: DateTimeComponents.time,
      payload: payload,
    );
  }

  Future<void> cancelDailyReminder({bool persistPreference = true}) async {
    _assertInitialized();
    if (persistPreference) {
      final prefs = await _prefsProvider();
      await prefs.setBool(_prefEnabled, false);
    }
    if (!isSchedulingSupported) return;
    await _plugin.cancel(dailyReminderId);
  }

  Future<void> showInstantNotification({
    required int id,
    required String title,
    required String body,
    String? payload,
  }) async {
    _assertInitialized();
    if (kIsWeb || defaultTargetPlatform == TargetPlatform.windows) return;

    const details = NotificationDetails(
      android: AndroidNotificationDetails(
        _alertsChannelId,
        _alertsChannelName,
        channelDescription: _alertsChannelDescription,
        importance: Importance.high,
        priority: Priority.high,
      ),
      iOS: DarwinNotificationDetails(),
      macOS: DarwinNotificationDetails(),
    );

    await _plugin.show(id, title, body, details, payload: payload);
  }

  Future<void> cancelAll() async {
    _assertInitialized();
    if (kIsWeb || defaultTargetPlatform == TargetPlatform.windows) return;
    await _plugin.cancelAll();
  }

  tz.TZDateTime _nextInstanceOfTime(int hour, int minute) {
    final now = tz.TZDateTime.now(tz.local);
    var scheduled = tz.TZDateTime(
      tz.local,
      now.year,
      now.month,
      now.day,
      hour,
      minute,
    );
    if (!scheduled.isAfter(now)) {
      scheduled = scheduled.add(const Duration(days: 1));
    }
    return scheduled;
  }

  void _assertInitialized() {
    if (!_isInitialized) {
      throw StateError(
        'NotificationService.init() must be called before using notifications.',
      );
    }
  }
}
