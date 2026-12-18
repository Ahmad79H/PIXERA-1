import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/colors.dart';
import '../../core/theme/components/material_kit.dart';
import '../../providers.dart';
import 'app_permissions.dart';

/// The permission banner.
///
/// This used to be a full-screen gate above the whole shell: without every
/// permission the app showed nothing but a checklist. That was a mistake — a
/// user whose usage-access grant was missing could not open the app to fix it,
/// so the Focus Room went silent and the partner card stayed stale for hours.
///
/// The permissions are now a **banner**: the app always works, the banner
/// says what is missing and offers the one tap that fixes it. The banner is
/// dismissible for the current session and comes back on the next launch.
class PermissionBanner extends ConsumerStatefulWidget {
  const PermissionBanner({super.key});

  @override
  ConsumerState<PermissionBanner> createState() => _PermissionBannerState();
}

class _PermissionBannerState extends ConsumerState<PermissionBanner>
    with WidgetsBindingObserver {
  bool _dismissed = false;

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
    if (state.loading || state.allGranted || _dismissed) {
      return const SizedBox.shrink();
    }
    final missing = state.items
        .where((AppPermissionItem item) => !item.granted)
        .toList(growable: false);

    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 0),
      child: GlassCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Icon(Icons.warning_amber_rounded,
                    size: 18, color: palette.warning),
                const SizedBox(width: 9),
                Expanded(
                  child: Text(
                    '${state.missingCount} permission(s) missing — the app still '
                    'works, but the Focus Room cannot stay alive without them.',
                    style: TextStyle(
                      fontSize: 12.5,
                      height: 1.45,
                      fontWeight: FontWeight.w700,
                      color: palette.ink,
                    ),
                  ),
                ),
                GestureDetector(
                  onTap: () => setState(() => _dismissed = true),
                  child: Icon(Icons.close_rounded,
                      size: 18, color: palette.inkSoft),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: <Widget>[
                for (final item in missing)
                  OutlinedButton(
                    onPressed: () => _act(item),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: palette.accent,
                      side:
                          BorderSide(color: palette.accent.withValues(alpha: 0.5)),
                      minimumSize: const Size(0, 34),
                    ),
                    child: Text(item.shortLabel),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// The full checklist, shown as a sheet from the banner.
Future<void> showPermissionSheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    backgroundColor: context.palette.background,
    isScrollControlled: true,
    builder: (sheetContext) => const _PermissionSheet(),
  );
}

class _PermissionSheet extends ConsumerWidget {
  const _PermissionSheet();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.palette;
    final state = ref.watch(appPermissionsProvider);

    return SafeArea(
      child: ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.fromLTRB(18, 16, 18, 28),
        children: <Widget>[
          Text(
            'Permissions',
            style: TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w800,
              color: palette.ink,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'Pixora keeps working without them. They only decide how well the '
            'Focus Room survives a locked screen and a closed app.',
            style: TextStyle(fontSize: 13, height: 1.5, color: palette.inkSoft),
          ),
          const SizedBox(height: 14),
          if (state.loading)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 30),
              child: Center(
                child: CircularProgressIndicator(color: palette.accent),
              ),
            )
          else
            for (final item in state.items) ...<Widget>[
              _PermissionRow(item: item),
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
        ],
      ),
    );
  }
}

class _PermissionRow extends ConsumerWidget {
  const _PermissionRow({required this.item});

  final AppPermissionItem item;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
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
                TextButton(
                  onPressed: () async {
                    final sync = ref.read(syncServiceProvider);
                    final store = ref.read(sessionStoreProvider);
                    switch (item.id) {
                      case PermissionIds.usageAccess:
                        await sync.openUsageAccessSettings();
                      case PermissionIds.batteryOptimization:
                        final granted =
                            await sync.requestBatteryOptimizationExemption();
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
                  },
                  child: const Text('Grant'),
                ),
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
