import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../core/models/telemetry.dart';

/// Dart wrapper around the native Kotlin Focus Room sync engine.
///
/// The engine (FocusSyncService) is deliberately native: a Flutter isolate can
/// be killed with the app, a foreground service cannot. Channels:
///   * MethodChannel com.pixora/sync        → start / stop / setSyncEnabled / status / settings
///   * EventChannel  com.pixora/sync/status → live service snapshot stream
class SyncService {
  SyncService({MethodChannel? methodChannel, EventChannel? eventChannel})
    : _method = methodChannel ?? const MethodChannel(methodChannelName),
      _events = eventChannel ?? const EventChannel(eventChannelName);

  static const String methodChannelName = 'com.pixora/sync';
  static const String eventChannelName = 'com.pixora/sync/status';

  final MethodChannel _method;
  final EventChannel _events;

  Stream<SyncStatus>? _statusStream;

  /// Only Android hosts the native engine. Web previews report a stub status.
  bool get isPlatformSupported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  /// Starts the service. [consent] must be true (the gate guarantees it).
  Future<bool> start({
    required String roomCode,
    required String password,
    required String uid,
    bool syncEnabled = true,
    bool consent = true,
  }) async {
    if (!isPlatformSupported) return false;
    try {
      final result = await _method
          .invokeMethod<bool>('start', <String, Object?>{
            'roomCode': roomCode,
            'password': password,
            'uid': uid,
            'syncEnabled': syncEnabled,
            'consent': consent,
          });
      return result ?? false;
    } on PlatformException {
      return false;
    }
  }

  /// Asks the native engine to resume from its own persisted session.
  /// Idempotent; safe to call while the device is locked (the engine handles
  /// the locked state itself).
  Future<bool> recover() async {
    if (!isPlatformSupported) return false;
    try {
      final result = await _method.invokeMethod<bool>('recover');
      return result ?? false;
    } on PlatformException {
      return false;
    }
  }

  /// Stops the service and never leaves a local session behind.
  Future<bool> stop() async {
    if (!isPlatformSupported) return false;
    try {
      final result = await _method.invokeMethod<bool>('stop');
      return result ?? false;
    } on PlatformException {
      return false;
    }
  }

  Future<bool> setSyncEnabled(bool enabled) async {
    if (!isPlatformSupported) return false;
    try {
      final result = await _method.invokeMethod<bool>(
        'setSyncEnabled',
        <String, Object?>{'enabled': enabled},
      );
      return result ?? false;
    } on PlatformException {
      return false;
    }
  }

  Future<SyncStatus> getStatus() async {
    if (!isPlatformSupported) return SyncStatus.idle;
    try {
      final map = await _method.invokeMethod<Object?>('getStatus');
      return SyncStatus.fromMap(map);
    } on PlatformException {
      return SyncStatus.idle;
    }
  }

  Future<void> openUsageAccessSettings() =>
      _invokeVoid('openUsageAccessSettings');

  Future<void> openBatteryOptimizationSettings() =>
      _invokeVoid('openBatteryOptimizationSettings');

  Future<void> openNotificationSettings() =>
      _invokeVoid('openNotificationSettings');

  Future<bool> setPresencePingEnabled(bool enabled) async {
    if (!isPlatformSupported) return false;
    try {
      return await _method.invokeMethod<bool>(
            'setPresencePingEnabled',
            <String, Object?>{'enabled': enabled},
          ) ??
          false;
    } on PlatformException {
      return false;
    }
  }

  Future<bool> requestNotificationPermission() async {
    if (!isPlatformSupported) return true;
    try {
      return await _method.invokeMethod<bool>(
            'requestNotificationPermission',
          ) ??
          false;
    } on PlatformException {
      return false;
    }
  }

  Future<bool> hasUsageAccess() async {
    if (!isPlatformSupported) return false;
    try {
      return await _method.invokeMethod<bool>('hasUsageAccess') ?? false;
    } on PlatformException {
      return false;
    }
  }

  Future<bool> isBatteryOptimizationIgnored() async {
    if (!isPlatformSupported) return false;
    try {
      return await _method.invokeMethod<bool>('isBatteryOptimizationIgnored') ??
          false;
    } on PlatformException {
      return false;
    }
  }

