import 'package:expenses/models/app_user.dart';
import 'package:expenses/screens/settings/settings_screen.dart';
import 'package:expenses/services/device_access.dart';
import 'package:expenses/services/voice_assistant_service.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:speech_to_text/speech_to_text.dart';

class _Speech extends Fake implements SpeechToText {
  int requests = 0;

  @override
  Future<bool> initialize({
    SpeechErrorListener? onError,
    SpeechStatusListener? onStatus,
    dynamic debugLogging = false,
    Duration finalTimeout = SpeechToText.defaultFinalTimeout,
    List<SpeechConfigOption>? options,
  }) async => ++requests > 1;

  @override
  Future<void> cancel() async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const bridge = MethodChannel('com.ayush.expenses/device_access');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  var allowed = false;
  final calls = <String>[];
  setUp(() {
    calls.clear();
    allowed = false;
    messenger.setMockMethodCallHandler(bridge, (call) async {
      calls.add(call.method);
      if (call.method == 'read') {
        return {'microphone': allowed, 'notifications': allowed};
      }
      return true;
    });
  });
  tearDown(() => messenger.setMockMethodCallHandler(bridge, null));

  test(
    'reading status never requests access and settings links are separate',
    () async {
      expect((await DeviceAccess.read())?.notifications, false);
      expect(calls, ['read']);
      expect(await DeviceAccess.openSettings(notifications: true), isTrue);
      expect(await DeviceAccess.openSettings(notifications: false), isTrue);
      expect(calls, ['read', 'openNotifications', 'openApp']);
    },
  );

  test('microphone denial is retryable and revocation takes effect', () async {
    final speech = _Speech();
    final voice = VoiceAssistantService(stt: speech);
    addTearDown(voice.dispose);
    expect(speech.requests, 0);
    expect(await voice.ensureSpeechReady(), false);
    expect(voice.errorMessage.value, contains('Microphone access is off'));
    allowed = true;
    expect(await voice.ensureSpeechReady(), true);
    expect(speech.requests, 2);
    allowed = false;
    expect(await voice.ensureSpeechReady(), false);
    expect(speech.requests, 2);
  });

  testWidgets(
    'reminder stays off on denial and updates after granting access',
    (tester) async {
      var requests = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: SettingsScreen(
            currentUser: const AppUser(
              uid: 'id',
              email: 'test@example.invalid',
              displayName: 'Test',
            ),
            currentThemeMode: ThemeMode.light,
            onThemeModeChanged: (_) {},
            reminderEnabled: false,
            reminderTime: const TimeOfDay(hour: 21, minute: 0),
            onReminderChanged: (enabled, time) async {
              requests++;
              if (!allowed) throw StateError('Denied');
            },
            onUpdateProfile: (_, _) async {},
            onLoadRateLimits: () async => [],
            onExportData: () async => '{}',
            onDeleteAccount: () async {},
            onReplayOnboarding: () async {},
            onOpenProPlan: () {},
            onSignOut: () async {},
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(requests, 0);
      expect(find.textContaining('Personal UPI'), findsNothing);
      final reminder = find.text('Daily Expense Reminder');
      await tester.scrollUntilVisible(
        reminder,
        160,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(reminder);
      await tester.pumpAndSettle();
      await tester.tap(reminder);
      await tester.pumpAndSettle();
      expect(requests, 1);
      expect(find.textContaining('Notifications are off.'), findsOneWidget);
      expect(find.text('Reminder Time'), findsNothing);
      await tester.tap(find.text('Settings'));
      await tester.pumpAndSettle();
      expect(calls, contains('openNotifications'));
      allowed = true;
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      await tester.tap(reminder);
      await tester.pumpAndSettle();
      expect(requests, 2);
      expect(find.text('Reminder Time'), findsOneWidget);
      expect(find.textContaining('Scheduled at'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
