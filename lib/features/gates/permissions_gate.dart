import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/colors.dart';
import '../../core/theme/components/material_kit.dart';
import '../../providers.dart';
import 'app_permissions.dart';

/// The app-wide permission gate.
///
/// The owner asked for a hard rule: no permission, no app. This screen sits
/// above the whole shell (all three tabs), so a missing permission blocks
/// every part of the app — not only the Focus Room.
///
/// Publisher accounts are exempt (see `_AppGates` in `app.dart`) so the
/// backend can always be reached.
class AppPermissionsGate extends ConsumerStatefulWidget {
  const AppPermissionsGate({super.key});

  @override
  ConsumerState<AppPermissionsGate> createState() => _AppPermissionsGateState();
}

class _AppPermissionsGateState extends ConsumerState<AppPermissionsGate>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Coming back from the system settings must re-check everything.
    if (state == AppLifecycleState.resumed) {
      ref.read(appPermissionsProvider.notifier).refresh();
    }
  }

  Future<void> _act(AppPermissionItem item) async {
    final sync = ref.read(syncServiceProvider);
    final store = ref.read(sessionStoreProvider);
    switch (item.id) {
      case PermissionIds.usageAccess:
        await sync.openUsageAccessSettings();
      case PermissionIds.batteryOptimization:
        final granted = await sync.requestBatteryOptimizationExemption();
        if (!granted) await sync.openBatteryOptimizationSettings();
      case PermissionIds.notifications:
        await sync.requestNotificationPermission();
      case PermissionIds.exactAlarms:
        await sync.openExactAlarmSettings();
      case PermissionIds.continuousMode:
        await sync.setLiveMode(true);
      case PermissionIds.consent:
        await store.setConsentAccepted(true);
    }
    await ref.read(appPermissionsProvider.notifier).refresh();
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final state = ref.watch(appPermissionsProvider);
    final items = state.items;

    return Scaffold(
      backgroundColor: palette.background,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        title: Text(
          'Permissions required',
          style: TextStyle(fontWeight: FontWeight.w800, color: palette.ink),
        ),
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(18, 8, 18, 32),
          children: <Widget>[
            Text(
              'Pixora cannot run without these',
              style: TextStyle(
                fontSize: 21,
                fontWeight: FontWeight.w800,
                color: palette.ink,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Grant all of them and the app unlocks. Nothing is sent anywhere '
              'until you start a Focus Room.',
              style: TextStyle(fontSize: 13, height: 1.55, color: palette.inkSoft),
            ),
            const SizedBox(height: 16),
            if (state.loading)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 40),
                child: Center(
                  child: CircularProgressIndicator(color: palette.accent),
                ),
              )
            else
              for (final item in items) ...<Widget>[
                _GateRow(
                  item: item,
                  onAct: () => _act(item),
                ),
                const SizedBox(height: 10),
              ],
            const SizedBox(height: 6),
            GlassCard(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Icon(Icons.info_outline_rounded, size: 18, color: palette.inkSoft),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Samsung One UI: Battery → Background usage limits → Never '
                      'sleeping apps → add Pixora. Xiaomi / Oppo / Vivo: enable '
                      'autostart. Huawei: App launch → enable all three toggles.',
                      style: TextStyle(fontSize: 12, height: 1.5, color: palette.inkSoft),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            PrimaryButton(
              label: state.hasMissing
                  ? '${state.missingCount} permission(s) missing'
                  : 'All permissions granted',
              icon: Icons.check_circle_outline_rounded,
              onPressed: () =>
                  ref.read(appPermissionsProvider.notifier).refresh(),
            ),
            const SizedBox(height: 8),
            OutlinedButton(
              onPressed: () =>
                  ref.read(authControllerProvider.notifier).signOut(),
              child: const Text('Sign out'),
            ),
          ],
        ),
      ),
    );
  }
}

class _GateRow extends StatelessWidget {
  const _GateRow({required this.item, required this.onAct});

  final AppPermissionItem item;
  final VoidCallback onAct;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return GlassCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Icon(
                item.granted
                    ? Icons.check_circle_rounded
                    : Icons.error_outline_rounded,
                color: item.granted ? palette.positive : palette.warning,
                size: 20,
              ),
              const SizedBox(width: 9),
              Expanded(
                child: Text(
                  item.title,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                    color: palette.ink,
                  ),
                ),
              ),
              if (!item.granted)
                TextButton(onPressed: onAct, child: const Text('Grant')),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            item.body,
            style: TextStyle(fontSize: 12, height: 1.5, color: palette.inkSoft),
          ),
        ],
      ),
    );
  }
}
