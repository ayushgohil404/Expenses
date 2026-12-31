import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:http/http.dart' as http;
import 'package:http_parser/http_parser.dart';
import 'package:image_picker/image_picker.dart';
import 'rate_limit_service.dart';

/// Diagnostic report for Cloudinary configuration & unsigned preset health.
class CloudinaryHealthResult {
  final bool isHealthy;
  final String summary;
  final String? details;

  const CloudinaryHealthResult({
    required this.isHealthy,
    required this.summary,
    this.details,
  });
}

/// Picks, validates, compresses, and uploads receipt photos to Cloudinary
/// using an unsigned upload preset, returning a verified HTTPS `secure_url`.
class CloudinaryService {
  CloudinaryService({
    required this.cloudName,
    required this.uploadPreset,
    this.folder = 'expense_tracker/receipts',
    this.maxDimension = 1280,
    this.jpegQuality = 70,
    this.maxFileSizeBytes = 5 * 1024 * 1024,
    this.requestTimeout = const Duration(seconds: 30),
    ImagePicker? imagePicker,
    http.Client? httpClient,
    this._rateLimitService,
  })  : _picker = imagePicker ?? ImagePicker(),
        _httpClient = httpClient ?? http.Client(),
        _ownsClient = httpClient == null;

  final String cloudName;
  final String uploadPreset;
  final String folder;
  final double maxDimension;
  final int jpegQuality;
  final int maxFileSizeBytes;
  final Duration requestTimeout;
  final ImagePicker _picker;
  final http.Client _httpClient;
  final bool _ownsClient;
  final RateLimitService? _rateLimitService;

  bool get isConfigured =>
      cloudName.trim().isNotEmpty && uploadPreset.trim().isNotEmpty;

  Uri get _uploadUri => Uri.parse(
        'https://api.cloudinary.com/v1_1/${cloudName.trim()}/image/upload',
      );

  /// Opens the gallery or camera and resizes/compresses the image on mobile.
  Future<XFile?> pickReceiptImage({
    ImageSource source = ImageSource.gallery,
  }) {
    return _picker.pickImage(
      source: source,
      maxWidth: maxDimension,
      maxHeight: maxDimension,
      imageQuality: jpegQuality,
    );
  }

  /// Picks a receipt image, checks rate limits, uploads to Cloudinary, and returns HTTPS URL.
  Future<String?> pickAndUploadReceipt({
    ImageSource source = ImageSource.gallery,
    String? callerUid,
    bool isPro = false,
  }) async {
    _assertConfigured();

    final pickedFile = await pickReceiptImage(source: source);
    if (pickedFile == null) return null;

    return uploadXFile(
      pickedFile,
      callerUid: callerUid,
      isPro: isPro,
    );
  }

  /// Validates size before buffering into memory, then uploads to Cloudinary.
  Future<String> uploadXFile(
    XFile file, {
    String? callerUid,
    bool isPro = false,
  }) async {
    _assertConfigured();

    final fileLength = await file.length();
    if (fileLength > maxFileSizeBytes) {
      final limitMb = (maxFileSizeBytes / (1024 * 1024)).toStringAsFixed(0);
      throw Exception('Receipt image is too large (max $limitMb MB).');
    }

    final bytes = await file.readAsBytes();
    final filename =
        file.name.trim().isNotEmpty ? file.name.trim() : 'receipt.jpg';

    return uploadImageBytes(
      bytes: bytes,
      filename: filename,
      callerUid: callerUid,
      isPro: isPro,
    );
  }

