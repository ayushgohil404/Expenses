import 'dart:async';

import 'device_access.dart';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:speech_to_text/speech_recognition_error.dart';
import 'package:speech_to_text/speech_recognition_result.dart';
import 'package:speech_to_text/speech_to_text.dart';

enum BunnyStyle { automatic, classic, headset, crown }

enum VoicePace { relaxed, normal, brisk }

/// Unified voice narration (TTS) and dictation (STT) controller for the
/// Bunny Assistant across Onboarding, Quick Entry, and AI Coach screens.
class VoiceAssistantService {
  VoiceAssistantService({
    FlutterTts? tts,
    SpeechToText? stt,
    this.enablePlatformAudio = true,
  }) : _tts = tts ?? (enablePlatformAudio ? FlutterTts() : null),
       _stt = stt ?? (enablePlatformAudio ? SpeechToText() : null);

  /// Set to `false` in headless widget tests to skip platform channels.
  final bool enablePlatformAudio;

  final FlutterTts? _tts;
  final SpeechToText? _stt;

  final ValueNotifier<bool> isSpeaking = ValueNotifier<bool>(false);
  final ValueNotifier<bool> isMuted = ValueNotifier<bool>(false);
  final ValueNotifier<bool> isListening = ValueNotifier<bool>(false);
  final ValueNotifier<double> soundLevel = ValueNotifier<double>(0.0);
  final ValueNotifier<String> currentTranscript = ValueNotifier<String>('');
  final ValueNotifier<String?> lastSpokenText = ValueNotifier<String?>(null);
  final ValueNotifier<String?> errorMessage = ValueNotifier<String?>(null);

  final style = ValueNotifier(BunnyStyle.automatic);
  final pace = ValueNotifier(VoicePace.normal);
  SharedPreferences? _prefs;
  Future<void>? _loading;
  Future<void>? _initializing;

  Future<void> loadPreferences(Future<SharedPreferences> Function() provider) =>
      _loading ??= _restore(provider);

  Future<void> _restore(Future<SharedPreferences> Function() provider) async {
    try {
      final prefs = await provider();
      if (_disposed) return;
      _prefs = prefs;
      isMuted.value = prefs.getBool('bunny.muted') ?? false;
      style.value =
          BunnyStyle.values.asNameMap()[prefs.getString('bunny.style')] ??
          BunnyStyle.automatic;
      pace.value =
          VoicePace.values.asNameMap()[prefs.getString('bunny.pace')] ??
          VoicePace.normal;
    } catch (_) {
      // Keep the guide usable when local storage is unavailable.
    }
  }

  Future<void> customize(BunnyStyle look, VoicePace speed) async {
    await _loading;
    if (_disposed) return;
    style.value = look;
    pace.value = speed;
    try {
      await _prefs?.setString('bunny.style', look.name);
      await _prefs?.setString('bunny.pace', speed.name);
    } catch (_) {
      // Session preferences still apply.
    }
  }

  Future<bool>? _sttInitialization;
  bool _sttAvailable = false;
  bool _disposed = false;
  int _speakEpoch = 0;

  /// Prepares the native TTS engine with friendly Bunny coach voice pacing.
  Future<void> initTts() => _initializing ??= _initialize();

  Future<void> _initialize() async {
    if (!enablePlatformAudio || _tts == null || _disposed) {
      return;
    }

    try {
      final tts = _tts;
      tts.setStartHandler(() {
        if (_disposed) return;
        isSpeaking.value = true;
      });
      tts.setCompletionHandler(() {
        if (_disposed) return;
        isSpeaking.value = false;
      });
      tts.setCancelHandler(() {
        if (_disposed) return;
        isSpeaking.value = false;
      });
      tts.setPauseHandler(() {
        if (_disposed) return;
        isSpeaking.value = false;
      });
      tts.setErrorHandler((msg) {
        if (_disposed) return;
        isSpeaking.value = false;
        debugPrint('VoiceAssistantService TTS error: $msg');
      });

      await tts.awaitSpeakCompletion(false);
      if (defaultTargetPlatform == TargetPlatform.iOS) {
        await tts.setSharedInstance(true);
        await tts.setIosAudioCategory(
          IosTextToSpeechAudioCategory.playback,
          <IosTextToSpeechAudioCategoryOptions>[
            IosTextToSpeechAudioCategoryOptions.allowBluetooth,
            IosTextToSpeechAudioCategoryOptions.allowBluetoothA2DP,
            IosTextToSpeechAudioCategoryOptions.mixWithOthers,
            IosTextToSpeechAudioCategoryOptions.defaultToSpeaker,
          ],
          IosTextToSpeechAudioMode.spokenAudio,
        );
      }

      final dynamic enInAvailable = await tts.isLanguageAvailable('en-IN');
      if (enInAvailable == true || enInAvailable == 1) {
        await tts.setLanguage('en-IN');
      } else {
        await tts.setLanguage('en-US');
      }
      await tts.setPitch(1.06);
      await tts.setVolume(1.0);
    } on MissingPluginException {
      // Running in headless widget test or unsupported target.
    } on PlatformException catch (e) {
      debugPrint('VoiceAssistantService initTts skipped: ${e.message}');
    } catch (e) {
      debugPrint('VoiceAssistantService initTts error: $e');
    }
  }

