import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' as sha_lib;
import 'package:cryptography/cryptography.dart';

import '../models/telemetry.dart';

/// Thrown when an encrypted envelope cannot be opened (bad key, corrupt data,
/// wrong password). The GCM tag is always verified before plaintext is returned.
class FolioCryptoException implements Exception {
  FolioCryptoException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Client-side AES-256-GCM envelope + domain separated key derivation.
///
/// Wire contract (shared with the previous Kotlin client):
///  * passHash  = lowercaseHex(SHA-256("folio_auth_v2:" + code + ":" + password))
///  * key       = PBKDF2-HMAC-SHA256(password, salt "folio_enc_v2:" + code,
///                                  10000 iterations, 32 bytes)
///  * envelope  = "v1:" + b64(iv) + ":" + b64(ciphertextWithTag)
///  * IV        = 12 random bytes per write
class FolioCrypto {
  FolioCrypto._();

  static const String envelopePrefix = 'v1:';
  static const int ivLength = 12;
  static const int pbkdf2Iterations = 10000;
  static const int keyLengthBytes = 32;
  static const int maxPackageChars = 160;
  static const int maxLabelChars = 80;
  static const int maxUsageJsonBytes = 21500;

  static final AesGcm _aesGcm = AesGcm.with256bits();
  static final Pbkdf2 _pbkdf2 = Pbkdf2(
    macAlgorithm: Hmac.sha256(),
    iterations: pbkdf2Iterations,
    bits: keyLengthBytes * 8,
  );

  /// Rules require 20..16384 (live) and 20..32768 (usage) characters.
  static const int minEnvelopeChars = 20;
  static const int maxLiveEnvelopeChars = 16384;
  static const int maxUsageEnvelopeChars = 32768;

  static final Map<String, SecretKey> _keyCache = <String, SecretKey>{};

  static String _normalizeCode(String roomCode) => roomCode.trim();

  /// SHA-256 based room password hash. The password is used exactly as typed.
  static String derivePassHash(String roomCode, String password) {
    final input = 'folio_auth_v2:${_normalizeCode(roomCode)}:$password';
    return sha_lib.sha256.convert(utf8.encode(input)).toString();
  }

  /// PBKDF2-HMAC-SHA256 derived AES-256 key.
  static Future<Uint8List> deriveKey(
    String roomCode,
    String password, {
    bool useCache = true,
  }) async {
    final cacheKey = derivePassHash(roomCode, password);
    if (useCache) {
      final cached = _keyCache[cacheKey];
      if (cached != null) return Uint8List.fromList(await cached.extractBytes());
    }
    final key = await _pbkdf2.deriveKey(
      secretKey: SecretKey(utf8.encode(password)),
      nonce: utf8.encode('folio_enc_v2:${_normalizeCode(roomCode)}'),
    );
    if (useCache) {
      if (_keyCache.length > 32) _keyCache.clear();
      _keyCache[cacheKey] = key;
    }
    return Uint8List.fromList(await key.extractBytes());
  }

  /// Production encryption: fresh random 12-byte IV per write.
  static Future<String> encrypt(
    String plaintext,
    String roomCode,
    String password,
  ) async {
    final iv = _randomIv();
    return encryptWithIv(plaintext, roomCode, password, iv);
  }

  /// Test-only entry point so the fixed-IV vector from the spec is reproducible.
  static Future<String> encryptWithIv(
    String plaintext,
    String roomCode,
    String password,
    List<int> iv,
  ) async {
    if (iv.length != ivLength) {
      throw FolioCryptoException('Invalid GCM IV length');
    }
    final key = SecretKey(await deriveKey(roomCode, password));
    final box = await _aesGcm.encrypt(
      utf8.encode(plaintext),
      secretKey: key,
      nonce: iv,
    );
    final cipherWithTag = Uint8List(box.cipherText.length + box.mac.bytes.length)
      ..setRange(0, box.cipherText.length, box.cipherText)
      ..setRange(box.cipherText.length, box.cipherText.length + box.mac.bytes.length, box.mac.bytes);
    return '$envelopePrefix${base64Encode(iv)}:${base64Encode(cipherWithTag)}';
  }