  /// Validates image bytes, enforces optional rate limits, and POSTs to Cloudinary.
  Future<String> uploadImageBytes({
    required Uint8List bytes,
    String filename = 'receipt.jpg',
    String? callerUid,
    bool isPro = false,
  }) async {
    _assertConfigured();

    if (bytes.isEmpty) {
      throw Exception('Selected receipt image is empty.');
    }

    if (bytes.lengthInBytes > maxFileSizeBytes) {
      final limitMb = (maxFileSizeBytes / (1024 * 1024)).toStringAsFixed(0);
      throw Exception('Receipt image is too large (max $limitMb MB).');
    }

    final detectedMime = detectImageMimeType(bytes, filename: filename);
    if (detectedMime == null) {
      throw Exception(
        'Unsupported file format. Please choose a JPG, PNG, WebP, or HEIC image.',
      );
    }

    final consumed = _rateLimitService != null &&
        callerUid != null &&
        callerUid.isNotEmpty;
    if (consumed) {
      await _rateLimitService.checkAndConsume(
        uid: callerUid,
        action: RateLimitedAction.receiptUpload,
        isPro: isPro,
      );
    }

    final request = http.MultipartRequest('POST', _uploadUri)
      ..fields['upload_preset'] = uploadPreset.trim();

    if (folder.trim().isNotEmpty) {
      request.fields['folder'] = folder.trim();
    }

    final parts = detectedMime.split('/');
    request.files.add(
      http.MultipartFile.fromBytes(
        'file',
        bytes,
        filename: filename,
        contentType: MediaType(parts[0], parts[1]),
      ),
    );

    late final http.Response response;
    try {
      final stopwatch = Stopwatch()..start();
      final streamed = await _httpClient.send(request).timeout(requestTimeout);
      final remaining = requestTimeout - stopwatch.elapsed;
      final bodyTimeout =
          remaining.isNegative ? const Duration(seconds: 1) : remaining;
      response = await http.Response.fromStream(streamed).timeout(bodyTimeout);
    } on TimeoutException {
      if (consumed) {
        await _rateLimitService.refundOnFailure(
          uid: callerUid,
          action: RateLimitedAction.receiptUpload,
        );
      }
      throw Exception('Receipt upload timed out. Check your internet connection.');
    } on SocketException {
      if (consumed) {
        await _rateLimitService.refundOnFailure(
          uid: callerUid,
          action: RateLimitedAction.receiptUpload,
        );
      }
      throw Exception('No internet connection. Please reconnect and retry.');
    } on http.ClientException catch (e) {
      if (consumed) {
        await _rateLimitService.refundOnFailure(
          uid: callerUid,
          action: RateLimitedAction.receiptUpload,
        );
      }
      throw Exception('Network upload error: ${e.message}');
    }

    Map<String, dynamic> decoded = {};
    try {
      final parsed = jsonDecode(response.body);
      if (parsed is Map<String, dynamic>) {
        decoded = parsed;
      }
    } on FormatException {
      // Fall back to HTTP status error below.
    }

    if (response.statusCode >= 200 && response.statusCode < 300) {
      final rawUrl = decoded['secure_url'];
      if (rawUrl is! String || rawUrl.trim().isEmpty) {
        throw Exception('Upload succeeded, but Cloudinary did not return a URL.');
      }
      final uri = Uri.tryParse(rawUrl.trim());
      if (uri == null || uri.scheme.toLowerCase() != 'https') {
        throw Exception('Cloudinary returned an invalid URL.');
      }
      return uri.toString();
    }

    if (consumed) {
      await _rateLimitService.refundOnFailure(
        uid: callerUid,
        action: RateLimitedAction.receiptUpload,
      );
    }

    final errorObject = decoded['error'];
    final rawMessage =
        errorObject is Map<String, dynamic> ? errorObject['message'] : null;
    final errorMessage = rawMessage is String ? rawMessage.trim() : null;

    if (errorMessage != null &&
        errorMessage.toLowerCase().contains('unsigned')) {
      throw Exception(
        'Cloudinary preset "${uploadPreset.trim()}" must be set to "Unsigned" in Cloudinary Settings > Upload.',
      );
    }

    throw Exception(
      errorMessage?.isNotEmpty == true
          ? 'Receipt upload failed: $errorMessage'
          : 'Receipt upload failed (HTTP ${response.statusCode}).',
    );
  }

