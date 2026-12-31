import 'package:flutter/foundation.dart';

const paidPlansEnabled = false;

Uri? serverEndpoint(String path) {
  const origin = String.fromEnvironment(
    'MONETRA_API_ORIGIN',
    defaultValue: 'https://montera-sand.vercel.app',
  );
  if (kIsWeb) return Uri.base.resolve('/api/$path');
  final uri = Uri.tryParse(origin);
  if (uri == null || uri.scheme != 'https' || uri.host.isEmpty) return null;
  return uri.resolve('/api/$path');
}
