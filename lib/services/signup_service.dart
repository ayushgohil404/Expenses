import 'dart:convert';

import 'package:http/http.dart' as http;

import 'launch_config.dart';

class SignupException implements Exception {
  const SignupException(this.message);
  final String message;
}

Future<bool> codeDeliveryReady() async {
  final uri = serverEndpoint('signup');
  if (uri == null) return false;
  try {
    final response = await http
        .post(
          uri,
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode({'action': 'ready'}),
        )
        .timeout(const Duration(seconds: 6));
    return response.statusCode == 200 &&
        jsonDecode(response.body)['ok'] == true;
  } catch (_) {
    return false;
  }
}

Future<void> signupRequest(String email, String? code, String password) async {
  final uri = serverEndpoint('signup');
  if (uri == null) {
    throw const SignupException(
      'Email signup is not configured on this build. Continue with Google.',
    );
  }
  final response = await http
      .post(
        uri,
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({
          'action': code == null ? 'send' : 'verify',
          'email': email,
          if (code != null) ...{'code': code, 'password': password},
        }),
      )
      .timeout(const Duration(seconds: 25));
  if (response.statusCode == 200 && jsonDecode(response.body)['ok'] == true) {
    return;
  }
  throw SignupException(switch (response.statusCode) {
    401 => 'Invalid or expired code. Check it or request a new one.',
    409 => 'This email already has an account. Sign in instead.',
    422 => 'Choose a stronger password and request a new code.',
    502 => 'Code delivery is unavailable. You can verify with an email link instead.',
    503 => 'Code verification is unavailable. Try an email link instead.',
    429 => 'Too many requests. Please wait before requesting another code.',
    _ => 'Email verification is unavailable. Try again later or continue with Google.',
  });
}
