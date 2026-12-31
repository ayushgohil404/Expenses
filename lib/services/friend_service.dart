import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import '../models/app_user.dart';
import 'rate_limit_service.dart';

/// Handles loading the current user's friends (from both `friendUids` and
/// split-created `friendLinks`) and looking up people strictly by exact email
/// or exact `@username`.
class FriendService {
  FriendService({
    FirebaseFirestore? firestore,
    this._rateLimitService,
  })  : _firestore = firestore ?? FirebaseFirestore.instance;

  final FirebaseFirestore _firestore;
  final RateLimitService? _rateLimitService;

  CollectionReference<Map<String, dynamic>> get _usersRef =>
      _firestore.collection('users');

  CollectionReference<Map<String, dynamic>> get _usersPublicRef =>
      _firestore.collection('users_public');

  CollectionReference<Map<String, dynamic>> get _usernamesRef =>
      _firestore.collection('usernames');

  CollectionReference<Map<String, dynamic>> get _emailLookupRef =>
      _firestore.collection('emailLookup');

  CollectionReference<Map<String, dynamic>> get _friendLinksRef =>
      _firestore.collection('friendLinks');

  static const int _whereInChunkSize = 9;
  static final RegExp _emailPattern = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$');
  static final RegExp _usernamePattern = RegExp(r'^[a-z0-9_]{3,20}$');

  /// Streams full `AppUser` profiles for every UID in `friendUids` (and any
  /// additional split peers discovered via `friendLinks` when [currentUid] is set).
  Stream<List<AppUser>> watchFriends(
    List<String> friendUids, {
    String? currentUid,
  }) {
    final initialUids = _normalizeUids(friendUids);

    if (currentUid == null || currentUid.trim().isEmpty) {
      return _watchUsersByIds(initialUids);
    }

    // Watch `friendLinks` so peers added from another user's split appear immediately
    // even when Cloud Functions aren't deployed to mutate `users/{uid}.friendUids`.
    final controller = StreamController<List<AppUser>>();
    StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? linksSub;
    StreamSubscription<List<AppUser>>? usersSub;
    var activeFriendUids = List<String>.from(initialUids);

    void resubscribeUsers(List<String> mergedUids) {
      final oldSub = usersSub;
      if (oldSub != null) {
        unawaited(oldSub.cancel());
      }
      usersSub = _watchUsersByIds(mergedUids).listen(
        (users) {
          if (!controller.isClosed) controller.add(users);
        },
        onError: (Object error, StackTrace stack) {
          if (!controller.isClosed) controller.addError(error, stack);
        },
      );
    }

    controller.onListen = () {
      resubscribeUsers(activeFriendUids);
      linksSub = _friendLinksRef
          .where('uids', arrayContains: currentUid)
          .snapshots()
          .listen(
            (snap) {
              final linked = <String>{...initialUids};
              for (final doc in snap.docs) {
                final rawUids = doc.data()['uids'];
                if (rawUids is List) {
                  for (final id in rawUids.whereType<String>()) {
                    final trimmed = id.trim();
                    if (trimmed.isNotEmpty && trimmed != currentUid) {
                      linked.add(trimmed);
                    }
                  }
                }
              }
              final nextList = linked.toList()..sort();
              if (!_sameSortedList(activeFriendUids, nextList)) {
                activeFriendUids = nextList;
                resubscribeUsers(activeFriendUids);
              }
            },
            onError: (_) {
              // Non-fatal: keep streaming from `initialUids`.
            },
          );
    };

    controller.onCancel = () async {
      final pending = <Future<void>>[];
      if (linksSub != null) pending.add(linksSub!.cancel());
      if (usersSub != null) pending.add(usersSub!.cancel());
      try {
        if (pending.isNotEmpty) {
          await Future.wait(pending);
        }
      } finally {
        if (!controller.isClosed) {
          await controller.close();
        }
      }
    };

    return controller.stream;
  }

  Stream<List<AppUser>> _watchUsersByIds(List<String> uniqueUids) {
    if (uniqueUids.isEmpty) {
      return Stream.value(const []);
    }

    final chunks = _chunkList(uniqueUids, _whereInChunkSize);
    final controller = StreamController<List<AppUser>>();
    final subscriptions =
        <StreamSubscription<QuerySnapshot<Map<String, dynamic>>>>[];
    final latestByChunk = <int, List<AppUser>>{};
    final initializedChunks = <int>{};

    controller.onListen = () {
      for (var i = 0; i < chunks.length; i++) {
        final chunkIndex = i;
        final chunkUids = chunks[i];

        final sub = _usersPublicRef
            .where(FieldPath.documentId, whereIn: chunkUids)
            .snapshots()
            .listen(
              (snapshot) {
                if (controller.isClosed) return;

                latestByChunk[chunkIndex] = snapshot.docs
                    .map((doc) => AppUser.fromMap(doc.data(), documentId: doc.id))
                    .toList();
                initializedChunks.add(chunkIndex);

                // Avoid partial-chunk flicker on first load when >10 friends exist.
                if (initializedChunks.length == chunks.length) {
                  controller.add(_mergeAndSortChunks(latestByChunk));
                }
              },
              onError: (Object error, StackTrace stackTrace) {
                if (!controller.isClosed) {
                  controller.addError(error, stackTrace);
                }
              },
            );

        subscriptions.add(sub);
      }
    };

    controller.onCancel = () async {
      try {
        await Future.wait(subscriptions.map((s) => s.cancel()));
      } catch (_) {
        // Ignore cancellation errors during teardown.
      } finally {
        if (!controller.isClosed) {
          await controller.close();
        }
      }
    };

    return controller.stream;
  }

