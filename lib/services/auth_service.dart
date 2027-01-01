import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import 'launch_config.dart';

import 'package:flutter/foundation.dart' show kIsWeb;

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:google_sign_in/google_sign_in.dart';

import '../models/app_user.dart';
import '../models/expense.dart';
import 'rate_limit_service.dart';

/// Thrown when the user explicitly dismisses the Google Sign-In picker.
class AuthCancelledException implements Exception {
  const AuthCancelledException();

  @override
  String toString() => 'Sign-in cancelled.';
}

class RecentLoginRequired implements Exception {
  const RecentLoginRequired();
  @override
  String toString() => 'Please verify your identity again.';
}

/// Handles Google OAuth sign-in, sign-out, Firestore user profile creation,
/// atomic `@username` reservation, onboarding state, data export, and account deletion.
class AuthService {
  AuthService({
    FirebaseAuth? firebaseAuth,
    FirebaseFirestore? firestore,
    GoogleSignIn? googleSignIn,
    this._rateLimitService,
  }) : _auth = firebaseAuth ?? FirebaseAuth.instance,
       _firestore = firestore ?? FirebaseFirestore.instance,
       _googleSignIn =
           googleSignIn ?? (kIsWeb ? null : GoogleSignIn(scopes: ['email']));

  final FirebaseAuth _auth;
  final FirebaseFirestore _firestore;
  final GoogleSignIn? _googleSignIn;
  final RateLimitService? _rateLimitService;

  CollectionReference<Map<String, dynamic>> get _usersRef =>
      _firestore.collection('users');

  CollectionReference<Map<String, dynamic>> get _usersPublicRef =>
      _firestore.collection('users_public');

  CollectionReference<Map<String, dynamic>> get _usernamesRef =>
      _firestore.collection('usernames');

  CollectionReference<Map<String, dynamic>> get _emailLookupRef =>
      _firestore.collection('emailLookup');

  CollectionReference<Map<String, dynamic>> get _expensesRef =>
      _firestore.collection('expenses');

  static final RegExp _usernamePattern = RegExp(r'^[a-z0-9_]{3,20}$');

  // Emit only genuine account transitions. Token refreshes must not rebuild
  // the navigator or start another profile creation.
  Stream<User?> get authStateChanges => _auth
      .userChanges()
      .map((user) => (user: user, id: user?.uid, verified: user?.emailVerified))
      .distinct((a, b) => a.id == b.id && a.verified == b.verified)
      .map((state) => state.user);

  String? _deletingUid;
  Future<void> redirectToGoogle() async {
    await _auth.signInWithRedirect(GoogleAuthProvider());
  }

  User? get currentFirebaseUser => _auth.currentUser;

  // One setup path for a popup, redirect, password, verification or restore.
  // Never recreate a missing document after deletion has begun.
  Stream<AppUser?> watchUserProfile(String uid) async* {
    final user = _auth.currentUser;
    if (user == null || user.uid != uid || !user.emailVerified) return;
    final token = await user.getIdTokenResult();
    if (token.claims?['email_verified'] != true) {
      await user.getIdToken(true);
    }
    if (_deletingUid == uid || _auth.currentUser?.uid != uid) return;
    final profile = await _ensureUserDocument(user);
    if (_auth.currentUser?.uid != uid || _deletingUid == uid) return;
    yield profile;
    await for (final snapshot in _usersRef.doc(uid).snapshots()) {
      if (_auth.currentUser?.uid != uid) return;
      if (_deletingUid == uid || !snapshot.exists) continue;
      yield AppUser.fromMap(snapshot.data()!, documentId: snapshot.id);
    }
  }

  Future<AppUser?> fetchUserProfile(String uid) async {
    final snapshot = await _usersRef.doc(uid).get();
    final data = snapshot.data();
    if (!snapshot.exists || data == null) return null;
    return AppUser.fromMap(data, documentId: snapshot.id);
  }

