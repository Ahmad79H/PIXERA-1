/// Wire-compatible telemetry payload models for the Focus Room.
///
/// Field names and clamping rules mirror the backend JSON contract exactly.
library;

class LiveTelemetryPayload {
  const LiveTelemetryPayload({
    this.packageName = '',
    this.appLabel = '',
    this.appOpenedAtMs = 0,
    this.isScreenLocked = false,
    this.isInCall = false,
    this.syncPaused = false,
    this.hasUsagePermission = true,
    this.batteryPercent = -1,
    this.isCharging = false,
    this.screenTime24hMs = 0,
    this.updatedAtMs = 0,
    this.appVersionCode = 0,
    this.engineHeartbeatAtMs = 0,
    this.keepAliveTickAtMs = 0,
    this.serviceRestartCount = 0,
    this.liveModeOn = false,
  });

  final String packageName;
  final String appLabel;
  final int appOpenedAtMs;
  final bool isScreenLocked;
  final bool isInCall;
  final bool syncPaused;
  final bool hasUsagePermission;
  final int batteryPercent;
  final bool isCharging;
  final int screenTime24hMs;
  final int updatedAtMs;

  /// Engine health, added in build 7.
  ///
  /// Lets the partner tell an outdated app from a killed process from a
  /// paused sync instead of showing a bare "Stale" label.
  final int appVersionCode;
  final int engineHeartbeatAtMs;
  final int keepAliveTickAtMs;
  final int serviceRestartCount;
  final bool liveModeOn;

  bool get hasApp => packageName.isNotEmpty;

  LiveTelemetryPayload copyWith({
    String? packageName,
    String? appLabel,
    int? appOpenedAtMs,
    bool? isScreenLocked,
    bool? isInCall,
    bool? syncPaused,
    bool? hasUsagePermission,
    int? batteryPercent,
    bool? isCharging,
    int? screenTime24hMs,
    int? updatedAtMs,
    int? appVersionCode,
    int? engineHeartbeatAtMs,
    int? keepAliveTickAtMs,
    int? serviceRestartCount,
    bool? liveModeOn,
  }) {
    return LiveTelemetryPayload(
      packageName: packageName ?? this.packageName,
      appLabel: appLabel ?? this.appLabel,
      appOpenedAtMs: appOpenedAtMs ?? this.appOpenedAtMs,
      isScreenLocked: isScreenLocked ?? this.isScreenLocked,
      isInCall: isInCall ?? this.isInCall,
      syncPaused: syncPaused ?? this.syncPaused,
      hasUsagePermission: hasUsagePermission ?? this.hasUsagePermission,
      batteryPercent: batteryPercent ?? this.batteryPercent,
      isCharging: isCharging ?? this.isCharging,
      screenTime24hMs: screenTime24hMs ?? this.screenTime24hMs,
      updatedAtMs: updatedAtMs ?? this.updatedAtMs,
      appVersionCode: appVersionCode ?? this.appVersionCode,
      engineHeartbeatAtMs: engineHeartbeatAtMs ?? this.engineHeartbeatAtMs,
      keepAliveTickAtMs: keepAliveTickAtMs ?? this.keepAliveTickAtMs,
      serviceRestartCount: serviceRestartCount ?? this.serviceRestartCount,
      liveModeOn: liveModeOn ?? this.liveModeOn,
    );
  }

  @override
  String toString() =>
      'LiveTelemetryPayload(pkg: $packageName, label: $appLabel, locked: $isScreenLocked, call: $isInCall)';
}

class RecentAppUsage {
  const RecentAppUsage({
    required this.packageName,
    required this.appLabel,
    required this.totalDurationMs,
    required this.lastUsedAtMs,
    this.sessionCount = 1,
  });

  final String packageName;
  final String appLabel;
  final int totalDurationMs;
  final int lastUsedAtMs;
  final int sessionCount;

