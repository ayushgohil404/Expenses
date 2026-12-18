class AppUser {
  final String uid;
  final String email;
  final String? username;
  final String displayName;
  final List<String> friendUids;

  const AppUser({
    required this.uid,
    required this.email,
    this.username,
    required this.displayName,
    this.friendUids = const [],
  });

  bool get hasUsername => username != null && username!.trim().isNotEmpty;
  String get handleLabel => hasUsername ? '@$username' : email;

  bool matchesFriendSearch(String rawQuery) {
    final query = rawQuery.trim().toLowerCase().replaceFirst('@', '');
    if (query.isEmpty) return true;
    final matchesUsername = username?.toLowerCase().contains(query) ?? false;
    final matchesEmail = email.toLowerCase().contains(query);
    final matchesName = displayName.toLowerCase().contains(query);
    return matchesUsername || matchesEmail || matchesName;
  }
  AppUser copyWith({
    String? uid,
    String? email,
    String? username,
    String? displayName,
    List<String>? friendUids,
  }) {
    return AppUser(
      uid: uid ?? this.uid,
      email: email ?? this.email,
      username: username ?? this.username,
      displayName: displayName ?? this.displayName,
      friendUids: friendUids ?? this.friendUids,
    );
  }
  Map<String, dynamic> toMap() {
    return {
      'uid': uid,
      'email': email.trim().toLowerCase(),
      'username': username?.trim().toLowerCase(),
      'displayName': displayName.trim(),
      'friendUids': friendUids,
    };
  }
  factory AppUser.fromMap(Map<String, dynamic> map, {String? documentId}) {
    return AppUser(
      uid: documentId ?? (map['uid'] as String? ?? ''),
      email: (map['email'] as String? ?? '').trim().toLowerCase(),
      username: map['username'] as String?,
      displayName: map['displayName'] as String? ?? 'User',
      friendUids: List<String>.from(map['friendUids'] ?? const []),
    );
  }
}
