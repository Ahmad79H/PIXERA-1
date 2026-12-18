import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../providers.dart';

/// Identifiers of the permissions the whole app depends on.
class PermissionIds {
  PermissionIds._();

  static const String usageAccess = 'usage_access';
  static const String batteryOptimization = 'battery_optimization';
  static const String notifications = 'notifications';
  static const String exactAlarms = 'exact_alarms';
  static const String continuousMode = 'continuous_mode';
  static const String consent = 'consent';
}

/// One row of the app-wide permission checklist.
class AppPermissionItem {
  const AppPermissionItem({
    required this.id,
    required this.title,
    required this.body,
    required this.granted,
  });

  final String id;
  final String title;
  final String body;
  final bool granted;

  /// Button label in the banner, e.g. "Usage access".
  String get shortLabel => title;
}

/// The permission state of the whole app.
class AppPermissionState {
  const AppPermissionState({required this.items, this.loading = true});

  const AppPermissionState.loading()
      : items = const <AppPermissionItem>[],
        loading = true;

  final List<AppPermissionItem> items;
  final bool loading;

  /// True when every requirement is met — the app may be used.
  bool get allGranted =>
      !loading && items.isNotEmpty && items.every((AppPermissionItem item) => item.granted);

  /// True when at least one requirement is missing.
  bool get hasMissing =>
      !loading && items.any((AppPermissionItem item) => !item.granted);

  int get missingCount =>
      items.where((AppPermissionItem item) => !item.granted).length;

  bool isGranted(String id) {
    for (final item in items) {
      if (item.id == id) return item.granted;
    }
    return false;
  }
}

/// Reads the real permission state from the native engine and the local store.
class AppPermissionsController extends StateNotifier<AppPermissionState> {
  AppPermissionsController(this._ref) : super(const AppPermissionState.loading()) {
    refresh();
  }

  final Ref _ref;

  /// Re-reads every permission. Safe to call as often as the UI wants.
  Future<void> refresh() async {
    final sync = _ref.read(syncServiceProvider);
    final usage = await sync.hasUsageAccess();
    final battery = await sync.isBatteryOptimizationIgnored();
    final exactAlarms = await sync.canScheduleExactAlarms();
    final status = await sync.getStatus();
    final consent = await _ref.read(sessionStoreProvider).getConsentAccepted();
    if (!mounted) return;
    state = AppPermissionState(
      loading: false,
      items: <AppPermissionItem>[
        AppPermissionItem(
          id: PermissionIds.usageAccess,
          title: 'Usage access',
          body:
              'Lets Pixora see which app is in the foreground so your partner '
              'sees "Reading" or "WhatsApp". No screenshots, no keystrokes.',
          granted: usage,
        ),
        AppPermissionItem(
          id: PermissionIds.batteryOptimization,
          title: 'Unrestricted battery',
          body:
              'Android freezes apps that sleep. This exemption is what keeps a '
              'room alive for days instead of a couple of hours.',
          granted: battery,
        ),
        AppPermissionItem(
          id: PermissionIds.notifications,
          title: 'Ongoing notification',
          body:
              'Android 13+ needs this to show the quiet "syncing" notification '
              'that proves the engine is alive.',
          granted: status.areNotificationsEnabled,
        ),
        AppPermissionItem(
          id: PermissionIds.exactAlarms,
          title: 'Exact alarms',
          body:
              'Lets the watchdog wake up exactly on time to restart the sync '
              'engine if the system killed it.',
          granted: exactAlarms,
        ),
        AppPermissionItem(
          id: PermissionIds.continuousMode,
          title: 'Continuous background sync',
          body:
              'Keeps the engine awake for the whole session — screen off, app '
              'swiped away, offline until the network returns.',
          granted: status.liveMode,
        ),
        AppPermissionItem(
          id: PermissionIds.consent,
          title: 'Partner visibility consent',
          body:
              'Confirms that you agree your partner sees the app you have '
              'open, your battery level and your screen time while a Focus '
              'Room is active.',
          granted: consent,
        ),
      ],
    );
  }
}

/// The app-wide permission state.
final appPermissionsProvider =
    StateNotifierProvider<AppPermissionsController, AppPermissionState>(
  (Ref ref) => AppPermissionsController(ref),
);
