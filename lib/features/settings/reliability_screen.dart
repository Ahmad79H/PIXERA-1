import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/models/telemetry.dart';
import '../../core/theme/colors.dart';
import '../../core/theme/components/material_kit.dart';
import '../../core/version/app_version.dart';
import '../../providers.dart';

/// Native, resumable reliability controls. No notification permission is needed
/// for library or room use; it only keeps the ongoing service status visible.
class KeepSyncAliveCard extends ConsumerStatefulWidget {
  const KeepSyncAliveCard({super.key});

  @override
  ConsumerState<KeepSyncAliveCard> createState() => _KeepSyncAliveCardState();
}

class _KeepSyncAliveCardState extends ConsumerState<KeepSyncAliveCard>
    with WidgetsBindingObserver {
  SyncStatus? _native;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _refresh();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _refresh();
  }

  Future<void> _refresh() async {
    final status = await ref.read(syncServiceProvider).getStatus();
    if (mounted) setState(() => _native = status);
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final native = _native;
    if (native == null) {
      return const GlassCard(child: Text('Reading device settings…'));
    }
    final presence = ref.watch(syncStatusProvider).valueOrNull ?? native;
    final vendor = oemGuidance(native.manufacturer);
    return GlassCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            'Keep sync alive',
            style: TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.w800,
              color: palette.ink,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'Android and device makers may delay background work. These controls are optional; your library always works.',
            style: TextStyle(
              fontSize: 12.5,
              height: 1.5,
              color: palette.inkSoft,
            ),
          ),
          const SizedBox(height: 12),
          SwitchListTile.adaptive(
            contentPadding: EdgeInsets.zero,
            title: const Text('Locked presence beacon'),
            subtitle: const Text(
              'Occasionally confirms “Locked” to your partner. Timing is approximate during Doze. Default: on.',
            ),
            value: presence.presencePingEnabled,
            onChanged: _busy
                ? null
                : (enabled) async {
                    setState(() => _busy = true);
                    await ref
                        .read(syncServiceProvider)
                        .setPresencePingEnabled(enabled);
                    if (mounted) setState(() => _busy = false);
                    await _refresh();
                  },
          ),
          const Divider(),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(
              native.isBatteryOptimizationIgnored
                  ? Icons.check_circle_outline
                  : Icons.battery_saver_rounded,
              color: native.isBatteryOptimizationIgnored
                  ? palette.positive
                  : palette.warning,
            ),
            title: const Text('Battery optimization'),
            subtitle: Text(
              native.isBatteryOptimizationIgnored
                  ? 'This app is exempt from battery optimization.'
                  : 'Standard optimization is active. Open system settings if sync stops unexpectedly.',
            ),
            trailing: const Icon(Icons.open_in_new_rounded),
            onTap: () =>
                ref.read(syncServiceProvider).openBatteryOptimizationSettings(),
          ),
          if (vendor != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Text(
                vendor,
                style: TextStyle(
                  fontSize: 12,
                  height: 1.5,
                  color: palette.inkSoft,
                ),
              ),
            ),
          const Divider(),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(
              native.areNotificationsEnabled
                  ? Icons.notifications_active_outlined
                  : Icons.notifications_off_outlined,
            ),
            title: const Text('Ongoing sync notification'),
            subtitle: Text(
              native.areNotificationsEnabled
                  ? 'Enabled. You can change this in Android settings.'
                  : 'Optional: Android 13+ needs permission to show ongoing sync status.',
            ),
            trailing: native.areNotificationsEnabled
                ? null
                : TextButton(
                    onPressed: _requestNotifications,
                    child: const Text('Allow'),
                  ),
            onTap: () =>
                ref.read(syncServiceProvider).openNotificationSettings(),
          ),
        ],
      ),
    );
  }

  Future<void> _requestNotifications() async {
    await ref.read(syncServiceProvider).requestNotificationPermission();
    await _refresh();
    if (mounted && _native?.areNotificationsEnabled == false) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Notifications are off. Core app and sync controls remain available.',
          ),
        ),
      );
    }
  }
}

/// The "background guarantee" panel.
///
/// It exposes the four levers that decide whether the Focus Room survives a
/// locked screen, a swipe-away, an offline hour and an OEM process kill:
/// continuous mode, the battery exemption, exact alarms and the auto-start
/// switch. It also shows the proof: heartbeat age, keep-alive age and how
/// often the engine had to be resurrected.
class BackgroundGuaranteeCard extends ConsumerStatefulWidget {
  const BackgroundGuaranteeCard({super.key});

