import 'package:flutter_test/flutter_test.dart';
import 'package:pixora/core/models/telemetry.dart';
import 'package:pixora/features/focus/partner_health.dart';

void main() {
  final now = DateTime.utc(2026, 1, 1, 12);

  LiveTelemetryPayload payload({
    int versionCode = 7,
    bool liveMode = true,
  }) {
    return LiveTelemetryPayload(
      packageName: 'com.whatsapp',
      appLabel: 'WhatsApp',
      appVersionCode: versionCode,
      liveModeOn: liveMode,
      serviceRestartCount: 2,
      keepAliveTickAtMs: now.subtract(const Duration(minutes: 1)).millisecondsSinceEpoch,
    );
  }

  test('a fresh partner is healthy', () {
    final health = assessPartner(
      live: payload(),
      updatedAt: now.subtract(const Duration(seconds: 10)),
      syncEnabledForPartner: true,
      minSupportedVersionCode: 7,
      now: now,
    );
    expect(health.isStale, isFalse);
    expect(health.reason, PartnerStaleReason.none);
    expect(health.buildCode, 7);
  });

  test('a paused partner is reported as paused, not broken', () {
    final health = assessPartner(
      live: payload(),
      updatedAt: now.subtract(const Duration(minutes: 28)),
      syncEnabledForPartner: false,
      minSupportedVersionCode: 7,
      now: now,
    );
    expect(health.isStale, isTrue);
    expect(health.reason, PartnerStaleReason.pausedByViewer);
  });

  test('an outdated partner build is named', () {
    final health = assessPartner(
      live: payload(versionCode: 6),
      updatedAt: now.subtract(const Duration(minutes: 28)),
      syncEnabledForPartner: true,
      minSupportedVersionCode: 7,
      now: now,
    );
    expect(health.reason, PartnerStaleReason.outdatedBuild);
    expect(health.message.contains('6'), isTrue);
  });

  test('continuous mode off is named', () {
    final health = assessPartner(
      live: payload(liveMode: false),
      updatedAt: now.subtract(const Duration(minutes: 28)),
      syncEnabledForPartner: true,
      minSupportedVersionCode: 7,
      now: now,
    );
    expect(health.reason, PartnerStaleReason.continuousModeOff);
  });

  test('a silent engine on a current build is the fallback reason', () {
    final health = assessPartner(
      live: payload(),
      updatedAt: now.subtract(const Duration(minutes: 28)),
      syncEnabledForPartner: true,
      minSupportedVersionCode: 7,
      now: now,
    );
    expect(health.reason, PartnerStaleReason.engineSilent);
    expect(health.lastSeenAgeMs, 28 * 60 * 1000);
  });

  test('a partner on a build without engine health falls back to a generic hint', () {
    final health = assessPartner(
      live: const LiveTelemetryPayload(packageName: 'com.x'),
      updatedAt: now.subtract(const Duration(hours: 3)),
      syncEnabledForPartner: true,
      minSupportedVersionCode: 7,
      now: now,
    );
    expect(health.reason, PartnerStaleReason.engineSilent);
    expect(health.buildCode, 0);
    expect(health.hasKnownBuild, isFalse);
  });

  test('no payload at all is not stale', () {
    final health = assessPartner(
      live: null,
      updatedAt: null,
      syncEnabledForPartner: true,
      minSupportedVersionCode: 7,
      now: now,
    );
    expect(health.isStale, isFalse);
    expect(health.reason, PartnerStaleReason.none);
  });
}
