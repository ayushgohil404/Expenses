import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Payload shared into Monetra via OS Share Sheet ("Share to Track").
@immutable
class SharedExpensePayload {
  final String? error;
  final bool temporary;
  final String? imagePath;
  final String? mimeType;
  final String? sharedText;
  final DateTime receivedAt;

  const SharedExpensePayload({
    this.error,
    this.temporary = false,
    this.imagePath,
    this.mimeType,
    this.sharedText,
    required this.receivedAt,
  });

  bool get isExport =>
      mimeType == 'text/csv' ||
      mimeType == 'application/json' ||
      mimeType == 'text/tab-separated-values';
  bool get hasImage => imagePath != null && imagePath!.trim().isNotEmpty;
  bool get hasText => sharedText != null && sharedText!.trim().isNotEmpty;
  bool get isValid => hasImage || hasText || isExport || error != null;

  static SharedExpensePayload? fromDynamic(dynamic raw) {
    if (raw is! Map) return null;
    final map = Map<String, dynamic>.from(raw);
    final path = map['path']?.toString().trim();
    final mime = map['mimeType']?.toString().trim();
    final text = map['text']?.toString().trim();
    final payload = SharedExpensePayload(
      error: map['error']?.toString(),
      temporary: map['temporary'] == true,
      imagePath: (path != null && path.isNotEmpty) ? path : null,
      mimeType: (mime != null && mime.isNotEmpty) ? mime : null,
      sharedText: (text != null && text.isNotEmpty) ? text : null,
      receivedAt: DateTime.now(),
    );
    return payload.isValid ? payload : null;
  }

  Future<void> release() async {
    if (!temporary || !hasImage) return;
    final file = File(imagePath!);
    if (!file.path.contains('/shared_receipts/shared_')) return;
    try {
      await file.delete();
    } on FileSystemException {
      // Android may have already cleared the cache.
    }
  }

  Future<Uint8List?> readImageBytes() async {
    if (!hasImage) return null;
    final file = File(imagePath!);
    if (!await file.exists()) return null;
    return file.readAsBytes();
  }
}

/// Bridges native OS Share Sheet (`ACTION_SEND`) image/text payloads to Flutter.
class ShareToTrackService {
  ShareToTrackService({this.enablePlatformChannel = true});

  static const String channelName = 'com.ayush.expenses/share_intent';
  static const MethodChannel _channel = MethodChannel(channelName);

  final bool enablePlatformChannel;
  final ValueNotifier<SharedExpensePayload?> pendingPayload =
      ValueNotifier<SharedExpensePayload?>(null);

  bool _initialized = false;
  bool _disposed = false;
  final _queue = <SharedExpensePayload>[];

  void _receive(SharedExpensePayload item) {
    if (_disposed) {
      unawaited(item.release());
    } else if (pendingPayload.value == null) {
      pendingPayload.value = item;
    } else {
      _queue.add(item);
    }
  }

  Future<void> init() async {
    if (_initialized || !enablePlatformChannel || kIsWeb) return;
    if (defaultTargetPlatform != TargetPlatform.android) return;
    _initialized = true;

    _channel.setMethodCallHandler((call) async {
      if (call.method == 'onSharedPayload') {
        final parsed = SharedExpensePayload.fromDynamic(call.arguments);
        if (parsed != null) {
          _receive(parsed);
        }
      }
    });

    try {
      final raw = await _channel.invokeMethod<dynamic>(
        'getInitialSharedPayload',
      );
      final parsed = SharedExpensePayload.fromDynamic(raw);
      if (parsed != null) {
        _receive(parsed);
      }
    } on MissingPluginException {
      // Ignored in tests and unsupported platforms.
    } on PlatformException catch (e) {
      debugPrint('ShareToTrackService init error: ${e.message}');
    }
  }

  void clearPending() {
    pendingPayload.value = _queue.isEmpty ? null : _queue.removeAt(0);
  }

  void discardAll() {
    final current = pendingPayload.value;
    if (current != null) unawaited(current.release());
    for (final item in _queue) {
      unawaited(item.release());
    }
    _queue.clear();
    pendingPayload.value = null;
  }

  void dispose() {
    if (_initialized && enablePlatformChannel && !kIsWeb) {
      _channel.setMethodCallHandler(null);
    }
    _disposed = true;
    discardAll();
    pendingPayload.dispose();
  }
}