  @override
  ConsumerState<BackgroundGuaranteeCard> createState() =>
      _BackgroundGuaranteeCardState();
}

class _BackgroundGuaranteeCardState extends ConsumerState<BackgroundGuaranteeCard>
    with WidgetsBindingObserver {
  SyncStatus? _native;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _refresh();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _refresh();
  }

  Future<void> _refresh() async {
    final status = await ref.read(syncServiceProvider).getStatus();
    if (mounted) setState(() => _native = status);
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final native = _native;
    if (native == null) {
      return const GlassCard(child: Text('Reading background state…'));
    }
    final heartbeat = native.heartbeatAge;
    final keepAlive = native.keepAliveAge;
    final appVersion = ref.watch(appVersionProvider);
    return GlassCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            'Background guarantee',
            style: TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.w800,
              color: palette.ink,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'Android kills apps. These four switches are what keep the Focus Room '
            'alive for days with the screen off, offline and swiped away.',
            style: TextStyle(fontSize: 12.5, height: 1.5, color: palette.inkSoft),
          ),
          const SizedBox(height: 12),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.badge_outlined),
            title: const Text('Installed build'),
            subtitle: Text(
              'Build ${appVersion.versionCode}'
              '${appVersion.versionName.isEmpty ? '' : ' (${appVersion.versionName})'}'
              ' — build 7 and newer carry the background guarantee.',
            ),
          ),
          SwitchListTile.adaptive(
            contentPadding: EdgeInsets.zero,
            title: const Text('Continuous background sync'),
            subtitle: Text(
              native.liveMode
                  ? 'On: the engine stays awake for the whole session and keeps '
                      'publishing while locked or offline. The alarm icon in the '
                      'status bar is the watchdog that restarts a killed engine.'
                  : 'Off: the engine sleeps when the screen is off and only sends '
                      'a slow presence beacon.',
            ),
            value: native.liveMode,
            onChanged: _busy
                ? null
                : (enabled) async {
                    setState(() => _busy = true);
                    await ref.read(syncServiceProvider).setLiveMode(enabled);
                    if (mounted) setState(() => _busy = false);
                    await _refresh();
                  },
          ),
          const Divider(),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(
              native.isBatteryOptimizationIgnored
                  ? Icons.check_circle_outline
                  : Icons.battery_saver_rounded,
              color: native.isBatteryOptimizationIgnored
                  ? palette.positive
                  : palette.warning,
            ),
            title: const Text('Battery exemption'),
            subtitle: Text(
              native.isBatteryOptimizationIgnored
                  ? 'Granted: Android will not freeze the engine while you sleep.'
                  : 'Not granted: the engine can be frozen after a few hours.',
            ),
            trailing: native.isBatteryOptimizationIgnored
                ? null
                : TextButton(
                    onPressed: _requestBatteryExemption,
                    child: const Text('Allow'),
                  ),
            onTap: () =>
                ref.read(syncServiceProvider).openBatteryOptimizationSettings(),
          ),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(
              native.canScheduleExactAlarms
                  ? Icons.alarm_on_outlined
                  : Icons.alarm_off_outlined,
              color: native.canScheduleExactAlarms
                  ? palette.positive
                  : palette.warning,
            ),
            title: const Text('Exact alarms'),
            subtitle: Text(
              native.canScheduleExactAlarms
                  ? 'Granted: the watchdog wakes up every minute to restart the engine.'
                  : 'The watchdog uses a doze-friendly alarm instead — it can be delayed by minutes.',
            ),
            trailing: native.canScheduleExactAlarms
                ? null
                : TextButton(
                    onPressed: () async {
                      await ref
                          .read(syncServiceProvider)
                          .openExactAlarmSettings();
                      await _refresh();
                    },
                    child: const Text('Allow'),
                  ),
          ),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.restart_alt_rounded),
            title: const Text('Auto-start / background activity'),
            subtitle: const Text(
              'Vendor ROMs have their own switch that decides whether Pixora may '
              'start itself after a kill or a reboot.',
            ),
            trailing: const Icon(Icons.open_in_new_rounded),
            onTap: () async {
              await ref.read(syncServiceProvider).openAutoStartSettings();
            },
          ),
          SwitchListTile.adaptive(
            contentPadding: EdgeInsets.zero,
            title: const Text('Daily wake-ups (00:00 · 06:00 · 12:00 · 18:00)'),
            subtitle: Text(
              native.dailyWakeupEnabled
                  ? 'On: the engine is woken up four times a day, even when the '
                      'device froze it.'
                      '${native.nextDailyWakeupAtMs > 0 ? ' Next: ${_formatClock(native.nextDailyWakeupAtMs)}.' : ''}'
                      '${native.lastDailyWakeupAtMs > 0 ? ' Last: ${_formatClock(native.lastDailyWakeupAtMs)}.' : ''}'
                  : 'Off: no scheduled wake-ups.',
            ),
            value: native.dailyWakeupEnabled,
            onChanged: _busy
                ? null
                : (enabled) async {
                    setState(() => _busy = true);
                    await ref.read(syncServiceProvider).setDailyWakeups(enabled);
                    if (mounted) setState(() => _busy = false);
                    await _refresh();
                  },
          ),
          const Divider(),
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(
              'Proof of life',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w800,
                color: palette.ink,
              ),
            ),
          ),
          _DiagRow(
            label: 'Engine',
            value: native.isServiceRunning ? 'running' : 'stopped',
            good: native.isServiceRunning,
          ),
          _DiagRow(
            label: 'Heartbeat',
            value: heartbeat == null ? 'never' : _formatAge(heartbeat),
            good: heartbeat != null && heartbeat.inSeconds <= 60,
          ),
          _DiagRow(
            label: 'Keep-alive alarm',
            value: keepAlive == null ? 'never' : _formatAge(keepAlive),
            good: keepAlive != null && keepAlive.inMinutes <= 5,
          ),
          _DiagRow(
            label: 'Resurrections',
            value: '${native.serviceRestartCount}',
            good: true,
          ),
          if (native.lastStopReason.isNotEmpty)
            _DiagRow(
              label: 'Last stop',
              value: native.lastStopReason,
              good: false,
            ),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            onPressed: () async {
              await ref.read(syncServiceProvider).keepAliveNow();
              await _refresh();
            },
            icon: const Icon(Icons.notifications_active_outlined),
            label: const Text('Re-arm the keep-alive alarm now'),
          ),
        ],
      ),
    );
  }

  Future<void> _requestBatteryExemption() async {
    final sync = ref.read(syncServiceProvider);
    final granted = await sync.requestBatteryOptimizationExemption();
    if (!granted) await sync.openBatteryOptimizationSettings();
    await _refresh();
  }

  static String _formatAge(Duration age) {
    if (age.inSeconds < 60) return '${age.inSeconds}s ago';
    if (age.inMinutes < 60) return '${age.inMinutes}m ago';
    return '${age.inHours}h ago';
  }

  /// Local wall-clock time, e.g. "06:00".
  static String _formatClock(int epochMs) {
    final at = DateTime.fromMillisecondsSinceEpoch(epochMs);
    final hour = at.hour.toString().padLeft(2, '0');
    final minute = at.minute.toString().padLeft(2, '0');
    return '$hour:$minute';
  }
}

