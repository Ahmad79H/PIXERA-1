import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/release.dart';
import '../theme/colors.dart';

/// Locally persisted Focus Room session.
class RoomSession {
  const RoomSession({required this.roomCode, required this.password, this.syncEnabled = true});

  final String roomCode;
  final String password;
  final bool syncEnabled;

  Map<String, Object?> toJson() =>
      <String, Object?>{'roomCode': roomCode, 'password': password, 'syncEnabled': syncEnabled};

  factory RoomSession.fromJson(Map<String, Object?> json) => RoomSession(
        roomCode: (json['roomCode'] as String?) ?? '',
        password: (json['password'] as String?) ?? '',
        syncEnabled: (json['syncEnabled'] as bool?) ?? true,
      );

  @override
  String toString() => 'RoomSession($roomCode)';
}

/// Hybrid local store:
///  * shared_preferences → theme, consent, popup day key, cached release, last
///    notified release stamp, blocked uid, active room code.
///  * flutter_secure_storage → the room password Dart may need for decryption.
///
/// The native Kotlin service keeps its own copy (SharedPreferences) because it
/// must keep working when the app process is dead.
class RoomSessionStore {
  RoomSessionStore({FlutterSecureStorage? secureStorage, SharedPreferences? prefs})
      : _secure = secureStorage ??
            const FlutterSecureStorage(
              aOptions: AndroidOptions(encryptedSharedPreferences: true),
            ),
        _prefsOverride = prefs;

  static const String keyRoomCode = 'active_room_code';
  static const String keyRoomPassword = 'active_room_password';
  static const String keyConsent = 'consent_accepted';
  static const String keyThemeMode = 'app_theme_mode';
  static const String keyPopupCountDay = 'popup_ad_show_count_day';
  static const String keyPopupCount = 'popup_ad_show_count';
  static const String keyPopupLastShownAt = 'popup_ad_last_shown_at_ms';
  static const String keyRelease = 'cached_release_json';
  static const String keyReleaseCheckedAt = 'release_checked_at_ms';
  static const String keyLastNotifiedRelease = 'last_notified_release_stamp';
  static const String keyBlockedUid = 'blocked_access_uid';

  final FlutterSecureStorage _secure;
  final SharedPreferences? _prefsOverride;
  SharedPreferences? _prefs;

  Future<SharedPreferences> get _preferences async =>
      _prefs ??= _prefsOverride ?? await SharedPreferences.getInstance();

  Future<RoomSession?> loadSession() async {
    final prefs = await _preferences;
    final code = prefs.getString(keyRoomCode);
    if (code == null || code.isEmpty) return null;
    String password = '';
    try {
      password = await _secure.read(key: keyRoomPassword) ?? '';
    } catch (_) {
      password = prefs.getString('plain_$keyRoomPassword') ?? '';
    }
    if (password.isEmpty) {
      // Secure storage unavailable but the user still had a session: treat as
      // inactive so the UI re-prompts instead of silently failing decryption.
      return null;
    }
    return RoomSession(roomCode: code, password: password, syncEnabled: true);
  }

  Future<void> saveSession(RoomSession session) async {
    final prefs = await _preferences;
    await prefs.setString(keyRoomCode, session.roomCode);
    try {
      await _secure.write(key: keyRoomPassword, value: session.password);
    } catch (_) {
      await prefs.setString('plain_$keyRoomPassword', session.password);
    }
  }

  Future<void> clearSession() async {
    final prefs = await _preferences;
    await prefs.remove(keyRoomCode);
    await prefs.remove('plain_$keyRoomPassword');
    try {
      await _secure.delete(key: keyRoomPassword);
    } catch (_) {
      // nothing else to clear
    }
  }

  Future<bool> getConsentAccepted() async => (await _preferences).getBool(keyConsent) ?? false;

  Future<void> setConsentAccepted(bool accepted) async {
    await (await _preferences).setBool(keyConsent, accepted);
  }

  Future<AppThemeMode> loadThemeMode() async {
    final raw = (await _preferences).getString(keyThemeMode);
    return AppThemeMode.fromRaw(raw);
  }

  Future<void> saveThemeMode(AppThemeMode mode) async {
    await (await _preferences).setString(keyThemeMode, mode.name);
  }

  /// How many popups were already shown on [dayKey] (local calendar day).
  Future<int> loadPopupShowCount(String dayKey) async {
    final prefs = await _preferences;
    if (prefs.getString(keyPopupCountDay) != dayKey) return 0;
    return prefs.getInt(keyPopupCount) ?? 0;
  }

  /// Stores the number of popups shown on [dayKey].
  Future<void> savePopupShowCount(String dayKey, int count) async {
    final prefs = await _preferences;
    await prefs.setString(keyPopupCountDay, dayKey);
    await prefs.setInt(keyPopupCount, count < 0 ? 0 : count);
  }

  /// When the last popup was shown (0 when never).
  Future<int> loadPopupLastShownAtMs() async =>
      (await _preferences).getInt(keyPopupLastShownAt) ?? 0;

  Future<void> savePopupLastShownAtMs(int atMs) async {
    await (await _preferences).setInt(keyPopupLastShownAt, atMs);
  }

  Future<AppRelease?> loadCachedRelease() async {
    final raw = (await _preferences).getString(keyRelease);
    if (raw == null || raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) return AppRelease.fromJson(decoded);
      if (decoded is Map) return AppRelease.fromJson(decoded.cast<String, Object?>());
    } catch (_) {
      return null;
    }
    return null;
  }

  Future<void> saveCachedRelease(AppRelease? release) async {
    final prefs = await _preferences;
    if (release == null) {
      await prefs.remove(keyRelease);
    } else {
      await prefs.setString(keyRelease, jsonEncode(release.toJson()));
    }
    await prefs.setInt(keyReleaseCheckedAt, DateTime.now().millisecondsSinceEpoch);
  }

  Future<String?> loadLastNotifiedReleaseStamp() async =>
      (await _preferences).getString(keyLastNotifiedRelease);

  Future<void> saveLastNotifiedReleaseStamp(String stamp) async {
    await (await _preferences).setString(keyLastNotifiedRelease, stamp);
  }

  Future<String?> loadBlockedUid() async => (await _preferences).getString(keyBlockedUid);

  Future<void> saveBlockedUid(String uid) async {
    await (await _preferences).setString(keyBlockedUid, uid);
  }

  Future<void> clearBlockedUid() async {
    await (await _preferences).remove(keyBlockedUid);
  }

  /// Local calendar day key (YYYY-MM-DD) used by the once-per-day popup ad.
  static String localDayKey([DateTime? now]) {
    final date = now ?? DateTime.now();
    final month = date.month.toString().padLeft(2, '0');
    final day = date.day.toString().padLeft(2, '0');
    return '${date.year}-$month-$day';
  }
}