  /// Decrypts and verifies the GCM tag. Throws [FolioCryptoException] on failure.
  static Future<String> decrypt(
    String envelope,
    String roomCode,
    String password,
  ) async {
    if (!envelope.startsWith(envelopePrefix)) {
      throw FolioCryptoException('Unsupported payload version');
    }
    final parts = envelope.substring(envelopePrefix.length).split(':');
    if (parts.length != 2) {
      throw FolioCryptoException('Malformed encrypted payload');
    }
    final Uint8List iv;
    final Uint8List cipherWithTag;
    try {
      iv = base64Decode(parts[0]);
      cipherWithTag = base64Decode(parts[1]);
    } catch (_) {
      throw FolioCryptoException('Malformed encrypted payload');
    }
    if (iv.length != ivLength) {
      throw FolioCryptoException('Invalid GCM IV length');
    }
    if (cipherWithTag.length <= 16) {
      throw FolioCryptoException('Malformed encrypted payload');
    }
    final cipherText = cipherWithTag.sublist(0, cipherWithTag.length - 16);
    final tag = cipherWithTag.sublist(cipherWithTag.length - 16);
    final key = SecretKey(await deriveKey(roomCode, password));
    try {
      final clear = await _aesGcm.decrypt(
        SecretBox(cipherText, nonce: iv, mac: Mac(tag)),
        secretKey: key,
      );
      return utf8.decode(clear);
    } catch (_) {
      throw FolioCryptoException(
        'Unable to decrypt payload — wrong room password or corrupted data.',
      );
    }
  }

  static final Random _secureRandom = Random.secure();

  static Uint8List _randomIv() {
    final iv = Uint8List(ivLength);
    for (var i = 0; i < ivLength; i++) {
      iv[i] = _secureRandom.nextInt(256);
    }
    return iv;
  }

  // ---------------------------------------------------------------- payloads

  /// Exact live payload shape required by the backend contract.
  static String encodeLivePayload(LiveTelemetryPayload p) {
    final buffer = StringBuffer()
      ..write('{')
      ..write('"packageName":${_jsonString(_cap(p.packageName, maxPackageChars))},')
      ..write('"appLabel":${_jsonString(_cap(p.appLabel, maxLabelChars))},')
      ..write('"appOpenedAtMs":${_clampInt(p.appOpenedAtMs)},')
      ..write('"isScreenLocked":${p.isScreenLocked},')
      ..write('"isInCall":${p.isInCall},')
      ..write('"syncPaused":${p.syncPaused},')
      ..write('"hasUsagePermission":${p.hasUsagePermission},')
      ..write('"batteryPercent":${p.batteryPercent.clamp(-1, 100)},')
      ..write('"isCharging":${p.isCharging},')
      ..write('"screenTime24hMs":${_clampInt(p.screenTime24hMs)},')
      ..write('"updatedAtMs":${_clampInt(p.updatedAtMs)},')
      ..write('"appVersionCode":${p.appVersionCode < 0 ? 0 : p.appVersionCode},')
      ..write('"engineHeartbeatAtMs":${_clampInt(p.engineHeartbeatAtMs)},')
      ..write('"keepAliveTickAtMs":${_clampInt(p.keepAliveTickAtMs)},')
      ..write('"serviceRestartCount":${p.serviceRestartCount < 0 ? 0 : p.serviceRestartCount},')
      ..write('"liveModeOn":${p.liveModeOn}')
      ..write('}');
    return buffer.toString();
  }