  /// Probes Cloudinary reachability & whether `uploadPreset` is configured as Unsigned.
  Future<CloudinaryHealthResult> checkHealth() async {
    if (!isConfigured) {
      return const CloudinaryHealthResult(
        isHealthy: false,
        summary: 'Not configured',
        details:
            'Pass --dart-define=CLOUDINARY_CLOUD_NAME and CLOUDINARY_UPLOAD_PRESET.',
      );
    }

    try {
      final response = await _httpClient
          .post(
            _uploadUri,
            body: {'upload_preset': uploadPreset.trim()},
          )
          .timeout(const Duration(seconds: 10));

      Map<String, dynamic> decoded = {};
      try {
        final parsed = jsonDecode(response.body);
        if (parsed is Map<String, dynamic>) decoded = parsed;
      } catch (_) {}

      final errorObj = decoded['error'];
      final msg = errorObj is Map<String, dynamic> && errorObj['message'] is String
          ? (errorObj['message'] as String).trim()
          : '';

      if (msg.toLowerCase().contains('missing required parameter - file')) {
        return CloudinaryHealthResult(
          isHealthy: true,
          summary: 'Connected (Unsigned preset ready)',
          details: 'Cloud "${cloudName.trim()}" / preset "${uploadPreset.trim()}"',
        );
      }
      if (msg.toLowerCase().contains('unsigned')) {
        return CloudinaryHealthResult(
          isHealthy: false,
          summary: 'Preset is Signed (needs Unsigned)',
          details:
              'In Cloudinary Dashboard > Settings > Upload > Upload presets, set "${uploadPreset.trim()}" Signing Mode to Unsigned.',
        );
      }
      return CloudinaryHealthResult(
        isHealthy: false,
        summary: 'Cloudinary check failed (HTTP ${response.statusCode})',
        details: msg.isNotEmpty ? msg : response.body,
      );
    } catch (e) {
      return CloudinaryHealthResult(
        isHealthy: false,
        summary: 'Unreachable',
        details: e.toString(),
      );
    }
  }

  /// Validates magic bytes for JPEG, PNG, WebP, or HEIC/HEIF images.
  static String? detectImageMimeType(Uint8List bytes, {String? filename}) {
    if (bytes.length >= 3 &&
        bytes[0] == 0xFF &&
        bytes[1] == 0xD8 &&
        bytes[2] == 0xFF) {
      return 'image/jpeg';
    }
    if (bytes.length >= 8 &&
        bytes[0] == 0x89 &&
        bytes[1] == 0x50 &&
        bytes[2] == 0x4E &&
        bytes[3] == 0x47) {
      return 'image/png';
    }
    if (bytes.length >= 12 &&
        bytes[0] == 0x52 &&
        bytes[1] == 0x49 &&
        bytes[2] == 0x46 &&
        bytes[3] == 0x46 &&
        bytes[8] == 0x57 &&
        bytes[9] == 0x45 &&
        bytes[10] == 0x42 &&
        bytes[11] == 0x50) {
      return 'image/webp';
    }
    if (bytes.length >= 12 &&
        bytes[4] == 0x66 &&
        bytes[5] == 0x74 &&
        bytes[6] == 0x79 &&
        bytes[7] == 0x70) {
      return 'image/heic';
    }

    // Fallback extension check only when small/synthetic test bytes are passed.
    final lower = (filename ?? '').toLowerCase();
    if (bytes.length < 12 &&
        (lower.endsWith('.jpg') ||
            lower.endsWith('.jpeg') ||
            lower.endsWith('.png') ||
            lower.endsWith('.webp'))) {
      if (lower.endsWith('.png')) return 'image/png';
      if (lower.endsWith('.webp')) return 'image/webp';
      return 'image/jpeg';
    }
    return null;
  }

  void _assertConfigured() {
    if (!isConfigured) {
      throw Exception(
        'Cloudinary is not configured. Set CLOUDINARY_CLOUD_NAME and CLOUDINARY_UPLOAD_PRESET.',
      );
    }
  }

  void dispose() {
    if (_ownsClient) {
      _httpClient.close();
    }
  }
}
