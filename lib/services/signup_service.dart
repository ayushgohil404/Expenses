import 'dart:convert';

import 'package:http/http.dart' as http;

import 'launch_config.dart';

class SignupException implements Exception {
  const SignupException(this.message);
  final String message;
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
    502 => 'The email could not be delivered. Check the address and try again in a minute.',
    503 => 'Email signup is temporarily unavailable. Please contact support if this continues.',
    429 => 'Too many requests. Please wait before requesting another code.',
    _ => 'Email verification is unavailable. Try again later or continue with Google.',
  });
}
