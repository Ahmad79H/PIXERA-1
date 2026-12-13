import 'package:flutter/material.dart';

import '../../core/models/telemetry.dart';
import '../../core/theme/colors.dart';
import '../../core/theme/components/material_kit.dart';
import 'partner_health.dart';

/// Explains, in plain words, why the partner's card may be stale.
///
/// The partner's engine publishes its own health with every live slot, so a
/// frozen card can be named instead of guessed: an outdated app, a paused
/// sync, continuous mode off, or a killed engine.
class PartnerEngineCard extends StatelessWidget {
  const PartnerEngineCard({
    super.key,
    required this.health,
    required this.live,
    required this.lastSeenAt,
  });

  final PartnerHealth health;
  final LiveTelemetryPayload? live;
  final DateTime? lastSeenAt;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final payload = live;
    final build = payload?.appVersionCode ?? 0;
    final stale = health.isStale;

    final rows = <Widget>[
      _row(
        context,
        'App build',
        build > 0 ? '$build' : 'unknown (too old to report)',
        valueColor: build > 0 ? palette.ink : palette.warning,
      ),
      _row(
        context,
        'Continuous mode',
        payload == null
            ? 'unknown'
            : payload.liveModeOn
            ? 'on — publishes while the screen is off'
            : 'off — only publishes while awake',
        valueColor:
            payload != null && payload.liveModeOn ? palette.positive : palette.warning,
      ),
      _row(
        context,
        'Last publish',
        lastSeenAt == null
            ? 'never'
            : Fmt.relative(DateTime.now().difference(lastSeenAt!)),
        valueColor: stale ? palette.warning : palette.positive,
      ),
      _row(
        context,
        'Engine restarts',
        (payload?.serviceRestartCount ?? 0) == 0
            ? 'none'
            : '${payload!.serviceRestartCount}',
      ),
      if ((payload?.keepAliveTickAtMs ?? 0) > 0)
        _row(
          context,
          'Keep-alive tick',
          Fmt.relative(
            DateTime.now()
                .difference(
                  DateTime.fromMillisecondsSinceEpoch(payload!.keepAliveTickAtMs),
                ),
          ),
        ),
    ];

    return GlassCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          const MonoLabel('Partner engine'),
          const SizedBox(height: 10),
          ...rows,
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: (stale ? palette.warning : palette.positive).withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Icon(
                  stale
                      ? Icons.warning_amber_rounded
                      : Icons.check_circle_outline_rounded,
                  size: 16,
                  color: stale ? palette.warning : palette.positive,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    stale
                        ? health.message
                        : 'Partner is publishing normally.',
                    style: TextStyle(
                      fontSize: 12,
                      height: 1.45,
                      color: stale ? palette.warning : palette.positive,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _row(
    BuildContext context,
    String label,
    String value, {
    Color? valueColor,
  }) {
    final palette = context.palette;
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          SizedBox(
            width: 118,
            child: Text(
              label,
              style: TextStyle(fontSize: 12, color: palette.inkSoft),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: valueColor ?? palette.ink,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