  bool get canSetGooglePassword {
    final user = _auth.currentUser;
    return user != null && user.emailVerified &&
        user.providerData.any((p) => p.providerId == 'google.com');
  }

  Future<void> setGooglePassword(String uid, String email, String password) async {
    final user = _auth.currentUser;
    if (user == null || user.uid != uid || !canSetGooglePassword ||
        user.email?.toLowerCase() != email.trim().toLowerCase()) {
      throw FirebaseAuthException(code: 'requires-recent-login');
    }
    await user.updatePassword(password);
  }

  Future<void> signInWithEmail(String email, String password) async {
    final result = await _auth.signInWithEmailAndPassword(
      email: email.trim(),
      password: password,
    );
    final user = result.user;
    if (user == null) throw StateError('No account returned.');
  }

  Future<void> signInWithGoogle() async {
    if (kIsWeb) {
      final result = await _auth.signInWithPopup(GoogleAuthProvider());
      if (result.user == null) throw const AuthCancelledException();
      return;
    }
    final googleUser = await _googleSignIn!.signIn();
    if (googleUser == null) {
      throw const AuthCancelledException();
    }

    final googleAuth = await googleUser.authentication;
    if (googleAuth.idToken == null && googleAuth.accessToken == null) {
      throw Exception('Could not retrieve Google login tokens. Try again.');
    }

    final credential = GoogleAuthProvider.credential(
      accessToken: googleAuth.accessToken,
      idToken: googleAuth.idToken,
    );

    final userCredential = await _auth.signInWithCredential(credential);
    final firebaseUser = userCredential.user;
    if (firebaseUser == null) {
      throw Exception('Sign-in failed. No account returned by Firebase.');
    }
  }

  Future<AppUser> _ensureUserDocument(User firebaseUser) async {
    final email = (firebaseUser.email ?? '').trim().toLowerCase();
    if (email.isEmpty) {
      throw Exception('Your account did not share an email address.');
    }

    final fallbackName =
        (firebaseUser.displayName != null &&
            firebaseUser.displayName!.trim().isNotEmpty)
        ? firebaseUser.displayName!.trim()
        : email.split('@').first;

    final userRef = _usersRef.doc(firebaseUser.uid);

    final user = await _firestore.runTransaction<AppUser>((tx) async {
      final snapshot = await tx.get(userRef);

      if (snapshot.exists && snapshot.data() != null) {
        final existing = AppUser.fromMap(
          snapshot.data()!,
          documentId: snapshot.id,
        );

        final needsNameFix =
            existing.displayName.trim().isEmpty ||
            existing.displayName == 'User';
        final resolvedName = needsNameFix ? fallbackName : existing.displayName;

        if (existing.email != email || needsNameFix) {
          final updated = existing.copyWith(
            email: email,
            displayName: resolvedName,
          );
          tx.set(userRef, {
            'email': updated.email,
            'displayName': updated.displayName,
          }, SetOptions(merge: true));
          return updated;
        }

        return existing;
      }

      if (_deletingUid == firebaseUser.uid ||
          _auth.currentUser?.uid != firebaseUser.uid) {
        throw const AuthCancelledException();
      }
      final newUser = AppUser(
        uid: firebaseUser.uid,
        email: email,
        username: null,
        displayName: fallbackName,
        friendUids: const [],
        createdAt: DateTime.now(),
      );

      tx.set(userRef, newUser.toMap());
      return newUser;
    });

    // Keep public-safe exact email & username mirrors synced (best-effort).
    unawaited(_syncLookupMirrors(user));
    return user;
  }