  /// Turns continuous mode on/off. In continuous mode the native engine keeps
  /// a wake lock for the whole session and keeps publishing while the screen
  /// is off, so the sync survives days instead of hours.
  Future<bool> setLiveMode(bool enabled) async {
    if (!isPlatformSupported) return false;
    try {
      return await _method.invokeMethod<bool>(
            'setLiveMode',
            <String, Object?>{'enabled': enabled},
          ) ??
          false;
    } on PlatformException {
      return false;
    }
  }

  /// One-tap request for the "ignore battery optimizations" exemption, which
  /// is the difference between a few hours of sync and a few days of it.
  Future<bool> requestBatteryOptimizationExemption() async {
    if (!isPlatformSupported) return false;
    try {
      return await _method.invokeMethod<bool>(
            'requestBatteryOptimizationExemption',
          ) ??
          false;
    } on PlatformException {
      return false;
    }
  }

  Future<bool> canScheduleExactAlarms() async {
    if (!isPlatformSupported) return false;
    try {
      return await _method.invokeMethod<bool>('canScheduleExactAlarms') ?? false;
    } on PlatformException {
      return false;
    }
  }

  Future<void> openExactAlarmSettings() => _invokeVoid('openExactAlarmSettings');

  Future<void> openAutoStartSettings() => _invokeVoid('openAutoStartSettings');

  Future<void> openAppDetailsSettings() => _invokeVoid('openAppDetails');

  /// Arms the four daily wake-ups (00:00 / 06:00 / 12:00 / 18:00).
  ///
  /// They revive the engine when an OEM battery manager froze it for hours.
  /// The native side schedules them as system alarms, so they survive the app
  /// being killed and are re-armed after a reboot.
  Future<bool> setDailyWakeups(bool enabled) async {
    if (!isPlatformSupported) return false;
    try {
      return await _method.invokeMethod<bool>(
            'setDailyWakeups',
            <String, Object?>{'enabled': enabled},
          ) ??
          false;
    } on PlatformException {
      return false;
    }
  }

  /// Publishes the current state right now, without waiting for the cadence.
  ///
  /// This is the "I'm awake" button: the engine starts publishing again the
  /// moment it is pressed, so the partner's card turns live immediately.
  Future<bool> publishNow() async {
    if (!isPlatformSupported) return false;
    try {
      return await _method.invokeMethod<bool>('publishNow') ?? false;
    } on PlatformException {
      return false;
    }
  }

  /// Re-arms the out-of-process keep-alive alarm immediately.
  Future<bool> keepAliveNow() async {
    if (!isPlatformSupported) return false;
    try {
      return await _method.invokeMethod<bool>('keepAliveNow') ?? false;
    } on PlatformException {
      return false;
    }
  }

  Future<void> _invokeVoid(String method) async {
    if (!isPlatformSupported) return;
    try {
      await _method.invokeMethod<void>(method);
    } on PlatformException {
      // Settings intents can fail on heavily modified OEM ROMs; the UI already
      // tells the user the manual path, so we never surface a crash here.
    }
  }

  /// Live status stream. Falls back to a single idle snapshot where the native
  /// engine is unavailable (web).
  Stream<SyncStatus> watchStatus() {
    if (!isPlatformSupported) {
      return Stream<SyncStatus>.value(SyncStatus.idle);
    }
    return _statusStream ??= Stream<SyncStatus>.multi((controller) {
      Future<void> refresh() async {
        final snapshot = await getStatus();
        if (!controller.isClosed) controller.add(snapshot);
      }

      final observer = _ResumeStatusObserver(refresh);
      WidgetsBinding.instance.addObserver(observer);
      final subscription = _events.receiveBroadcastStream().listen(
        (event) {
          if (!controller.isClosed) controller.add(SyncStatus.fromMap(event));
        },
        onError: (Object error) {
          if (kDebugMode) debugPrint('Sync status stream error: $error');
        },
      );
      controller.onCancel = () async {
        WidgetsBinding.instance.removeObserver(observer);
        await subscription.cancel();
      };
      refresh();
    }).asBroadcastStream();
  }
}

/// EventChannel supplies pushes while attached; this closes the lifecycle gap
/// by re-reading the authoritative native snapshot whenever Flutter resumes.
class _ResumeStatusObserver with WidgetsBindingObserver {
  _ResumeStatusObserver(this.onResume);

  final VoidCallback onResume;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) onResume();
  }
}