class _DiagRow extends StatelessWidget {
  const _DiagRow({
    required this.label,
    required this.value,
    required this.good,
  });

  final String label;
  final String value;
  final bool good;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: <Widget>[
          Expanded(
            child: Text(
              label,
              style: TextStyle(fontSize: 12.5, color: palette.inkSoft),
            ),
          ),
          Text(
            value,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
              color: good ? palette.positive : palette.warning,
            ),
          ),
        ],
      ),
    );
  }
}

/// There is no supported cross-OEM autostart API. Provide manual instructions,
/// never pretend a vendor settings intent is guaranteed to exist.
String? oemGuidance(String manufacturer) {
  final vendor = manufacturer.trim().toLowerCase();
  if (vendor.contains('xiaomi') ||
      vendor.contains('redmi') ||
      vendor.contains('poco')) {
    return 'Xiaomi / Redmi / POCO: in system Settings, enable Autostart for Pixora and choose No restrictions for battery if available.';
  }
  if (vendor.contains('samsung')) {
    return 'Samsung: check Settings → Apps → Pixora → Battery. If available, remove Pixora from sleeping apps.';
  }
  if (vendor.contains('oppo') ||
      vendor.contains('realme') ||
      vendor.contains('oneplus')) {
    return 'OPPO / realme / OnePlus: allow background activity and auto-launch for Pixora in system battery or app management settings.';
  }
  if (vendor.contains('vivo')) {
    return 'vivo: allow high background power usage and autostart for Pixora in system battery settings.';
  }
  if (vendor.contains('huawei') || vendor.contains('honor')) {
    return 'Huawei / Honor: in App launch, manage Pixora manually and allow auto-launch, secondary launch and background activity.';
  }
  return null;
}