  Future<void> _syncLookupMirrors(AppUser user) async {
    try {
      final cleanUpi = (user.upiId != null && user.upiId!.trim().isNotEmpty)
          ? user.upiId!.trim()
          : null;
      final batch = _firestore.batch();
      batch.set(_usersPublicRef.doc(user.uid), {
        'uid': user.uid,
        'displayName': user.displayName,
        'username': user.username,
        'upiId': cleanUpi,
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
      if (user.email.isNotEmpty) {
        batch.set(_emailLookupRef.doc(user.email), {
          'uid': user.uid,
          'displayName': user.displayName,
          'username': user.username,
          'upiId': cleanUpi,
          'updatedAt': FieldValue.serverTimestamp(),
        }, SetOptions(merge: true));
      }
      if (user.hasUsername) {
        batch.set(_usernamesRef.doc(user.username!), {
          'uid': user.uid,
          'displayName': user.displayName,
          'username': user.username,
          'upiId': cleanUpi,
        }, SetOptions(merge: true));
      }
      await batch.commit();
    } catch (_) {
      // Non-fatal if rules aren't yet deployed or device is offline.
    }
  }

  /// Checks whether a username handle is free (rate-limited).
  Future<bool> isUsernameAvailable({
    required String uid,
    required String rawUsername,
  }) async {
    final normalized = rawUsername.trim().toLowerCase().replaceFirst('@', '');
    if (!_usernamePattern.hasMatch(normalized)) return false;

    if (_rateLimitService != null) {
      await _rateLimitService.checkAndConsume(
        uid: uid,
        action: RateLimitedAction.friendEmailLookup,
        isPro: false,
      );
    }

    final doc = await _usernamesRef.doc(normalized).get();
    if (!doc.exists || doc.data() == null) return true;
    return doc.data()!['uid'] == uid;
  }

  /// Atomically reserves a unique lowercase `@username` for `uid`.
  Future<void> claimUsername({
    required String uid,
    required String rawUsername,
  }) async {
    final normalized = rawUsername.trim().toLowerCase().replaceFirst('@', '');

    if (!_usernamePattern.hasMatch(normalized)) {
      throw Exception(
        'Username must be 3–20 characters (letters, numbers, or underscores).',
      );
    }

    final userRef = _usersRef.doc(uid);
    final usernameRef = _usernamesRef.doc(normalized);

    AppUser? claimedUser;

    await _firestore.runTransaction((tx) async {
      final usernameDoc = await tx.get(usernameRef);
      final userDoc = await tx.get(userRef);

      if (!userDoc.exists || userDoc.data() == null) {
        throw Exception('User profile not found. Please sign in again.');
      }

      final existingUser = AppUser.fromMap(
        userDoc.data()!,
        documentId: userDoc.id,
      );
      final existingUsername = existingUser.username?.trim().toLowerCase();

      if (existingUsername != null && existingUsername.isNotEmpty) {
        if (existingUsername == normalized) {
          claimedUser = existingUser;
          return;
        }
        throw Exception('You have already claimed @$existingUsername.');
      }

      if (usernameDoc.exists && usernameDoc.data() != null) {
        final ownerUid = usernameDoc.data()!['uid'] as String?;
        if (ownerUid != uid) {
          throw Exception('@$normalized is already taken. Try another one.');
        }
      }

      tx.set(usernameRef, {
        'uid': uid,
        'username': normalized,
        'displayName': existingUser.displayName,
        'createdAt': FieldValue.serverTimestamp(),
      });

      tx.set(userRef, {'username': normalized}, SetOptions(merge: true));

      claimedUser = existingUser.copyWith(username: normalized);
    });

    if (claimedUser != null) {
      await _syncLookupMirrors(claimedUser!);
    }
  }

  /// Marks the animated first-time startup guide as completed in Firestore.
  Future<void> markOnboardingCompleted(String uid) async {
    await _usersRef.doc(uid).set({
      'hasCompletedOnboarding': true,
    }, SetOptions(merge: true));
  }

  /// Updates editable profile metadata (display name and optional personal UPI ID).
  Future<void> updateProfile({
    required AppUser currentUser,
    required String displayName,
    String? upiId,
  }) async {
    final trimmedName = displayName.trim();
    if (trimmedName.isEmpty) {
      throw Exception('Display name cannot be empty.');
    }
    final cleanedUpi = upiId?.trim();
    if (cleanedUpi != null &&
        cleanedUpi.isNotEmpty &&
        !RegExp(r'^[a-zA-Z0-9.\-_]{2,}@[a-zA-Z]{2,}$').hasMatch(cleanedUpi)) {
      throw Exception('Enter a valid UPI ID (e.g., name@okaxis).');
    }

    final updateMap = <String, dynamic>{
      'displayName': trimmedName,
      'upiId': (cleanedUpi == null || cleanedUpi.isEmpty) ? null : cleanedUpi,
    };

    await _usersRef
        .doc(currentUser.uid)
        .set(updateMap, SetOptions(merge: true));
    await _syncLookupMirrors(
      currentUser.copyWith(displayName: trimmedName, upiId: cleanedUpi),
    );
  }

  /// Exports user's profile and expenses as formatted JSON (DPDP / GDPR portability).
  Future<String> exportUserDataJson(String uid) async {
    final profileDoc = await _usersRef.doc(uid).get();
    final expensesSnap = await _expensesRef
        .where('participantIds', arrayContains: uid)
        .get();

    final expenses = expensesSnap.docs
        .map((d) => Expense.fromMap(d.data(), documentId: d.id).toMap())
        .toList();

    final payload = {
      'exportedAt': DateTime.now().toIso8601String(),
      'profile': profileDoc.data(),
      'expenseCount': expenses.length,
      'expenses': expenses,
    };

    return const JsonEncoder.withIndent('  ').convert(payload);
  }

  bool get usesGoogle =>
      _auth.currentUser?.providerData.any(
        (provider) => provider.providerId == 'google.com',
      ) ??
      false;

  Future<void> confirmIdentity(String uid, String password) async {
    final user = _auth.currentUser;
    if (user == null || user.uid != uid) throw const RecentLoginRequired();
    if (usesGoogle) {
      if (kIsWeb) {
        await user.reauthenticateWithPopup(GoogleAuthProvider());
      } else {
        await user.reauthenticateWithProvider(GoogleAuthProvider());
      }
    } else {
      await user.reauthenticateWithCredential(
        EmailAuthProvider.credential(email: user.email!, password: password),
      );
    }
  }

  /// Deletes the user's profile locks, solo expenses, and Firebase Auth account.
  Future<void> deleteAccount(AppUser user) async {
    final firebaseUser = _auth.currentUser;
    if (firebaseUser == null || firebaseUser.uid != user.uid) {
      throw Exception('Sign in again before deleting your account.');
    }

    final endpoint = serverEndpoint('delete-account');
    if (endpoint == null) {
      throw Exception(
        'Account deletion is unavailable on this build. Contact ayushgohil7899@gmail.com.',
      );
    }
    if (_deletingUid != null) {
      throw Exception('Deletion is already in progress.');
    }
    _deletingUid = user.uid;
    try {
      final token = await firebaseUser.getIdToken();
      if (token == null) throw const RecentLoginRequired();
      final response = await http
          .post(
            endpoint,
            headers: {
              'Authorization': 'Bearer $token',
              'Content-Type': 'application/json',
            },
            body: jsonEncode({'confirm': true}),
          )
          .timeout(const Duration(seconds: 55));
      if (response.statusCode == 401) {
        throw const RecentLoginRequired();
      }
      if (response.statusCode != 200 ||
          jsonDecode(response.body)['ok'] != true) {
        throw Exception(
          'Could not complete deletion. Retry or contact ayushgohil7899@gmail.com.',
        );
      }
      // The caller clears widget data and signs out once after confirmed deletion.
    } finally {
      _deletingUid = null;
    }
  }

  /// Signs out from Google Sign-In (best-effort) and Firebase Auth.
  Future<void> signOut() async {
    try {
      await _googleSignIn?.signOut();
    } catch (_) {
      // Ignore platform errors (e.g., macOS/Linux fallback).
    }
    await _auth.signOut();
  }
}
