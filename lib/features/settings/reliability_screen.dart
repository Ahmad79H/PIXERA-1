import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/models/telemetry.dart';
import '../../core/theme/colors.dart';
import '../../core/theme/components/material_kit.dart';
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
