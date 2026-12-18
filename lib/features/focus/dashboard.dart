import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/models/room.dart';
import '../../core/models/telemetry.dart';
import '../../core/models/wake.dart';
import '../../core/theme/colors.dart';
import '../../core/theme/components/material_kit.dart';
import '../../core/version/app_version.dart';
import '../../providers.dart';
import '../../services/sync_supervisor.dart';
import 'focus_controller.dart';
import 'member_card.dart';
import 'partner_engine_card.dart';
import 'partner_health.dart';
import 'screen_time_sheet.dart';

/// Active Focus Room dashboard. Back never disconnects.
class Dashboard extends ConsumerStatefulWidget {
  const Dashboard({super.key});

  @override
  ConsumerState<Dashboard> createState() => _DashboardState();
}

class _DashboardState extends ConsumerState<Dashboard> {
  int _recentTab = 0;
  bool _resuming = false;
  bool _wakingPartner = false;
  bool _wakingSelf = false;
  bool _answering = false;

  @override
  void initState() {
    super.initState();
    // Dashboard open: one idempotent reconcile so a dead engine restarts
    // without disconnecting/rejoining.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) ref.read(syncSupervisorProvider).reconcile(force: true);
    });
  }

  Future<void> _resumeSync() async {
    if (_resuming) return;
    setState(() => _resuming = true);
    try {
      final outcome =
          await ref.read(syncSupervisorProvider).reconcile(force: true);
      if (!mounted) return;
      final messenger = ScaffoldMessenger.of(context);
      if (outcome.engineRunning) {
        messenger.showSnackBar(
          const SnackBar(content: Text('Sync resumed')),
        );
      } else {
        messenger.showSnackBar(
          const SnackBar(
            content: Text(
              'Could not resume. Check Usage access and battery settings, then try again.',
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _resuming = false);
    }
  }

  /// Asks the partner's phone to wake up.
  ///
  /// The request is written into the room, so it also survives a killed app
  /// process on the other side: the keep-alive alarm there picks it up and
  /// restarts the engine.
  Future<void> _wakePartner({
    required String roomCode,
    required String partnerUid,
    required List<String> members,
  }) async {
    if (_wakingPartner) return;
    setState(() => _wakingPartner = true);
    try {
      await ref.read(focusRepositoryProvider).sendWakeRequest(
            roomCode: roomCode,
            targetUid: partnerUid,
            memberUids: members,
            message: 'Your partner is calling — wake up.',
          );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Wake-up sent. Their phone buzzes and starts publishing again — '
            'even if the app was closed.',
          ),
        ),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not send the wake-up: $error')),
      );
    } finally {
      if (mounted) setState(() => _wakingPartner = false);
    }
  }

  /// Wakes this phone's own engine up and publishes right away.
  Future<void> _wakeSelf() async {
    if (_wakingSelf) return;
    setState(() => _wakingSelf = true);
    try {
      final sync = ref.read(syncServiceProvider);
      await sync.publishNow();
      await sync.keepAliveNow();
      await ref.read(syncSupervisorProvider).reconcile(force: true);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('This phone is awake and publishing again.')),
      );
    } finally {
      if (mounted) setState(() => _wakingSelf = false);
    }
  }

  /// Answers the partner's call: publish now and confirm it.
  Future<void> _answerWake({
    required String roomCode,
    required String partnerUid,
  }) async {
    if (_answering) return;
    setState(() => _answering = true);
    try {
      final sync = ref.read(syncServiceProvider);
      await sync.publishNow();
      await sync.keepAliveNow();
      await ref.read(focusRepositoryProvider).acknowledgeWake(
            roomCode: roomCode,
            partnerUid: partnerUid,
            message: 'I am awake.',
          );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Answered — your card is live again.')),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not answer: $error')),
      );
    } finally {
      if (mounted) setState(() => _answering = false);
    }
  }

  Future<void> _disconnect() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Disconnect from the room?'),
        content: const Text(
          'Sync stops immediately and the room is deleted for both members. Your partner will need the code and password again.',
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Stay'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Disconnect'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await ref.read(focusControllerProvider).disconnect();
    if (mounted) Navigator.of(context).maybePop();
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final session = ref.watch(roomSessionProvider);
    if (session == null) {
      return const Center(child: Text('No active room.'));
    }
    final code = session.roomCode;
    final auth = ref.watch(authControllerProvider);
    final room = ref.watch(roomProvider(code)).valueOrNull;
    final telemetry =
        ref.watch(telemetryProvider(code)).valueOrNull ?? const RoomTelemetry();
    final controls =
        ref.watch(controlsProvider(code)).valueOrNull ?? const <SyncControl>[];
    final status = ref.watch(syncStatusProvider).valueOrNull ?? SyncStatus.idle;
    final appVersion = ref.watch(appVersionProvider);

    final members =
        room?.memberUids ?? <String>[if (auth.uid != null) auth.uid!];
    final partnerUid = members.firstWhere(
      (m) => m != auth.uid,
      orElse: () => '',
    );
    final hasPartner = partnerUid.isNotEmpty;

    final partnerLive = hasPartner ? telemetry.live[partnerUid] : null;
    final myLive = auth.uid == null ? null : telemetry.live[auth.uid!];
    final selfDocAt = auth.uid == null
        ? null
        : telemetry.liveUpdatedAt[auth.uid!];
    final localAtMs = status.lastLocalUpdateAtMs;

    // The native engine is the source of truth for THIS device. Firestore's
    // self document can lag (or say "locked" from an earlier screen-off push),
    // so prefer the live local snapshot whenever the service is running.
    final useLocalSelf = status.isServiceRunning && localAtMs > 0;
    final selfLive = useLocalSelf
        ? LiveTelemetryPayload(
            packageName: status.currentPackage,
            appLabel: status.currentAppLabel,
            appOpenedAtMs: status.appOpenedAtMs,
            isScreenLocked: status.isScreenLocked,
            isInCall: status.isInCall,
            syncPaused: !status.isSyncEnabled,
            batteryPercent: status.batteryPercent,
            isCharging: status.isCharging,
            screenTime24hMs: status.screenTime24hMs,
            updatedAtMs: localAtMs,
            hasUsagePermission: status.hasUsagePermission,
            appVersionCode: appVersion.versionCode,
            liveModeOn: status.liveMode,
          )
        : myLive;
    final selfAt = useLocalSelf
        ? DateTime.fromMillisecondsSinceEpoch(
            status.lastSyncedAtMs > 0 ? status.lastSyncedAtMs : localAtMs,
          )
        : selfDocAt;
    final partnerUsage = hasPartner ? telemetry.usage[partnerUid] : null;
    final myUsage = auth.uid == null ? null : telemetry.usage[auth.uid!];

    bool controlFor(String uid) {
      for (final control in controls) {
        if (control.targetUid == uid) return control.syncEnabled;
      }
      return true;
    }

    // The wake-up state of the room: who called, and who answered.
    final wakeRequests =
        ref.watch(wakeRequestsProvider(code)).valueOrNull ?? const <WakeRequest>[];
    final myUid = auth.uid;
    WakeRequest? incomingWake;
    WakeRequest? outgoingWake;
    for (final request in wakeRequests) {
      if (myUid == null) break;
      if (request.fromUid == myUid) {
        outgoingWake = request;
      } else if (request.targets(myUid)) {
        incomingWake = request;
      }
    }
    final partnerAwake = outgoingWake != null && outgoingWake.acknowledged;

    final release = ref.watch(releaseProvider).valueOrNull;
    final minSupportedVersionCode = release?.minSupportedVersionCode ?? 0;
    final partnerAt = hasPartner ? telemetry.liveUpdatedAt[partnerUid] : null;
    final partnerHealth = assessPartner(
      live: partnerLive,
      updatedAt: partnerAt,
      syncEnabledForPartner: hasPartner ? controlFor(partnerUid) : true,
      minSupportedVersionCode: minSupportedVersionCode,
      now: DateTime.now(),
      staleAfter: MemberCard.staleAfter,
    );

    String engineMetaFor(LiveTelemetryPayload? payload) {
      if (payload == null) return 'No engine data yet';
      final parts = <String>[
        payload.appVersionCode > 0
            ? 'Build ${payload.appVersionCode}'
            : 'Build unknown',
        payload.liveModeOn ? 'continuous mode on' : 'continuous mode off',
      ];
      if (payload.serviceRestartCount > 0) {
        parts.add('${payload.serviceRestartCount} engine restarts');
      }
      return parts.join(' · ');
    }

    Future<void> toggle(String uid, bool enabled) async {
      await ref
          .read(focusControllerProvider)
          .setSync(code, uid, members, enabled);
    }

    final recent = (_recentTab == 0 ? partnerUsage : myUsage);
    final recentApps = (recent?.apps24h.isNotEmpty ?? false)
        ? recent!.apps24h
        : (recent?.recentApps ?? const <RecentAppUsage>[]);

    return ListView(
      padding: const EdgeInsets.fromLTRB(18, 8, 18, 40),
      children: <Widget>[
        GlassCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        const MonoLabel('Room code'),
                        const SizedBox(height: 4),
                        Text(
                          code,
                          style: TextStyle(
                            fontSize: 26,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 4,
                            color: palette.ink,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Copy code',
                    onPressed: () {
                      Clipboard.setData(ClipboardData(text: code));
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('Room code copied')),
                      );
                    },
                    icon: const Icon(Icons.copy_rounded),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Row(
                children: <Widget>[
                  Expanded(
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: <Widget>[
                        StatusPill(
                          label: '${members.length}/2 members',
                          color: hasPartner
                              ? palette.positive
                              : palette.warning,
                          dense: true,
                        ),
                        StatusPill(
                          label: status.stateLabel,
                          color: status.isServiceRunning
                              ? (status.isOnline
                                  ? palette.accent
                                  : palette.warning)
                              : palette.warning,
                          dense: true,
                        ),
                        if (status.isServiceRunning)
                          StatusPill(
                            label: status.isOnline ? 'Online' : 'Offline',
                            color: status.isOnline
                                ? palette.positive
                                : palette.warning,
                            dense: true,
                          ),
                      ],
                    ),
                  ),
                  TextButton(
                    onPressed: () => showScreenTimeSheet(
                      context,
                      partnerName: hasPartner ? 'Partner' : '',
                      partner: partnerUsage,
                      mine: myUsage,
                    ),
                    child: const Text('24h'),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                syncHealthLabel(status),
                style: TextStyle(
                  fontSize: 11.5,
                  color: status.isOnline ? palette.inkSoft : palette.warning,
                ),
              ),
            ],
          ),
        ),
        if (incomingWake != null) ...<Widget>[
          const SizedBox(height: 12),
          GlassCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Icon(Icons.notifications_active_rounded,
                        size: 18, color: palette.accent),
                    const SizedBox(width: 9),
                    Expanded(
                      child: Text(
                        'Your partner is calling',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w800,
                          color: palette.ink,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  incomingWake.message.isEmpty
                      ? 'They asked you to wake this phone up.'
                      : incomingWake.message,
                  style: TextStyle(
                      fontSize: 12.5, height: 1.5, color: palette.inkSoft),
                ),
                const SizedBox(height: 10),
                PrimaryButton(
                  label: _answering ? 'Answering…' : "I'm awake — answer",
                  icon: Icons.alarm_on_rounded,
                  busy: _answering,
                  onPressed: _answering
                      ? null
                      : () => _answerWake(
                            roomCode: code,
                            partnerUid: partnerUid,
                          ),
                ),
              ],
            ),
          ),
        ],
        if (partnerAwake) ...<Widget>[
          const SizedBox(height: 12),
          GlassCard(
            child: Row(
              children: <Widget>[
                Icon(Icons.check_circle_rounded, size: 18, color: palette.positive),
                const SizedBox(width: 9),
                Expanded(
                  child: Text(
                    'Your partner is awake again.',
                    style: TextStyle(
                        fontSize: 12.5, height: 1.5, color: palette.ink),
                  ),
                ),
              ],
            ),
          ),
        ],
        if (!status.isServiceRunning) ...<Widget>[
          const SizedBox(height: 12),
          GlassCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Icon(Icons.power_settings_new_rounded,
                        color: palette.warning),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        'Sync engine stopped on this phone. Nothing new is being shared. Your room is intact — resume to continue without rejoining.',
                        style: TextStyle(
                          fontSize: 12.5,
                          height: 1.5,
                          color: palette.ink,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                PrimaryButton(
                  label: _resuming ? 'Resuming…' : 'Resume sync',
                  icon: Icons.play_arrow_rounded,
                  onPressed: _resuming ? null : _resumeSync,
                ),
              ],
            ),
          ),
        ] else if (!status.isOnline) ...<Widget>[
          const SizedBox(height: 12),
          GlassCard(
            child: Row(
              children: <Widget>[
                Icon(Icons.cloud_off_rounded, color: palette.warning),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    'Offline. Nothing new is shared; the latest encrypted state is retained for reconnect.',
                    style: TextStyle(
                      fontSize: 12.5,
                      height: 1.5,
                      color: palette.ink,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 12),
        if (!hasPartner)
          GlassCard(
            child: Row(
              children: <Widget>[
                Icon(
                  Icons.hourglass_empty_rounded,
                  color: palette.warning,
                  size: 20,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Waiting for your partner. Share the code and the password to let them join.',
                    style: TextStyle(
                      fontSize: 12.5,
                      height: 1.5,
                      color: palette.inkSoft,
                    ),
                  ),
                ),
              ],
            ),
          )
        else
          MemberCard(
            title: 'Partner',
            isPartner: true,
            live: partnerLive,
            updatedAt: telemetry.liveUpdatedAt[partnerUid],
            syncEnabled: controlFor(partnerUid),
            onToggleSync: (value) => toggle(partnerUid, value),
            engineMeta: engineMetaFor(partnerLive),
            staleNotice:
                partnerHealth.isStale ? partnerHealth.message : null,
            wakeLabel: 'Wake partner',
            wakeBusy: _wakingPartner,
            onWake: () => _wakePartner(
              roomCode: code,
              partnerUid: partnerUid,
              members: members,
            ),
          ),
        const SizedBox(height: 12),
        if (auth.uid != null)
          MemberCard(
            title: auth.displayName ?? 'You',
            live: selfLive,
            updatedAt: selfAt,
            syncEnabled: controlFor(auth.uid!),
            onToggleSync: (value) => toggle(auth.uid!, value),
            engineMeta: engineMetaFor(selfLive),
            wakeLabel: 'Wake this phone',
            wakeBusy: _wakingSelf,
            onWake: _wakeSelf,
          ),
        if (hasPartner) ...<Widget>[
          const SizedBox(height: 16),
          PartnerEngineCard(
            health: partnerHealth,
            live: partnerLive,
            lastSeenAt: partnerAt,
          ),
        ],
        const SizedBox(height: 16),
        SectionHeader(
          title: 'Recent apps',
          trailing: SegmentedButton<int>(
            showSelectedIcon: false,
            segments: const <ButtonSegment<int>>[
              ButtonSegment<int>(value: 0, label: Text('Partner')),
              ButtonSegment<int>(value: 1, label: Text('Mine')),
            ],
            selected: <int>{_recentTab},
            onSelectionChanged: (value) =>
                setState(() => _recentTab = value.first),
          ),
        ),
        if (recentApps.isEmpty)
          Text(
            'Waiting for telemetry.',
            style: TextStyle(fontSize: 12.5, color: palette.inkSoft),
          )
        else
          for (final app in recentApps.take(8)) ...<Widget>[
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: GlassCard(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 12,
                ),
                onTap: null,
                child: Row(
                  children: <Widget>[
                    Expanded(
                      child: Text(
                        app.appLabel.isEmpty ? app.packageName : app.appLabel,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: palette.ink,
                        ),
                      ),
                    ),
                    Text(
                      Fmt.duration(app.totalDurationMs),
                      style: TextStyle(fontSize: 11.5, color: palette.inkSoft),
                    ),
                  ],
                ),
              ),
            ),
          ],
        const SizedBox(height: 14),
        PrimaryButton(
          label: 'Disconnect',
          danger: true,
          icon: Icons.link_off_rounded,
          onPressed: _disconnect,
        ),
      ],
    );
  }
}

/// One-line sync health for the room header. Never claims a sync that did not
/// happen: the remote timestamp only moves after a confirmed Firestore write.
String syncHealthLabel(SyncStatus status) {
  if (!status.isServiceRunning) return 'Sync engine stopped';
  if (!status.isOnline) {
    return 'Offline - the latest state is kept and sent when the connection returns';
  }
  if (!status.isSyncEnabled) return 'Sync paused';
  if (status.isScreenLocked) return 'Locked - sync resumes when you unlock';
  if (!status.hasUsagePermission) {
    return 'Usage access needed for live app tracking';
  }
  if (status.lastSyncedAtMs <= 0) {
    return 'Waiting for the first confirmed sync…';
  }
  final age = DateTime.now().difference(
    DateTime.fromMillisecondsSinceEpoch(status.lastSyncedAtMs),
  );
  if (age.inSeconds > 30) {
    return 'Sync stalled - last confirmed ${Fmt.relative(age)}';
  }
  return 'Last confirmed sync: ${Fmt.relative(age)}';
}
