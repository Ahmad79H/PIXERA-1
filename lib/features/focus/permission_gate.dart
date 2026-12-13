import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/session/room_session_store.dart';
import '../../core/theme/colors.dart';
import '../../core/theme/components/material_kit.dart';
import '../../providers.dart';

/// Consent + required permissions gate. Shown before entering Focus Room and
/// before sync starts. Re-checks on resume.
class PermissionGate extends ConsumerStatefulWidget {
  const PermissionGate({super.key, required this.onReady});

  final VoidCallback onReady;

  @override
  ConsumerState<PermissionGate> createState() => _PermissionGateState();
}

class _PermissionGateState extends ConsumerState<PermissionGate> with WidgetsBindingObserver {
  bool _usage = false;
  bool _battery = false;
  bool _notifications = true;
  bool _exactAlarms = false;
  bool _liveMode = true;
  bool _consent = false;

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
    final sync = ref.read(syncServiceProvider);
    final usage = await sync.hasUsageAccess();
    final battery = await sync.isBatteryOptimizationIgnored();
    final exactAlarms = await sync.canScheduleExactAlarms();
    final status = await sync.getStatus();
    final consent = await ref.read(sessionStoreProvider).getConsentAccepted();
    if (!mounted) return;
    setState(() {
      _usage = usage;
      _battery = battery;
      _notifications = status.areNotificationsEnabled;
      _exactAlarms = exactAlarms;
      _liveMode = status.liveMode;
      _consent = consent;
    });
  }

  /// Some ROMs have no auto-start screen; the written steps stay valid.
  Future<void> _tryOpen(Future<void> Function() action) async {
    try {
      await action();
    } catch (_) {
      // Intentionally ignored: the manual instructions above cover this case.
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final ready = _usage && _battery && _consent;
    return ListView(
      padding: const EdgeInsets.fromLTRB(18, 12, 18, 40),
      children: <Widget>[
        Text('Before you start',
            style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: palette.ink)),
        const SizedBox(height: 8),
        Text(
          'The Focus Room shares which app is open and your screen time with one partner, encrypted on this device before it is uploaded. Pixora needs a few Android permissions to keep that sync alive for days instead of hours.',
          style: TextStyle(fontSize: 13, height: 1.55, color: palette.inkSoft),
        ),
        const SizedBox(height: 18),
        _PermRow(
          title: 'Usage access',
          body: 'Reads which app is in the foreground so your partner sees "Reading" or "WhatsApp". No screenshots, no keystrokes.',
          granted: _usage,
          actionLabel: 'Open settings',
          onTap: () => ref.read(syncServiceProvider).openUsageAccessSettings(),
        ),
        const SizedBox(height: 12),
        _PermRow(
          title: 'Unrestricted battery',
          body: 'Android freezes apps that sleep. This exemption is what keeps the room alive for days instead of a couple of hours. Costs a little battery while a room is active.',
          granted: _battery,
          actionLabel: 'Allow',
          onTap: () async {
            final sync = ref.read(syncServiceProvider);
            final granted = await sync.requestBatteryOptimizationExemption();
            if (!granted) await sync.openBatteryOptimizationSettings();
            await _refresh();
          },
        ),
        const SizedBox(height: 12),
        _PermRow(
          title: 'Ongoing notification',
          body: 'Android 13+ needs this to show the quiet "syncing" notification that proves the engine is alive.',
          granted: _notifications,
          actionLabel: 'Allow',
          onTap: () async {
            await ref.read(syncServiceProvider).requestNotificationPermission();
            await _refresh();
          },
        ),
        const SizedBox(height: 12),
        _PermRow(
          title: 'Exact alarms',
          body: 'Lets the watchdog wake up exactly every minute to restart the sync engine if the system killed it. Optional, but recommended.',
          granted: _exactAlarms,
          actionLabel: 'Allow',
          onTap: () async {
            await ref.read(syncServiceProvider).openExactAlarmSettings();
            await _refresh();
          },
        ),        const SizedBox(height: 12),
        GlassCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              const MonoLabel('Keep the app alive'),
              const SizedBox(height: 8),
              Text(
                'Android makers freeze apps in the background. That is the one '
                'thing that can still stop a room after hours, so give Pixora '
                'these exemptions on this phone:',
                style: TextStyle(fontSize: 12.5, height: 1.5, color: palette.inkSoft),
              ),
              const SizedBox(height: 8),
              ...<String>[
                'Samsung One UI: Battery → Background usage limits → Never '
                    'sleeping apps → add Pixora. Also turn off "Put unused '
                    'apps to sleep" and "Remove apps that are never used".',
                'Xiaomi / Oppo / Vivo: Apps → Autostart → enable Pixora.',
                'Huawei: Apps → App launch → Pixora → enable all three '
                    'toggles (Auto-launch, Secondary launch, Run in background).',
                'Keep "Unrestricted battery" granted above, and leave the '
                    'continuous background sync switch on.',
              ].map(
                (tip) => Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Icon(Icons.arrow_right_rounded, size: 15, color: palette.inkSoft),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          tip,
                          style: TextStyle(fontSize: 12, height: 1.45, color: palette.ink),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 4),
              Row(
                children: <Widget>[
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => _tryOpen(
                        () => ref.read(syncServiceProvider).openAppDetailsSettings(),
                      ),
                      child: const Text('App settings'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => _tryOpen(
                        () => ref.read(syncServiceProvider).openAutoStartSettings(),
                      ),
                      child: const Text('Auto-start'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        GlassCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Icon(
                    _liveMode ? Icons.shield_moon_rounded : Icons.shield_moon_outlined,
                    color: _liveMode ? palette.positive : palette.inkSoft,
                    size: 20,
                  ),
                  const SizedBox(width: 9),
                  Expanded(
                    child: Text(
                      'Continuous background sync',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w800,
                        color: palette.ink,
                      ),
                    ),
                  ),
                  Switch.adaptive(
                    value: _liveMode,
                    onChanged: (value) async {
                      await ref.read(syncServiceProvider).setLiveMode(value);
                      await _refresh();
                    },
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                _liveMode
                    ? 'On: the engine stays awake for the whole room session — with the screen off, with the app swiped away, and offline until the network returns.'
                    : 'Off: the engine sleeps when the screen is off and only sends a slow presence beacon. Cheaper battery, less reliable.',
                style: TextStyle(fontSize: 12, height: 1.5, color: palette.inkSoft),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        GlassCard(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Checkbox(
                value: _consent,
                onChanged: (value) async {
                  await ref.read(sessionStoreProvider).setConsentAccepted(value ?? false);
                  await _refresh();
                },
              ),
              Expanded(
                child: Text(
                  'I understand that while a Focus Room is active, my partner sees the app I have open, my battery level, and my screen time, and that this data is end-to-end encrypted with the room password.',
                  style: TextStyle(fontSize: 12.5, height: 1.5, color: palette.ink),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 18),
        PrimaryButton(
          label: ready ? 'Continue' : 'Permissions required',
          icon: Icons.check_circle_outline_rounded,
          onPressed: ready ? widget.onReady : _refresh,
        ),
        const SizedBox(height: 10),
        TextButton(onPressed: _refresh, child: const Text('Re-check permissions')),
      ],
    );
  }
}

class _PermRow extends StatelessWidget {
  const _PermRow({
    required this.title,
    required this.body,
    required this.granted,
    required this.actionLabel,
    required this.onTap,
  });

  final String title;
  final String body;
  final bool granted;
  final String actionLabel;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return GlassCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Icon(granted ? Icons.check_circle_rounded : Icons.error_outline_rounded,
                  color: granted ? palette.positive : palette.warning, size: 20),
              const SizedBox(width: 9),
              Expanded(
                child: Text(title,
                    style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: palette.ink)),
              ),
              if (!granted)
                TextButton(onPressed: onTap, child: Text(actionLabel)),
            ],
          ),
          const SizedBox(height: 6),
          Text(body, style: TextStyle(fontSize: 12, height: 1.5, color: palette.inkSoft)),
        ],
      ),
    );
  }
}

/// Persisted-consent helper used by the room entry screens.
Future<bool> readConsent(WidgetRef ref) async {
  final RoomSessionStore store = ref.read(sessionStoreProvider);
  return store.getConsentAccepted();
}