  /// Strips markdown punctuation so voice synthesis reads numbers & words naturally.
  static String cleanForSpeech(String raw) {
    var text = raw.trim();
    if (text.isEmpty) return '';
    text = text
        .replaceAll('₹', 'rupees ')
        .replaceAll(r'$', 'dollars ')
        .replaceAll('€', 'euros ')
        .replaceAll('£', 'pounds ')
        .replaceAll('¥', 'yen ')
        .replaceAllMapped(RegExp(r'\*\*([^*]+)\*\*'), (m) => m[1]!)
        .replaceAllMapped(RegExp(r'`([^`]+)`'), (m) => m[1]!)
        .replaceAll(RegExp(r'^#{1,6}\s+', multiLine: true), '')
        .replaceAll('•', ', ')
        .replaceAll('—', ', ')
        .replaceAll(RegExp(r'\s+'), ' ');
    return text.trim();
  }

  /// Speaks [rawText] aloud unless muted or platform audio is disabled.
  Future<void> speak(String rawText) async {
    if (_disposed) return;
    final clean = cleanForSpeech(rawText);
    if (clean.isEmpty) return;

    final epoch = ++_speakEpoch;
    lastSpokenText.value = clean;
    errorMessage.value = null;

    if (_loading != null) await _loading;
    if (_disposed || epoch != _speakEpoch) return;
    if (isMuted.value) {
      await stopSpeaking();
      return;
    }

    if (!enablePlatformAudio || _tts == null) {
      // Deterministic visual speaking indicator in tests/headless mode.
      isSpeaking.value = true;
      await Future<void>.delayed(const Duration(milliseconds: 10));
      if (!_disposed && epoch == _speakEpoch) {
        isSpeaking.value = false;
      }
      return;
    }

    await initTts();
    if (_disposed || epoch != _speakEpoch) return;

    try {
      if (isListening.value) {
        await stopListening();
      }
      await _tts.stop();
      if (_disposed || epoch != _speakEpoch) return;
      await _tts.setSpeechRate(switch (pace.value) {
        VoicePace.relaxed => 0.38,
        VoicePace.normal =>
          defaultTargetPlatform == TargetPlatform.iOS ? 0.50 : 0.48,
        VoicePace.brisk => 0.60,
      });
      if (_disposed || epoch != _speakEpoch || isMuted.value) return;
      isSpeaking.value = true;
      final dynamic result = await _tts.speak(clean);
      if (result == 0 && !_disposed && epoch == _speakEpoch) {
        isSpeaking.value = false;
      }
    } on MissingPluginException {
      if (!_disposed) isSpeaking.value = false;
    } on PlatformException catch (e) {
      if (!_disposed) {
        isSpeaking.value = false;
        errorMessage.value = e.message ?? 'Voice playback unavailable.';
      }
    } catch (e) {
      if (!_disposed) {
        isSpeaking.value = false;
        debugPrint('VoiceAssistantService speak error: $e');
      }
    }
  }

  /// Stops active voice playback immediately.
  Future<void> stopSpeaking() async {
    _speakEpoch++;
    if (!_disposed) {
      isSpeaking.value = false;
    }
    if (!enablePlatformAudio || _tts == null) return;
    try {
      await _tts.stop();
    } on MissingPluginException {
      // Ignore in test environment.
    } on PlatformException {
      // Best-effort stop.
    } catch (_) {}
  }

  /// Toggles Bunny voice mute state; stops speech right away when muted.
  Future<void> toggleMute() async {
    if (_loading != null) await _loading;
    if (_disposed) return;
    final nextMuted = !isMuted.value;
    isMuted.value = nextMuted;
    try {
      final write = _prefs?.setBool('bunny.muted', nextMuted);
      if (write != null) unawaited(write.catchError((_) => false));
    } catch (_) {}
    if (nextMuted) {
      await stopSpeaking();
    } else if (lastSpokenText.value != null &&
        lastSpokenText.value!.isNotEmpty) {
      await speak(lastSpokenText.value!);
    }
  }