  static LiveTelemetryPayload decodeLivePayload(String json) {
    final map = _parseFlatObject(json);
    int asInt(String key, int fallback) => int.tryParse(map[key] ?? '') ?? fallback;
    bool asBool(String key, bool fallback) => map[key] == 'true';
    return LiveTelemetryPayload(
      packageName: _cap(map['packageName'] ?? '', maxPackageChars),
      appLabel: _cap(map['appLabel'] ?? '', maxLabelChars),
      appOpenedAtMs: asInt('appOpenedAtMs', 0).clamp(0, 1 << 62),
      isScreenLocked: asBool('isScreenLocked', false),
      isInCall: asBool('isInCall', false),
      syncPaused: asBool('syncPaused', false),
      hasUsagePermission: asBool('hasUsagePermission', true),
      batteryPercent: asInt('batteryPercent', -1).clamp(-1, 100),
      isCharging: asBool('isCharging', false),
      screenTime24hMs: asInt('screenTime24hMs', 0).clamp(0, 1 << 62),
      updatedAtMs: asInt('updatedAtMs', 0).clamp(0, 1 << 62),
      appVersionCode: asInt('appVersionCode', 0).clamp(0, 100000),
      engineHeartbeatAtMs: asInt('engineHeartbeatAtMs', 0).clamp(0, 1 << 62),
      keepAliveTickAtMs: asInt('keepAliveTickAtMs', 0).clamp(0, 1 << 62),
      serviceRestartCount: asInt('serviceRestartCount', 0).clamp(0, 100000),
      liveModeOn: asBool('liveModeOn', false),
    );
  }

  /// Encodes the usage history with the 21,500 byte guard.
  ///
  /// Entry limits are tried in order [30, 20, 12, 6, 3, 1]; the first candidate
  /// that fits is used, and 1 entry is the guaranteed fallback.
  static const List<int> usageEntryBudget = <int>[30, 20, 12, 6, 3, 1];

  static String encodeUsageHistory({
    required List<RecentAppUsage> entries,
    required int updatedAtMs,
    required int screenTime24hMs,
    List<RecentAppUsage> apps24h = const <RecentAppUsage>[],
  }) {
    final safeUpdated = updatedAtMs < 0 ? 0 : updatedAtMs;
    final safeScreen = screenTime24hMs < 0 ? 0 : screenTime24hMs;
    for (final limit in usageEntryBudget) {
      final candidate = _buildUsageJson(
        entries: entries.take(limit).toList(growable: false),
        updatedAtMs: safeUpdated,
        screenTime24hMs: safeScreen,
        apps24h: apps24h.take(limit).toList(growable: false),
      );
      if (utf8.encode(candidate).length <= maxUsageJsonBytes) {
        return candidate;
      }
    }
    return _buildUsageJson(
      entries: entries.take(1).toList(growable: false),
      updatedAtMs: safeUpdated,
      screenTime24hMs: safeScreen,
      apps24h: apps24h.take(1).toList(growable: false),
    );
  }

  static String _buildUsageJson({
    required List<RecentAppUsage> entries,
    required int updatedAtMs,
    required int screenTime24hMs,
    required List<RecentAppUsage> apps24h,
  }) {
    final buffer = StringBuffer()
      ..write('{')
      ..write('"updatedAtMs":$updatedAtMs,')
      ..write('"screenTime24hMs":$screenTime24hMs,')
      ..write('"recentApps":');
    _writeAppArray(buffer, entries);
    buffer.write(',"apps24h":');
    _writeAppArray(buffer, apps24h);
    buffer.write('}');
    return buffer.toString();
  }

  static void _writeAppArray(StringBuffer buffer, List<RecentAppUsage> entries) {
    buffer.write('[');
    for (var i = 0; i < entries.length; i++) {
      final e = entries[i];
      if (i > 0) buffer.write(',');
      buffer
        ..write('{')
        ..write('"packageName":${_jsonString(_cap(e.packageName, maxPackageChars))},')
        ..write('"appLabel":${_jsonString(_cap(e.appLabel, maxLabelChars))},')
        ..write('"totalDurationMs":${_clampInt(e.totalDurationMs)},')
        ..write('"lastUsedAtMs":${_clampInt(e.lastUsedAtMs)},')
        ..write('"sessionCount":${e.sessionCount < 1 ? 1 : e.sessionCount}')
        ..write('}');
    }
    buffer.write(']');
  }

