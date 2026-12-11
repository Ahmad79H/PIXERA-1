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
  });

  final String title;
  final LiveTelemetryPayload? live;
  final DateTime? updatedAt;
  final bool isPartner;
  final bool syncEnabled;
  final ValueChanged<bool>? onToggleSync;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final payload = live;

    final String stateLabel;
    final Color stateColor;
    if (payload == null) {
      stateLabel = 'Waiting for telemetry';
      stateColor = palette.inkSoft;
    } else if (payload.isScreenLocked && payload.isInCall) {
      stateLabel = 'On call';
      stateColor = palette.accent;
    } else if (payload.isScreenLocked) {
      stateLabel = 'Locked';
      stateColor = palette.inkSoft;
    } else if (payload.syncPaused || !syncEnabled) {
      stateLabel = 'Paused';
      stateColor = palette.warning;
    } else if (!payload.hasUsagePermission) {
      stateLabel = 'Usage access needed';
      stateColor = palette.warning;
    } else {
      stateLabel = 'Unlocked';
      stateColor = palette.positive;
    }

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
                      style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: palette.ink),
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
                : (payload.appLabel.isEmpty ? payload.packageName : payload.appLabel),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: palette.ink),
          ),
          const SizedBox(height: 10),
          Row(
            children: <Widget>[
              Icon(Icons.battery_std_rounded, size: 15, color: palette.inkSoft),
              const SizedBox(width: 4),
              Text(
                (payload?.batteryPercent ?? -1) < 0 ? '--%' : '${payload!.batteryPercent}%',
                style: TextStyle(fontSize: 12, color: palette.inkSoft),
              ),
              if (payload?.isCharging == true) ...<Widget>[
                const SizedBox(width: 4),
                Icon(Icons.bolt_rounded, size: 14, color: palette.positive),
              ],
              const SizedBox(width: 14),
              Icon(Icons.hourglass_bottom_rounded, size: 15, color: palette.inkSoft),
              const SizedBox(width: 4),
              Text(
                Fmt.duration(payload?.screenTime24hMs ?? 0),
                style: TextStyle(fontSize: 12, color: palette.inkSoft),
              ),
              const Spacer(),
              _AgeLabel(
                updatedAt: updatedAt,
                // A locked partner is expected to be silent (zero-wakeup by
                // design); do not paint that as a fault for the first day.
                staleAfter: payload?.isScreenLocked == true
                    ? const Duration(hours: 24)
                    : const Duration(seconds: 60),
              ),
            ],
          ),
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
        ],
      ),
    );
  }
}

/// Relative age that refreshes every second, so a stalled partner is visible
/// immediately instead of freezing at the last Firestore snapshot.
class _AgeLabel extends StatefulWidget {
  const _AgeLabel({
    required this.updatedAt,
  });

  final DateTime? updatedAt;

  /// A partner timestamp older than this is flagged "Stale". Not a constructor
  /// parameter any more: no call site ever varied it, and the analyzer flagged
  /// the unused optional parameter.
  static const Duration staleAfter = Duration(seconds: 60);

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
    if ((oldWidget.updatedAt == null) != (widget.updatedAt == null)) _syncTimer();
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
    final stale = age > _AgeLabel.staleAfter;
    return Text(
      stale ? 'Stale · ${Fmt.relative(age)}' : Fmt.relative(age),
      style: TextStyle(fontSize: 11, color: stale ? palette.warning : palette.inkSoft),
    );
  }
}