  /// Ensures microphone speech recognition is initialized once per session.
  Future<bool> ensureSpeechReady() async {
    if (_disposed) return false;
    if (!enablePlatformAudio || _stt == null) {
      _sttAvailable = false;
      return false;
    }
    if (_sttAvailable) {
      if ((await DeviceAccess.read())?.microphone == false) {
        if (!_disposed) errorMessage.value = _microphoneDenied;
        return false;
      }
      return !_disposed;
    }
    // A denial is temporary. Let the next explicit microphone tap retry.
    return _sttInitialization ??= _initializeSpeech().whenComplete(() {
      _sttInitialization = null;
    });
  }

  static const _microphoneDenied =
      'Microphone access is off. Type instead or open Account & Settings → App permissions.';

  Future<bool> _initializeSpeech() async {
    try {
      _sttAvailable = await _stt!.initialize(
        onStatus: (String status) {
          if (_disposed) return;
          if (status == SpeechToText.notListeningStatus ||
              status == SpeechToText.doneStatus) {
            isListening.value = false;
            soundLevel.value = 0.0;
          } else if (status == SpeechToText.listeningStatus) {
            isListening.value = true;
          }
        },
        onError: (SpeechRecognitionError error) {
          if (_disposed) return;
          isListening.value = false;
          soundLevel.value = 0.0;
          errorMessage.value = switch (error.errorMsg) {
            'error_permission' => _microphoneDenied,
            'error_no_match' =>
              'Didn\'t catch that — tap the mic and try again.',
            'error_speech_timeout' =>
              'Voice input timed out. Tap mic to speak.',
            _ => 'Voice input unavailable (${error.errorMsg}).',
          };
        },
        options: <SpeechConfigOption>[
          SpeechToText.androidNoBluetooth,
          SpeechToText.iosNoBluetooth,
        ],
      );
    } on MissingPluginException {
      _sttAvailable = false;
    } on PlatformException catch (e) {
      _sttAvailable = false;
      errorMessage.value = e.message ?? 'Speech recognition unavailable.';
    } catch (_) {
      _sttAvailable = false;
    }
    if (!_sttAvailable && (await DeviceAccess.read())?.microphone == false &&
        !_disposed) {
      errorMessage.value = _microphoneDenied;
    }
    return _sttAvailable;
  }

  /// Starts live voice dictation and emits partial/final text via [onTranscript].
  Future<bool> startListening({
    required ValueChanged<String> onTranscript,
    VoidCallback? onDone,
  }) async {
    if (_disposed) return false;
    errorMessage.value = null;
    await stopSpeaking();

    final ready = await ensureSpeechReady();
    if (_disposed) return false;
    if (!ready || _stt == null) {
      errorMessage.value ??=
          'Voice recognition is unavailable on this device right now.';
      return false;
    }

    currentTranscript.value = '';
    isListening.value = true;
    try {
      await _stt.listen(
        onResult: (SpeechRecognitionResult result) {
          if (_disposed) return;
          final words = result.recognizedWords.trim();
          currentTranscript.value = words;
          if (words.isNotEmpty) {
            onTranscript(words);
          }
          if (result.finalResult) {
            isListening.value = false;
            soundLevel.value = 0.0;
            onDone?.call();
          }
        },
        onSoundLevelChange: (double level) {
          if (_disposed) return;
          // Clamp typical [-2, 10] dB range into [0.0, 1.0].
          final normalized = ((level + 2.0) / 12.0).clamp(0.0, 1.0);
          soundLevel.value = normalized;
        },
        listenOptions: SpeechListenOptions(
          listenMode: ListenMode.dictation,
          partialResults: true,
          cancelOnError: true,
          listenFor: const Duration(seconds: 25),
          pauseFor: const Duration(seconds: 4),
        ),
      );
      return true;
    } on PlatformException catch (e) {
      if (!_disposed) {
        isListening.value = false;
        soundLevel.value = 0.0;
        errorMessage.value = e.message ?? 'Could not start microphone.';
      }
      return false;
    } catch (e) {
      if (!_disposed) {
        isListening.value = false;
        soundLevel.value = 0.0;
        errorMessage.value = 'Could not start microphone: $e';
      }
      return false;
    }
  }

  /// Stops active speech recognition cleanly.
  Future<void> stopListening() async {
    if (!_disposed) {
      isListening.value = false;
      soundLevel.value = 0.0;
    }
    if (!enablePlatformAudio || _stt == null) return;
    try {
      await _stt.stop();
    } on MissingPluginException {
      // Ignore in test environment.
    } catch (_) {}
  }

  /// Releases audio hooks and ValueNotifiers cleanly.
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    _speakEpoch++;
    if (enablePlatformAudio) {
      try {
        await _tts?.stop();
      } catch (_) {}
      try {
        await _stt?.cancel();
      } catch (_) {}
    }
    style.dispose();
    pace.dispose();
    isSpeaking.dispose();
    isMuted.dispose();
    isListening.dispose();
    soundLevel.dispose();
    currentTranscript.dispose();
    lastSpokenText.dispose();
    errorMessage.dispose();
  }
}
