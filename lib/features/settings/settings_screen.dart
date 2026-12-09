import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/colors.dart';
import '../../core/theme/components/material_kit.dart';
import '../../core/version/app_version.dart';
import '../../providers.dart';
import 'updates_screen.dart';

/// Settings tab: appearance, updates, about, support, build version.
class SettingsTab extends ConsumerWidget {
  const SettingsTab({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.palette;
    final mode = ref.watch(themeModeProvider);
    final isPublisher = ref.watch(isPublisherProvider);
    final release = ref.watch(releaseProvider).valueOrNull;
    final appVersion = ref.watch(appVersionProvider);
    final hasUpdate = release != null && release.latestVersionCode > appVersion.versionCode;

    return ListView(
      padding: const EdgeInsets.fromLTRB(18, 12, 18, 120),
      children: <Widget>[
        const MonoLabel('Preferences'),
        const SizedBox(height: 4),
        Text('Settings',
            style: TextStyle(fontSize: 28, fontWeight: FontWeight.w800, letterSpacing: -0.8, color: palette.ink)),
        const SizedBox(height: 18),
        const SectionHeader(title: 'Appearance'),
        SegmentedButton<AppThemeMode>(
          segments: const <ButtonSegment<AppThemeMode>>[
            ButtonSegment<AppThemeMode>(value: AppThemeMode.light, label: Text('Light')),
            ButtonSegment<AppThemeMode>(value: AppThemeMode.dark, label: Text('Dark')),
            ButtonSegment<AppThemeMode>(value: AppThemeMode.brutalist, label: Text('Brutalist')),
            ButtonSegment<AppThemeMode>(value: AppThemeMode.system, label: Text('Auto')),
          ],
          selected: <AppThemeMode>{mode},
          onSelectionChanged: (value) => ref.read(themeModeProvider.notifier).set(value.first),
        ),
        const SizedBox(height: 22),
        const SectionHeader(title: 'App'),
        GlassCard(
          padding: EdgeInsets.zero,
          child: Column(
            children: <Widget>[
              ListTile(
                leading: const Icon(Icons.system_update_alt_rounded),
                title: const Text('Software update'),
                subtitle: Text(hasUpdate ? 'A new build is available' : 'You are on the latest build'),
                trailing: hasUpdate
                    ? StatusPill(label: 'New', color: palette.warning, dense: true)
                    : const Icon(Icons.chevron_right_rounded),
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(builder: (_) => const UpdatesScreen()),
                ),
              ),
              const Divider(height: 1),
              ListTile(
                leading: const Icon(Icons.info_outline_rounded),
                title: const Text('About Pixora'),
                subtitle: const Text('Private reading shelf with an encrypted Focus Room'),
                onTap: () => showAboutDialog(
                  context: context,
                  applicationName: 'Pixora',
                  applicationVersion: appVersion.isKnown
                      ? '${appVersion.versionName} (build ${appVersion.versionCode})'
                      : 'build ${appVersion.versionCode}',
                  children: const <Widget>[
                    Text(
                      'Pixora keeps your library on this device. The Focus Room shares live app activity with one partner, encrypted with AES-256-GCM before it ever leaves your phone.',
                    ),
                  ],
                ),
              ),
              const Divider(height: 1),
              ListTile(
                leading: const Icon(Icons.support_agent_rounded),
                title: const Text('Reach support'),
                subtitle: const Text('Contact the person who shared Pixora with you'),
                onTap: () => ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Please reach out to the developer who shared Pixora with you.')),
                ),
              ),
              const Divider(height: 1),
              ListTile(
                leading: const Icon(Icons.tag_rounded),
                title: const Text('Build version'),
                subtitle: Text(
                  '${appVersion.versionName} · build ${appVersion.versionCode} · com.p7studio.pixora',
                ),
              ),
            ],
          ),
        ),
        if (isPublisher) ...<Widget>[
          const SizedBox(height: 12),
          Text('Publisher account detected — the developer panel is available from the Updates screen.',
              style: TextStyle(fontSize: 12, color: palette.inkSoft)),
        ],
      ],
    );
  }
}
