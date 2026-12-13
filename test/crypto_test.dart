import 'dart:convert';


import 'package:flutter_test/flutter_test.dart';
import 'package:pixora/core/crypto/folio_crypto.dart';
import 'package:pixora/core/models/telemetry.dart';

const roomCode = '4829103847';
const password = 'pixora-test-123';
const expectedPassHash = '9cbb3871432c650b681dab0edb2f0a28497a3b41e34c5ec3e5ab965a4fc7fb97';
const expectedKeyHex = '26b869f2ee944fa120052ebbd9211a5eafc57b712bfb87ec49e279e6843f0a64';
const expectedKeyB64 = 'Jrhp8u6UT6EgBS672SEaXq/Fe3Er+4fsSeJ55oQ/CmQ=';
const expectedIvB64 = 'AAECAwQFBgcICQoL';
const plaintext =
    '{"packageName":"com.whatsapp","appLabel":"WhatsApp","appOpenedAtMs":1700000000000,"isScreenLocked":false,"isInCall":false,"syncPaused":false,"hasUsagePermission":true,"batteryPercent":78,"isCharging":true,"screenTime24hMs":11700000,"updatedAtMs":1700000018000}';
const expectedCipherB64 =
    'ZtL4vAaMU/dOKOyz+fdFqTtscEZ9vb5/rWnS5kY1Q5xhR2QHanavWADbPqIn0MD6emnEs4YngHZW4i6SfGYd9G59LzjtPshBIresIAxhJnRSzwDgdEOns9eaINZ7tTsIVVHJYJP49ZqIX5c0lTXjS6E7wPIB9kJ8Z8j/fnULe3kRpantnWtYBxKiUXGS9e5ciACWDiYpJiqQWMYra5RQTEEduYyDhEH1zoSAIhyjDHb/gNJSi5aomZ9Ye3EQgaQBLW0YY/ma1YrafUcGfBNsbU4DGXS8VO/voEZJVFRInGXIOb+Tt2xhPMsXNhP1rYp8+tEGbYSFnHTw7MdxEnCZ1gKNJLs9u22gJtH48szv973U64KK';

String toHex(List<int> bytes) =>
    bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();

