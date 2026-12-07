import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/models/release.dart';
import '../../core/theme/colors.dart';
import '../../core/theme/components/material_kit.dart';
import '../settings/update_checker.dart';

/// Full-screen gate shown when the installed build is below the owner's
/// minimum supported version (or the database was stopped).
class MandatoryUpdateGate extends StatelessWidget {
  const MandatoryUpdateGate({super.key, required this.release});

  final AppRelease? release;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final hasLink = release != null && release!.downloadUrl.trim().isNotEmpty;
    return Scaffold(
      backgroundColor: palette.background,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(26),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: palette.warning.withValues(alpha: palette.isBrutalist ? 0.0 : 0.14),
                    borderRadius: BorderRadius.circular(palette.isBrutalist ? 0 : 20),
                    border: Border.all(
                      color: palette.isBrutalist ? palette.ink : palette.warning.withValues(alpha: 0.4),
                      width: palette.isBrutalist ? 2 : 1,
                    ),
                  ),
                  child: Icon(Icons.system_update_alt_rounded, color: palette.warning, size: 30),
                ),
                const SizedBox(height: 20),
                Text(
                  'Update required',
                  style: TextStyle(fontSize: 27, fontWeight: FontWeight.w800, letterSpacing: -0.6, color: palette.ink),
                ),
                const SizedBox(height: 12),
                Text(
                  UpdateChecker.effectiveUpdateMessage(release),
                  style: TextStyle(fontSize: 13.5, height: 1.6, color: palette.inkSoft),
                ),
                if (release != null && release!.latestVersionName.isNotEmpty) ...<Widget>[
                  const SizedBox(height: 16),
                  StatusPill(label: 'Version ${release!.latestVersionName}', color: palette.accent, icon: Icons.tag_rounded),
                ],
                const SizedBox(height: 24),
                if (hasLink)
                  PrimaryButton(
                    label: 'Download update',
                    icon: Icons.download_rounded,
                    onPressed: () => launchUrl(Uri.parse(release!.downloadUrl), mode: LaunchMode.externalApplication),
                  ),
                const SizedBox(height: 12),
                GlassCard(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      MonoLabel(hasLink ? 'Download failing?' : 'Direct install'),
                      const SizedBox(height: 8),
                      Text(
                        'Ask the developer for the latest Pixora APK and install it over this version. Your shelf and room data stay on the device.',
                        style: TextStyle(fontSize: 12.5, height: 1.5, color: palette.inkSoft),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