  static UsageHistoryPayload decodeUsageHistory(String json) {
    final updatedAtMs =
        int.tryParse(RegExp(r'"updatedAtMs"\s*:\s*(-?\d+)').firstMatch(json)?.group(1) ?? '') ?? 0;
    final screenMatch = RegExp(r'"screenTime24hMs"\s*:\s*(-?\d+)').firstMatch(json);
    final parsedScreen = int.tryParse(screenMatch?.group(1) ?? '');
    final recent = _parseAppArray(_extractArrayBody(json, 'recentApps'))
        .sortedByLastUsedDescending();
    final apps24h = _parseAppArray(_extractArrayBody(json, 'apps24h'))
        .sortedByDurationDescending();
    return UsageHistoryPayload(
      updatedAtMs: updatedAtMs < 0 ? 0 : updatedAtMs,
      screenTime24hMs: parsedScreen ??
          recent.fold<int>(0, (sum, e) => sum + (e.totalDurationMs < 0 ? 0 : e.totalDurationMs)),
      recentApps: recent,
      apps24h: apps24h,
    );
  }

  static List<RecentAppUsage> _parseAppArray(String? body) {
    if (body == null || body.trim().isEmpty) return const <RecentAppUsage>[];
    final result = <RecentAppUsage>[];
    for (final object in _splitTopLevelObjects(body)) {
      final map = _parseFlatObject(object);
      final pkg = map['packageName'];
      if (pkg == null) continue;
      result.add(RecentAppUsage(
        packageName: _cap(pkg, maxPackageChars),
        appLabel: _cap((map['appLabel'] ?? '').isEmpty ? pkg : map['appLabel']!, maxLabelChars),
        totalDurationMs: (int.tryParse(map['totalDurationMs'] ?? '') ?? 0).clamp(0, 1 << 62),
        lastUsedAtMs: (int.tryParse(map['lastUsedAtMs'] ?? '') ?? 0).clamp(0, 1 << 62),
        sessionCount: (int.tryParse(map['sessionCount'] ?? '') ?? 1).clamp(1, 1 << 30),
      ));
    }
    return result;
  }

  // ------------------------------------------------------------ tiny helpers

  static String _cap(String value, int maxChars) {
    final runes = value.runes.toList(growable: false);
    if (runes.length <= maxChars) return value;
    return String.fromCharCodes(runes.take(maxChars));
  }

  static int _clampInt(int value) => value < 0 ? 0 : value;

  static String _jsonString(String value) {
    final buffer = StringBuffer('"');
    for (final rune in value.runes) {
      switch (rune) {
        case 0x5C:
          buffer.write(r'\\');
        case 0x22:
          buffer.write(r'\"');
        case 0x08:
          buffer.write(r'\b');
        case 0x0C:
          buffer.write(r'\f');
        case 0x0A:
          buffer.write(r'\n');
        case 0x0D:
          buffer.write(r'\r');
        case 0x09:
          buffer.write(r'\t');
        default:
          if (rune < 0x20) {
            buffer.write('\\u${rune.toRadixString(16).padLeft(4, '0')}');
          } else {
            buffer.writeCharCode(rune);
          }
      }
    }
    buffer.write('"');
    return buffer.toString();
  }

