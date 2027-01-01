import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Passive Android settings bridge. Only the feature that needs access
/// (dictation or daily reminders) can trigger a system permission prompt.
class DeviceAccess {
  static const _channel = MethodChannel('com.ayush.expenses/device_access');

  static bool get isAndroid =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  static bool get supportsReminders =>
      !kIsWeb &&
      const {
        TargetPlatform.android,
        TargetPlatform.iOS,
        TargetPlatform.macOS,
      }.contains(defaultTargetPlatform);

  static Future<({bool microphone, bool notifications})?> read() async {
    if (!isAndroid) return null;
    try {
      final data = await _channel.invokeMapMethod<String, bool>('read');
      if (data == null) return null;
      return (
        microphone: data['microphone'] == true,
        notifications: data['notifications'] == true,
      );
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  static Future<bool> openSettings({required bool notifications}) async {
    if (!isAndroid) return false;
    try {
      return await _channel.invokeMethod<bool>(
            notifications ? 'openNotifications' : 'openApp',
          ) ??
          false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }
}
