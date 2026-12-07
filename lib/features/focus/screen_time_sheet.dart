import 'package:flutter/material.dart';

import '../../core/models/telemetry.dart';
import '../../core/theme/colors.dart';
import '../../core/theme/components/material_kit.dart';

/// 24h screen-time disclosure with Partner / Your Device segments.
Future<void> showScreenTimeSheet(
  BuildContext context, {
  required String partnerName,
  required UsageHistoryPayload? partner,
  required UsageHistoryPayload? mine,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => _ScreenTimeSheet(partnerName: partnerName, partner: partner, mine: mine),
  );
}

class _ScreenTimeSheet extends StatefulWidget {
  const _ScreenTimeSheet({required this.partnerName, required this.partner, required this.mine});

  final String partnerName;
  final UsageHistoryPayload? partner;
  final UsageHistoryPayload? mine;

  @override
  State<_ScreenTimeSheet> createState() => _ScreenTimeSheetState();
}

class _ScreenTimeSheetState extends State<_ScreenTimeSheet> {
  int _tab = 0;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final usage = _tab == 0 ? widget.partner : widget.mine;
    final apps = (usage?.apps24h.isNotEmpty ?? false) ? usage!.apps24h : (usage?.recentApps ?? const <RecentAppUsage>[]);
    final total = usage?.screenTime24hMs ?? 0;
    final longest = apps.isEmpty ? 1 : apps.first.totalDurationMs.clamp(1, 1 << 62);

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 28),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text('24h screen time',
              style: TextStyle(fontSize: 21, fontWeight: FontWeight.w800, color: palette.ink)),
          const SizedBox(height: 12),
          SegmentedButton<int>(
            segments: <ButtonSegment<int>>[
              ButtonSegment<int>(value: 0, label: Text(widget.partnerName.isEmpty ? 'Partner' : widget.partnerName)),
              const ButtonSegment<int>(value: 1, label: Text('Your device')),
            ],
            selected: <int>{_tab},
            onSelectionChanged: (value) => setState(() => _tab = value.first),
          ),
          const SizedBox(height: 18),
          Row(
            children: <Widget>[
              Expanded(child: StatBlock(label: 'Total', value: Fmt.duration(total))),
              Expanded(child: StatBlock(label: 'Apps', value: '${apps.length}')),
            ],
          ),
          const SizedBox(height: 14),
          if (apps.isEmpty)
            Text('No usage recorded yet today.',
                style: TextStyle(fontSize: 12.5, color: palette.inkSoft))
          else
            Flexible(
              child: ListView.separated(
                shrinkWrap: true,
                itemCount: apps.length,
                separatorBuilder: (_, __) => const SizedBox(height: 10),
                itemBuilder: (context, index) {
                  final app = apps[index];
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Row(
                        children: <Widget>[
                          Expanded(
                            child: Text(
                              app.appLabel.isEmpty ? app.packageName : app.appLabel,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: palette.ink),
                            ),
                          ),
                          Text(Fmt.duration(app.totalDurationMs),
                              style: TextStyle(fontSize: 11.5, color: palette.inkSoft)),
                        ],
                      ),
                      const SizedBox(height: 4),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(palette.isBrutalist ? 0 : 20),
                        child: LinearProgressIndicator(
                          value: (app.totalDurationMs / longest).clamp(0.0, 1.0),
                          minHeight: 5,
                          backgroundColor: palette.backgroundAlt,
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
        ],
      ),
    );
  }
}