void main() {
  group('crypto vectors (spec 7.2)', () {
    test('passHash matches', () {
      expect(FolioCrypto.derivePassHash(roomCode, password), expectedPassHash);
    });

    test('PBKDF2 key matches (hex + base64)', () async {
      final key = await FolioCrypto.deriveKey(roomCode, password, useCache: false);
      expect(toHex(key), expectedKeyHex);
      expect(base64Encode(key), expectedKeyB64);
    });

    test('AES-GCM fixed IV vector encrypts byte-identically', () async {
      final envelope = await FolioCrypto.encryptWithIv(
        plaintext,
        roomCode,
        password,
        base64Decode(expectedIvB64),
      );
      final parts = envelope.split(':');
      expect(parts.length, 3);
      expect(parts[0], 'v1');
      expect(parts[1], expectedIvB64);
      expect(parts[2], expectedCipherB64);
    });

    test('round trip decrypts', () async {
      final envelope = await FolioCrypto.encrypt(plaintext, roomCode, password);
      expect(await FolioCrypto.decrypt(envelope, roomCode, password), plaintext);
    });

    test('wrong password throws', () async {
      final envelope = await FolioCrypto.encrypt(plaintext, roomCode, password);
      expect(
        () => FolioCrypto.decrypt(envelope, roomCode, 'wrong-password'),
        throwsA(isA<FolioCryptoException>()),
      );
    });

    test('tampered ciphertext throws', () async {
      final envelope = await FolioCrypto.encrypt(plaintext, roomCode, password);
      final parts = envelope.split(':');
      final bytes = base64Decode(parts[2]);
      bytes[3] = bytes[3] ^ 0xFF;
      final tampered = 'v1:${parts[1]}:${base64Encode(bytes)}';
      expect(
        () => FolioCrypto.decrypt(tampered, roomCode, password),
        throwsA(isA<FolioCryptoException>()),
      );
    });
  });

  group('payload payload encode/decode', () {
    test('live payload round trips with key reordering tolerance', () {
      const payload = LiveTelemetryPayload(
        packageName: 'com.whatsapp',
        appLabel: 'WhatsApp',
        appOpenedAtMs: 1700000000000,
        batteryPercent: 78,
        isCharging: true,
        screenTime24hMs: 11700000,
        updatedAtMs: 1700000018000,
      );
      final encoded = FolioCrypto.encodeLivePayload(payload);
      final decoded = FolioCrypto.decodeLivePayload(encoded);
      expect(decoded.packageName, payload.packageName);
      expect(decoded.appOpenedAtMs, payload.appOpenedAtMs);
      expect(decoded.batteryPercent, 78);
      expect(decoded.isCharging, isTrue);
      expect(decoded.screenTime24hMs, 11700000);

      final reordered =
          '{ "updatedAtMs" : 1700000018000, "packageName":"com.whatsapp", "appLabel":"WhatsApp", "appOpenedAtMs":1700000000000, "screenTime24hMs":11700000, "batteryPercent":78, "isCharging":true, "isLocked":false, "isScreenLocked":false, "isInCall":false, "syncPaused":false, "hasUsagePermission":true }';
      final decoded2 = FolioCrypto.decodeLivePayload(reordered);
      expect(decoded2.packageName, 'com.whatsapp');
      expect(decoded2.batteryPercent, 78);
    });

    test('live payload carries the engine health fields', () {
      const payload = LiveTelemetryPayload(
        packageName: 'com.whatsapp',
        appVersionCode: 7,
        engineHeartbeatAtMs: 1700000010000,
        keepAliveTickAtMs: 1700000005000,
        serviceRestartCount: 3,
        liveModeOn: true,
      );
      final decoded = FolioCrypto.decodeLivePayload(
        FolioCrypto.encodeLivePayload(payload),
      );
      expect(decoded.appVersionCode, 7);
      expect(decoded.engineHeartbeatAtMs, 1700000010000);
      expect(decoded.keepAliveTickAtMs, 1700000005000);
      expect(decoded.serviceRestartCount, 3);
      expect(decoded.liveModeOn, isTrue);
    });

    test('live payload clamps out of range values', () {
      final payload = LiveTelemetryPayload(
        packageName: 'x' * 200,
        appLabel: 'y' * 100,
        batteryPercent: 250,
        appOpenedAtMs: -5,
      );
      final encoded = FolioCrypto.encodeLivePayload(payload);
      expect(encoded.contains('"batteryPercent":100'), isTrue);
      expect(encoded.contains('"appOpenedAtMs":0'), isTrue);
      final decoded = FolioCrypto.decodeLivePayload(encoded);
      expect(decoded.packageName.length, 160);
      expect(decoded.appLabel.length, 80);
    });

    test('usage payload stays under the 21500 byte cap with 30 huge entries', () {
      final entries = List<RecentAppUsage>.generate(
        30,
        (i) => RecentAppUsage(
          packageName: 'com.example.verylongpackagename.number.$i${'p' * 60}',
          appLabel: 'Extremely long application label $i ${'L' * 60}',
          totalDurationMs: 900000 + i,
          lastUsedAtMs: 1700000000000 + i,
          sessionCount: 3,
        ),
      );
      final encoded = FolioCrypto.encodeUsageHistory(
        entries: entries,
        updatedAtMs: 1700000000000,
        screenTime24hMs: 123456789,
        apps24h: entries,
      );
      expect(utf8.encode(encoded).length, lessThanOrEqualTo(21500));
      final decoded = FolioCrypto.decodeUsageHistory(encoded);
      expect(decoded.recentApps.length, greaterThan(0));
      expect(decoded.recentApps.length, lessThanOrEqualTo(30));
      expect(decoded.screenTime24hMs, 123456789);
    });

    test('usage payload keeps 30 entries when they are small', () {
      final entries = List<RecentAppUsage>.generate(
        30,
        (i) => RecentAppUsage(
          packageName: 'app.$i',
          appLabel: 'App $i',
          totalDurationMs: 1000 * i,
          lastUsedAtMs: 1700000000000 + i,
        ),
      );
      final encoded = FolioCrypto.encodeUsageHistory(
        entries: entries,
        updatedAtMs: 1700000000000,
        screenTime24hMs: 1000,
        apps24h: entries,
      );
      final decoded = FolioCrypto.decodeUsageHistory(encoded);
      expect(decoded.recentApps.length, 30);
      expect(decoded.apps24h.length, 30);
    });

    test('envelope sizes satisfy the Firestore rules bounds', () async {
      final live = await FolioCrypto.encrypt(
        FolioCrypto.encodeLivePayload(const LiveTelemetryPayload(packageName: 'com.a', appLabel: 'A')),
        roomCode,
        password,
      );
      expect(live.length, greaterThanOrEqualTo(20));
      expect(live.length, lessThanOrEqualTo(16384));
    });
  });
}
