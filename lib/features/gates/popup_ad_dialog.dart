import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/models/release.dart';
import '../../core/theme/colors.dart';
import '../../core/theme/components/material_kit.dart';

/// Publisher broadcast popup, shown at most once per local calendar day.
Future<void> showPopupAdDialog(BuildContext context, PopupAd ad) {
  if (ad.title.trim().isEmpty) return Future<void>.value();
  final palette = AppPaletteScope.of(context);
  return showDialog<void>(
    context: context,
    barrierDismissible: true,
    builder: (dialogContext) {
      return Dialog(
        backgroundColor: palette.card,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(palette.isBrutalist ? 0 : 26),
          side: BorderSide(color: palette.isBrutalist ? palette.ink : palette.hairline, width: palette.isBrutalist ? 3 : 1),
        ),
        child: Padding(
          padding: const EdgeInsets.all(22),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              MonoLabel('From the developer'),
              const SizedBox(height: 10),
              Text(
                ad.title,
                style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: palette.ink, letterSpacing: -0.4),
              ),
              if (ad.message.isNotEmpty) ...<Widget>[
                const SizedBox(height: 10),
                Text(ad.message, style: TextStyle(fontSize: 13, height: 1.55, color: palette.inkSoft)),
              ],
              const SizedBox(height: 20),
              Row(
                children: <Widget>[
                  if (ad.ctaUrl.trim().isNotEmpty)
                    Expanded(
                      child: PrimaryButton(
                        label: ad.ctaLabel.trim().isEmpty ? 'Open link' : ad.ctaLabel,
                        icon: Icons.open_in_new_rounded,
                        onPressed: () {
                          Navigator.of(dialogContext).pop();
                          launchUrl(Uri.parse(ad.ctaUrl.trim()), mode: LaunchMode.externalApplication);
                        },
                      ),
                    ),
                  if (ad.ctaUrl.trim().isNotEmpty) const SizedBox(width: 10),
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => Navigator.of(dialogContext).pop(),
                      child: const Text('Close'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      );
    },
  );
}
