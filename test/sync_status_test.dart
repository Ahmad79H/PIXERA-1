import 'package:flutter_test/flutter_test.dart';
import 'package:pixora/core/models/telemetry.dart';

void main() {
  group('SyncStatus', () {
    test('fromMap parses online, lock and heartbeat fields', () {
      final status = SyncStatus.fromMap(<String, Object?>{
        'isServiceRunning': true,
        'isOnline': false,
        'isScreenLocked': true,
        'isInCall': false,
        'isSyncEnabled': true,
        'lastSyncedAtMs': 1234,
        'lastLocalUpdateAtMs': 5678,
        'hasUsagePermission': false,
        'presencePingEnabled': true,
        'lastPresenceAtMs': 9876,
        'isBatteryOptimizationIgnored': true,
        'areNotificationsEnabled': false,
        'manufacturer': 'samsung',
      });

      expect(status.isServiceRunning, isTrue);
      expect(status.isOnline, isFalse);
      expect(status.isScreenLocked, isTrue);
      expect(status.lastSyncedAtMs, 1234);
      expect(status.lastLocalUpdateAtMs, 5678);
      expect(status.hasUsagePermission, isFalse);
      expect(status.presencePingEnabled, isTrue);
      expect(status.lastPresenceAtMs, 9876);
      expect(status.isBatteryOptimizationIgnored, isTrue);
      expect(status.areNotificationsEnabled, isFalse);
      expect(status.manufacturer, 'samsung');
    });

    test('missing isOnline defaults to true for older native snapshots', () {
      final status = SyncStatus.fromMap(<String, Object?>{
        'isServiceRunning': true,
      });
      expect(status.isOnline, isTrue);
    });

    test(
      'stateLabel prioritizes stopped, offline, call, locked, paused, live',
      () {
        expect(SyncStatus.idle.stateLabel, 'Stopped');
        expect(
          const SyncStatus(
            isServiceRunning: true,
            isOnline: false,
            isScreenLocked: true,
          ).stateLabel,
          'Offline',
        );
        expect(
          const SyncStatus(
            isServiceRunning: true,
            isScreenLocked: true,
            isInCall: true,
          ).stateLabel,
          'On Call',
        );
        expect(
          const SyncStatus(
            isServiceRunning: true,
            isScreenLocked: true,
          ).stateLabel,
          'Locked',
        );
        expect(
          const SyncStatus(
            isServiceRunning: true,
            isSyncEnabled: false,
          ).stateLabel,
          'Paused',
        );
        expect(
          const SyncStatus(
            isServiceRunning: true,
            hasUsagePermission: false,
          ).stateLabel,
          'Usage access needed',
        );
        expect(const SyncStatus(isServiceRunning: true).stateLabel, 'Live');
      },
    );

    test('a stopped service is never reported as locked', () {
      expect(const SyncStatus(isScreenLocked: true).stateLabel, 'Stopped');
    });
  });
}