  RecentAppUsage copyWith({
    String? packageName,
    String? appLabel,
    int? totalDurationMs,
    int? lastUsedAtMs,
    int? sessionCount,
  }) {
    return RecentAppUsage(
      packageName: packageName ?? this.packageName,
      appLabel: appLabel ?? this.appLabel,
      totalDurationMs: totalDurationMs ?? this.totalDurationMs,
      lastUsedAtMs: lastUsedAtMs ?? this.lastUsedAtMs,
      sessionCount: sessionCount ?? this.sessionCount,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is RecentAppUsage &&
      other.packageName == packageName &&
      other.appLabel == appLabel &&
      other.totalDurationMs == totalDurationMs &&
      other.lastUsedAtMs == lastUsedAtMs &&
      other.sessionCount == sessionCount;

  @override
  int get hashCode => Object.hash(
    packageName,
    appLabel,
    totalDurationMs,
    lastUsedAtMs,
    sessionCount,
  );
}

class UsageHistoryPayload {
  const UsageHistoryPayload({
    this.updatedAtMs = 0,
    this.screenTime24hMs = 0,
    this.recentApps = const <RecentAppUsage>[],
    this.apps24h = const <RecentAppUsage>[],
  });

  final int updatedAtMs;
  final int screenTime24hMs;
  final List<RecentAppUsage> recentApps;
  final List<RecentAppUsage> apps24h;

  static const UsageHistoryPayload empty = UsageHistoryPayload();
}

/// Snapshot reported by the native Kotlin sync service through the EventChannel.
class SyncStatus {
  const SyncStatus({
    this.roomCode = '',
    this.isServiceRunning = false,
    this.isScreenLocked = false,
    this.isInCall = false,
    this.isSyncEnabled = true,
    this.currentAppLabel = '',
    this.currentPackage = '',
    this.appOpenedAtMs = 0,
    this.batteryPercent = -1,
    this.isCharging = false,
    this.screenTime24hMs = 0,
    this.lastSyncedAtMs = 0,
    this.lastLocalUpdateAtMs = 0,
    this.isOnline = true,
    this.hasUsagePermission = true,
    this.presencePingEnabled = true,
    this.lastPresenceAtMs = 0,
    this.isBatteryOptimizationIgnored = false,
    this.areNotificationsEnabled = true,
    this.manufacturer = '',
    this.liveMode = true,
    this.canScheduleExactAlarms = false,
    this.isDeviceUnlocked = true,
    this.serviceHeartbeatAtMs = 0,
    this.keepAliveTickAtMs = 0,
    this.serviceRestartCount = 0,
    this.lastStopReason = '',
    this.hasActiveSession = false,
    this.blockedUid,
    this.dailyWakeupEnabled = true,
    this.lastDailyWakeupAtMs = 0,
    this.nextDailyWakeupAtMs = 0,
  });

  /// Room the running native engine is bound to ('' when stopped/unknown).
  final String roomCode;
  final bool isServiceRunning;
  final bool isScreenLocked;
  final bool isInCall;
  final bool isSyncEnabled;
  final String currentAppLabel;
  final String currentPackage;
  final int appOpenedAtMs;
  final int batteryPercent;
  final bool isCharging;
  final int screenTime24hMs;
  final int lastSyncedAtMs;
  final int lastLocalUpdateAtMs;
  final bool isOnline;
  final bool hasUsagePermission;
  final bool presencePingEnabled;
  final int lastPresenceAtMs;
  final bool isBatteryOptimizationIgnored;
  final bool areNotificationsEnabled;
  final String manufacturer;

  /// Continuous mode: the engine keeps the CPU awake and keeps publishing
  /// while the screen is off and the app is swiped away.
  final bool liveMode;

  /// The OS allows exact alarms (needed for a punctual keep-alive ladder).
  final bool canScheduleExactAlarms;

  /// True when the device is unlocked right now.
  final bool isDeviceUnlocked;

  /// Last proof-of-life written by the native engine.
  final int serviceHeartbeatAtMs;

  /// Last time the out-of-process keep-alive alarm fired.
  final int keepAliveTickAtMs;

  /// How many times the engine had to be resurrected after a process death.
  final int serviceRestartCount;

  /// Why the engine stopped the last time.
  final String lastStopReason;

  /// True when a room session is persisted natively.
  final bool hasActiveSession;

  /// The uid the publisher blocked, as decided by the native engine.
  ///
  /// A blocked account must not be able to use the app at all, so the gate
  /// above the shell reads this value.
  final String? blockedUid;

  /// Daily wake-ups (00:00 / 06:00 / 12:00 / 18:00) are armed.
  final bool dailyWakeupEnabled;

  /// When the last daily wake-up fired.
  final int lastDailyWakeupAtMs;

  /// When the next daily wake-up will fire.
  final int nextDailyWakeupAtMs;

  /// Age of the engine heartbeat (null when it never reported in).
  Duration? get heartbeatAge {
    if (serviceHeartbeatAtMs <= 0) return null;
    final age = DateTime.now().millisecondsSinceEpoch - serviceHeartbeatAtMs;
    return Duration(milliseconds: age < 0 ? 0 : age);
  }

  /// Age of the keep-alive alarm tick (null when it never fired).
  Duration? get keepAliveAge {
    if (keepAliveTickAtMs <= 0) return null;
    final age = DateTime.now().millisecondsSinceEpoch - keepAliveTickAtMs;
    return Duration(milliseconds: age < 0 ? 0 : age);
  }

  DateTime? get lastPresenceAt => lastPresenceAtMs > 0
      ? DateTime.fromMillisecondsSinceEpoch(lastPresenceAtMs)
      : null;

  static const SyncStatus idle = SyncStatus();

  factory SyncStatus.fromMap(Object? raw) {
    if (raw is! Map) return SyncStatus.idle;
    int asInt(String key, int fallback) {
      final value = raw[key];
      if (value is int) return value;
      if (value is num) return value.toInt();
      return fallback;
    }

    bool asBool(String key, bool fallback) {
      final value = raw[key];
      return value is bool ? value : fallback;
    }

    String asString(String key) {
      final value = raw[key];
      return value is String ? value : '';
    }

    String? asNullableString(String key) {
      final value = raw[key];
      if (value is! String) return null;
      final trimmed = value.trim();
      return trimmed.isEmpty ? null : trimmed;
    }

    return SyncStatus(
      roomCode: asString('roomCode'),
      isServiceRunning: asBool('isServiceRunning', false),
      isScreenLocked: asBool('isScreenLocked', false),
      isInCall: asBool('isInCall', false),
      isSyncEnabled: asBool('isSyncEnabled', true),
      currentAppLabel: asString('currentAppLabel'),
      currentPackage: asString('currentPackage'),
      appOpenedAtMs: asInt('appOpenedAtMs', 0),
      batteryPercent: asInt('batteryPercent', -1),
      isCharging: asBool('isCharging', false),
      screenTime24hMs: asInt('screenTime24hMs', 0),
      lastSyncedAtMs: asInt('lastSyncedAtMs', 0),
      lastLocalUpdateAtMs: asInt('lastLocalUpdateAtMs', 0),
      isOnline: asBool('isOnline', true),
      hasUsagePermission: asBool('hasUsagePermission', true),
      presencePingEnabled: asBool('presencePingEnabled', true),
      lastPresenceAtMs: asInt('lastPresenceAtMs', 0),
      isBatteryOptimizationIgnored: asBool(
        'isBatteryOptimizationIgnored',
        false,
      ),
      areNotificationsEnabled: asBool('areNotificationsEnabled', true),
      manufacturer: asString('manufacturer'),
      liveMode: asBool('liveMode', true),
      canScheduleExactAlarms: asBool('canScheduleExactAlarms', false),
      isDeviceUnlocked: asBool('isDeviceUnlocked', true),
      serviceHeartbeatAtMs: asInt('serviceHeartbeatAtMs', 0),
      keepAliveTickAtMs: asInt('keepAliveTickAtMs', 0),
      serviceRestartCount: asInt('serviceRestartCount', 0),
      lastStopReason: asString('lastStopReason'),
      hasActiveSession: asBool('hasActiveSession', false),
      blockedUid: asNullableString('blockedUid'),
      dailyWakeupEnabled: asBool('dailyWakeupEnabled', true),
      lastDailyWakeupAtMs: asInt('lastDailyWakeupAtMs', 0),
      nextDailyWakeupAtMs: asInt('nextDailyWakeupAtMs', 0),
    );
  }

  /// Human readable state used by the dashboard status hero.
  ///
  /// Order matters: a user-initiated pause outranks a missing permission, so the
  /// "Paused" state (and its toggle) is never masked by the usage-access hint.
  String get stateLabel {
    if (!isServiceRunning) return 'Stopped';
    if (!isOnline) return 'Offline';
    if (isScreenLocked && isInCall) return 'On Call';
    if (isScreenLocked) return 'Locked';
    if (!isSyncEnabled) return 'Paused';
    if (!hasUsagePermission) return 'Usage access needed';
    return 'Live';
  }
}