  /// One-time fetch of friend profiles.
  Future<List<AppUser>> fetchFriends(List<String> friendUids) async {
    final uniqueUids = _normalizeUids(friendUids);
    if (uniqueUids.isEmpty) return const [];

    final chunks = _chunkList(uniqueUids, _whereInChunkSize);
    final latestByChunk = <int, List<AppUser>>{};

    await Future.wait(
      List.generate(chunks.length, (i) async {
        final snapshot = await _usersPublicRef
            .where(FieldPath.documentId, whereIn: chunks[i])
            .get();

        latestByChunk[i] = snapshot.docs
            .map((doc) => AppUser.fromMap(doc.data(), documentId: doc.id))
            .toList();
      }),
    );

    return _mergeAndSortChunks(latestByChunk);
  }

  /// Looks up a single user by exact email OR exact `@username` (rate-limited).
  Future<AppUser?> findUserByExactEmailOrHandle(
    String rawQuery, {
    String? callerUid,
    bool isPro = false,
  }) async {
    final trimmed = rawQuery.trim().toLowerCase();
    if (trimmed.isEmpty) return null;

    if (trimmed.contains('@') && _emailPattern.hasMatch(trimmed)) {
      return findUserByExactEmail(
        trimmed,
        callerUid: callerUid,
        isPro: isPro,
      );
    }

    final handle = trimmed.replaceFirst('@', '');
    if (_usernamePattern.hasMatch(handle)) {
      return findUserByUsername(
        handle,
        callerUid: callerUid,
        isPro: isPro,
      );
    }

    return null;
  }

  /// Finds a single user by exact lowercase email address.
  Future<AppUser?> findUserByExactEmail(
    String rawEmail, {
    String? callerUid,
    bool isPro = false,
  }) async {
    final normalizedEmail = rawEmail.trim().toLowerCase();
    if (!_emailPattern.hasMatch(normalizedEmail)) {
      return null;
    }

    if (_rateLimitService != null && callerUid != null && callerUid.isNotEmpty) {
      await _rateLimitService.checkAndConsume(
        uid: callerUid,
        action: RateLimitedAction.friendEmailLookup,
        isPro: isPro,
      );
    }

    // 1. Privacy-safe O(1) lookup via `emailLookup/{email}`.
    try {
      final lookupDoc = await _emailLookupRef.doc(normalizedEmail).get();
      final data = lookupDoc.data();
      if (lookupDoc.exists && data != null && data['uid'] is String) {
        return AppUser(
          uid: data['uid'] as String,
          email: normalizedEmail,
          username: data['username'] as String?,
          displayName: (data['displayName'] as String?)?.trim().isNotEmpty == true
              ? (data['displayName'] as String).trim()
              : normalizedEmail.split('@').first,
          upiId: data['upiId'] as String?,
        );
      }
    } catch (_) {
      // Fall through to legacy `users` query fallback if emailLookup is missing.
    }

    // 2. Fallback for pre-existing accounts created before `emailLookup`.
    try {
      final snapshot = await _usersRef
          .where('email', isEqualTo: normalizedEmail)
          .limit(1)
          .get();

      if (snapshot.docs.isEmpty) return null;
      final doc = snapshot.docs.first;
      return AppUser.fromMap(doc.data(), documentId: doc.id);
    } on FirebaseException catch (e) {
      if (e.code == 'permission-denied') {
        return null;
      }
      rethrow;
    }
  }

  /// Finds a single user by exact `@username` handle via `usernames/{handle}`.
  Future<AppUser?> findUserByUsername(
    String rawUsername, {
    String? callerUid,
    bool isPro = false,
  }) async {
    final normalized = rawUsername.trim().toLowerCase().replaceFirst('@', '');
    if (!_usernamePattern.hasMatch(normalized)) return null;

    if (_rateLimitService != null && callerUid != null && callerUid.isNotEmpty) {
      await _rateLimitService.checkAndConsume(
        uid: callerUid,
        action: RateLimitedAction.friendEmailLookup,
        isPro: isPro,
      );
    }

    final doc = await _usernamesRef.doc(normalized).get();
    final data = doc.data();
    if (!doc.exists || data == null || data['uid'] is! String) {
      return null;
    }

    return AppUser(
      uid: data['uid'] as String,
      email: (data['email'] as String? ?? '').trim().toLowerCase(),
      username: normalized,
      displayName: (data['displayName'] as String?)?.trim().isNotEmpty == true
          ? (data['displayName'] as String).trim()
          : '@$normalized',
      upiId: data['upiId'] as String?,
    );
  }

  List<AppUser> filterFriends(List<AppUser> friends, String rawQuery) {
    return friends
        .where((friend) => friend.matchesFriendSearch(rawQuery))
        .toList();
  }

  List<String> _normalizeUids(List<String> rawUids) {
    final set = rawUids
        .map((uid) => uid.trim())
        .where((uid) => uid.isNotEmpty)
        .toSet()
        .toList()
      ..sort();
    return set;
  }

  bool _sameSortedList(List<String> a, List<String> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  List<List<String>> _chunkList(List<String> items, int chunkSize) {
    final chunks = <List<String>>[];
    for (var i = 0; i < items.length; i += chunkSize) {
      final end = (i + chunkSize < items.length) ? i + chunkSize : items.length;
      chunks.add(items.sublist(i, end));
    }
    return chunks;
  }

  List<AppUser> _mergeAndSortChunks(Map<int, List<AppUser>> chunks) {
    final byUid = <String, AppUser>{};
    for (final list in chunks.values) {
      for (final user in list) {
        byUid[user.uid] = user;
      }
    }

    return byUid.values.toList()
      ..sort(
        (a, b) => a.displayName.toLowerCase().compareTo(
              b.displayName.toLowerCase(),
            ),
      );
  }
}