  /// Tolerant flat-object parser: handles key reordering, whitespace and the
  /// exact encoder output above (also the legacy Kotlin encoder).
  static Map<String, String> _parseFlatObject(String json) {
    final map = <String, String>{};
    var i = 0;
    final n = json.length;
    while (i < n) {
      if (json[i] != '"') {
        i++;
        continue;
      }
      final (key, afterKey) = _readString(json, i);
      i = afterKey;
      while (i < n && json[i] != ':') {
        i++;
      }
      i++;
      while (i < n && _isWhitespace(json[i])) {
        i++;
      }
      if (i >= n) break;
      if (json[i] == '"') {
        final (value, afterVal) = _readString(json, i);
        map[key] = value;
        i = afterVal;
      } else {
        final start = i;
        var depth = 0;
        while (i < n) {
          final c = json[i];
          if (c == '{' || c == '[') depth++;
          if (c == '}' || c == ']') {
            if (depth == 0) break;
            depth--;
          }
          if (depth == 0 && (c == ',')) break;
          i++;
        }
        map[key] = json.substring(start, i).trim();
      }
    }
    return map;
  }

  static (String, int) _readString(String src, int startQuote) {
    final buffer = StringBuffer();
    var i = startQuote + 1;
    while (i < src.length) {
      final c = src[i];
      if (c == r'\' && i + 1 < src.length) {
        final next = src[i + 1];
        switch (next) {
          case 'n':
            buffer.write('\n');
          case 'r':
            buffer.write('\r');
          case 't':
            buffer.write('\t');
          case 'b':
            buffer.write('\b');
          case 'f':
            buffer.write('\f');
          case 'u':
            if (i + 5 < src.length) {
              final hex = src.substring(i + 2, i + 6);
              final code = int.tryParse(hex, radix: 16);
              if (code != null) buffer.writeCharCode(code);
              i += 4;
            }
          default:
            buffer.write(next);
        }
        i += 2;
      } else if (c == '"') {
        return (buffer.toString(), i + 1);
      } else {
        buffer.write(c);
        i++;
      }
    }
    return (buffer.toString(), src.length);
  }

  static String? _extractArrayBody(String json, String field) {
    final match = RegExp('"$field"\\s*:\\s*\\[').firstMatch(json);
    if (match == null) return null;
    final open = match.end - 1;
    var depth = 0;
    var inQuotes = false;
    var escaped = false;
    for (var i = open; i < json.length; i++) {
      final c = json[i];
      if (escaped) {
        escaped = false;
        continue;
      }
      if (c == r'\' && inQuotes) {
        escaped = true;
        continue;
      }
      if (c == '"') {
        inQuotes = !inQuotes;
        continue;
      }
      if (inQuotes) continue;
      if (c == '[') {
        depth++;
      } else if (c == ']') {
        depth--;
        if (depth == 0) return json.substring(open + 1, i);
      }
    }
    return null;
  }

  static List<String> _splitTopLevelObjects(String body) {
    final result = <String>[];
    var depth = 0;
    var inQuotes = false;
    var escaped = false;
    var start = -1;
    for (var i = 0; i < body.length; i++) {
      final c = body[i];
      if (escaped) {
        escaped = false;
        continue;
      }
      if (c == r'\' && inQuotes) {
        escaped = true;
        continue;
      }
      if (c == '"') {
        inQuotes = !inQuotes;
        continue;
      }
      if (inQuotes) continue;
      if (c == '{') {
        if (depth == 0) start = i;
        depth++;
      } else if (c == '}') {
        depth--;
        if (depth == 0 && start >= 0) {
          result.add(body.substring(start, i + 1));
          start = -1;
        }
      }
    }
    return result;
  }

  static bool _isWhitespace(String ch) => ch == ' ' || ch == '\n' || ch == '\r' || ch == '\t';
}

extension _UsageSort on List<RecentAppUsage> {
  List<RecentAppUsage> sortedByLastUsedDescending() {
    final copy = List<RecentAppUsage>.from(this);
    copy.sort((a, b) => b.lastUsedAtMs.compareTo(a.lastUsedAtMs));
    return copy;
  }

  List<RecentAppUsage> sortedByDurationDescending() {
    final copy = List<RecentAppUsage>.from(this);
    copy.sort((a, b) => b.totalDurationMs.compareTo(a.totalDurationMs));
    return copy;
  }
}
