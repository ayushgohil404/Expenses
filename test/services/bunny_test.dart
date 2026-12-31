import 'dart:convert';

import 'package:expenses/services/ai_expense_service.dart';
import 'package:expenses/services/voice_assistant_service.dart';
import 'package:expenses/widgets/monetra_kit.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('Bunny reads formatted amounts without markdown placeholders', () {
    expect(
      VoiceAssistantService.cleanForSpeech('**Lunch** `₹450`'),
      'Lunch rupees 450',
    );
  });

  testWidgets('Bunny appearance, pace and mute survive a restart', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final voice = VoiceAssistantService(enablePlatformAudio: false);
    addTearDown(voice.dispose);
    await voice.loadPreferences(SharedPreferences.getInstance);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: BunnySettingsButton(voice: voice)),
      ),
    );
    await tester.tap(find.byTooltip('Customize Bunny'));
    await tester.pumpAndSettle();
    for (final label in ['Crown', 'Slow', 'Voice guidance', 'Done']) {
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
    }
    final restored = VoiceAssistantService(enablePlatformAudio: false);
    addTearDown(restored.dispose);
    await restored.loadPreferences(SharedPreferences.getInstance);
    expect(restored.style.value, BunnyStyle.crown);
    expect(restored.pace.value, VoicePace.relaxed);
    expect(restored.isMuted.value, isTrue);
  });

  test(
    'AI uses the signed-in callable protocol without a client key',
    () async {
      final uri = Uri.https('example.invalid', '/aiGenerateProxy');
      final service = AiExpenseService(
        apiKey: '',
        proxyUri: uri,
        idTokenProvider: () async => 'test-token',
        httpClient: MockClient((request) async {
          expect(request.url, uri);
          expect(request.headers['Authorization'], 'Bearer test-token');
          expect(request.headers.containsKey('x-goog-api-key'), isFalse);
          expect(
            jsonDecode(request.body)['data']['payload']['contents'],
            isNotEmpty,
          );
          return http.Response(
            jsonEncode({
              'result': {
                'candidates': [
                  {
                    'content': {
                      'parts': [
                        {'text': '{"ok":true}'},
                      ],
                    },
                  },
                ],
              },
            }),
            200,
          );
        }),
      );
      expect((await service.checkHealth()).isHealthy, isTrue);
    },
  );
}
