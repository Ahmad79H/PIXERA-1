/// users/{uid} profile document.
class UserProfile {
  const UserProfile({
    required this.uid,
    this.username = '',
    this.displayName = '',
    this.blocked = false,
  });

  final String uid;
  final String username;
  final String displayName;
  final bool blocked;

  bool get hasUsername => username.trim().isNotEmpty;

  factory UserProfile.fromMap(String uid, Map<String, dynamic> data) {
    return UserProfile(
      uid: uid,
      username: ((data['username'] as String?) ?? '').trim(),
      displayName: ((data['displayName'] as String?) ?? '').trim(),
      blocked: (data['blocked'] as bool?) ?? false,
    );
  }
}

/// usernames/{username} claim registry entry.
class UsernameEntry {
  const UsernameEntry({
    required this.username,
    required this.uid,
    this.displayName = '',
    this.claimedAtMs = 0,
  });

  final String username;
  final String uid;
  final String displayName;
  final int claimedAtMs;
}

/// Username validation shared by the profile screen and the developer panel.
class UsernameValidator {
  UsernameValidator._();

  static final RegExp pattern = RegExp(r'^[a-z0-9_]{3,20}$');

  static String normalize(String raw) {
    var value = raw.trim().toLowerCase();
    if (value.startsWith('@')) value = value.substring(1);
    return value;
  }

  /// Returns a user-facing error message, or null when the handle is valid.
  static String? validate(String raw) {
    final value = normalize(raw);
    if (value.length < 3) return 'Username must be at least 3 characters.';
    if (value.length > 20) return 'Username can be at most 20 characters.';
    if (!pattern.hasMatch(value)) {
      return 'Use only lowercase letters, numbers, and underscores (_).';
    }
    return null;
  }
}
