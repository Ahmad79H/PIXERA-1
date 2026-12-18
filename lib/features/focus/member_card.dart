import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/models/telemetry.dart';
import '../../core/theme/colors.dart';
import '../../core/theme/components/material_kit.dart';

/// Partner or self telemetry card with a stale marker after 60 seconds.
class MemberCard extends StatelessWidget {
  const MemberCard({
    super.key,
    required this.title,
    required this.live,
    required this.updatedAt,
    this.isPartner = false,
    this.syncEnabled = true,
    this.onToggleSync,
    this.engineMeta,
    this.staleNotice,
    this.wakeLabel,
    this.onWake,
    this.wakeBusy = false,
  });

  final String title;
  final LiveTelemetryPayload? live;
  final DateTime? updatedAt;
  final bool isPartner;
  final bool syncEnabled;
  final ValueChanged<bool>? onToggleSync;

  /// One-line engine summary, e.g. "Build 7 · continuous mode on".
  final String? engineMeta;

  /// Why the card is stale. Shown only while the data is stale.
  final String? staleNotice;

  /// Label of the wake-up button, e.g. "Wake partner".
  final String? wakeLabel;

  /// Called when the wake-up button is pressed.
  final VoidCallback? onWake;

  /// True while the wake-up request is in flight.
  final bool wakeBusy;

  static const Duration staleAfter = Duration(seconds: 60);

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final payload = live;
    final state = memberPresenceState(payload, syncEnabled: syncEnabled);
    final stateLabel = state.label;
    final stateColor = switch (state) {
      MemberPresenceState.waiting ||
      MemberPresenceState.locked => palette.inkSoft,
      MemberPresenceState.onCall => palette.accent,
      MemberPresenceState.paused ||
      MemberPresenceState.permissionNeeded => palette.warning,
      MemberPresenceState.unlocked => palette.positive,
    };

    return GlassCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    MonoLabel(isPartner ? 'Partner' : 'You'),
                    const SizedBox(height: 3),
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                        color: palette.ink,
                      ),
                    ),
                  ],
                ),
              ),
              StatusPill(label: stateLabel, color: stateColor, dense: true),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            payload == null
                ? 'No encrypted slot yet'
                : (payload.appLabel.isEmpty
                      ? payload.packageName
                      : payload.appLabel),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w700,
              color: palette.ink,
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: <Widget>[
              Icon(Icons.battery_std_rounded, size: 15, color: palette.inkSoft),
              const SizedBox(width: 4),
              Text(
                (payload?.batteryPercent ?? -1) < 0
                    ? '--%'
                    : '${payload!.batteryPercent}%',
                style: TextStyle(fontSize: 12, color: palette.inkSoft),
              ),
              if (payload?.isCharging == true) ...<Widget>[
                const SizedBox(width: 4),
                Icon(Icons.bolt_rounded, size: 14, color: palette.positive),
              ],
              const SizedBox(width: 14),
              Icon(
                Icons.hourglass_bottom_rounded,
                size: 15,
                color: palette.inkSoft,
              ),
              const SizedBox(width: 4),
              Text(
                Fmt.duration(payload?.screenTime24hMs ?? 0),
                style: TextStyle(fontSize: 12, color: palette.inkSoft),
              ),
              const Spacer(),
              Flexible(
                child: _AgeLabel(updatedAt: updatedAt, isSelf: !isPartner),
              ),
            ],
          ),
          if (engineMeta != null) ...<Widget>[
            const SizedBox(height: 6),
            Text(
              engineMeta!,
              style: TextStyle(fontSize: 11, color: palette.inkSoft),
            ),
          ],
          if (staleNotice != null) ...<Widget>[
            const SizedBox(height: 8),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Icon(
                  Icons.warning_amber_rounded,
                  size: 14,
                  color: palette.warning,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    staleNotice!,
                    style: TextStyle(
                      fontSize: 11.5,
                      height: 1.4,
                      color: palette.warning,
                    ),
                  ),
                ),
              ],
            ),
          ],
          if (onToggleSync != null) ...<Widget>[
            const SizedBox(height: 6),
            Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    isPartner ? "Partner's sync" : 'My sync',
                    style: TextStyle(fontSize: 12, color: palette.inkSoft),
                  ),
                ),
                Switch(value: syncEnabled, onChanged: onToggleSync),
              ],
            ),
          ],
          if (wakeLabel != null && onWake != null) ...<Widget>[
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: wakeBusy ? null : onWake,
              icon: wakeBusy
                  ? const SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.alarm_on_rounded, size: 17),
              label: Text(wakeLabel!),
              style: OutlinedButton.styleFrom(
                foregroundColor: palette.accent,
                side: BorderSide(color: palette.accent.withValues(alpha: 0.5)),
                minimumSize: const Size(0, 38),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Relative age that refreshes every second, so a stalled partner is visible
/// immediately instead of freezing at the last Firestore snapshot.
class _AgeLabel extends StatefulWidget {
  const _AgeLabel({required this.updatedAt, required this.isSelf});

  final DateTime? updatedAt;
  final bool isSelf;

  @override
  State<_AgeLabel> createState() => _AgeLabelState();
}

class _AgeLabelState extends State<_AgeLabel> {
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _syncTimer();
  }

  @override
  void didUpdateWidget(covariant _AgeLabel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if ((oldWidget.updatedAt == null) != (widget.updatedAt == null)) {
      _syncTimer();
    }
  }

  void _syncTimer() {
    if (widget.updatedAt == null) {
      _timer?.cancel();
      _timer = null;
      return;
    }
    _timer ??= Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final at = widget.updatedAt;
    if (at == null) return const SizedBox.shrink();
    final palette = context.palette;
    final age = DateTime.now().difference(at);
    final stale = age > MemberCard.staleAfter;
    final ageLabel = Fmt.relative(age);
    return Text(
      widget.isSelf
          ? 'Last presence: $ageLabel'
          : stale
          ? 'Stale · $ageLabel'
          : ageLabel,
      textAlign: TextAlign.end,
      style: TextStyle(
        fontSize: 11,
        color: stale && !widget.isSelf ? palette.warning : palette.inkSoft,
      ),
    );
  }
}

enum MemberPresenceState {
  waiting,
  onCall,
  locked,
  paused,
  permissionNeeded,
  unlocked,
}

/// Locked is neutral, not stale: the native beacon uses slow, inexact alarms.
MemberPresenceState memberPresenceState(
  LiveTelemetryPayload? payload, {
  required bool syncEnabled,
}) {
  if (payload == null) return MemberPresenceState.waiting;
  if (payload.isScreenLocked && payload.isInCall) {
    return MemberPresenceState.onCall;
  }
  if (payload.isScreenLocked) return MemberPresenceState.locked;
  if (payload.syncPaused || !syncEnabled) return MemberPresenceState.paused;
  if (!payload.hasUsagePermission) return MemberPresenceState.permissionNeeded;
  return MemberPresenceState.unlocked;
}

extension on MemberPresenceState {
  String get label => switch (this) {
    MemberPresenceState.waiting => 'Waiting for telemetry',
    MemberPresenceState.onCall => 'On call',
    MemberPresenceState.locked => 'Locked',
    MemberPresenceState.paused => 'Paused',
    MemberPresenceState.permissionNeeded => 'Usage access needed',
    MemberPresenceState.unlocked => 'Unlocked',
  };
}
