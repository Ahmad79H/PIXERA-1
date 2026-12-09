import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/models/release.dart';
import '../../core/theme/colors.dart';
import '../../core/version/app_version.dart';
import '../../core/theme/components/material_kit.dart';
import '../../providers.dart';
import 'developer_panel.dart';
import 'release_repository.dart';
import 'update_checker.dart';

/// Software update screen: current build, check button, update card.
class UpdatesScreen extends ConsumerStatefulWidget {
  const UpdatesScreen({super.key});

  @override
  ConsumerState<UpdatesScreen> createState() => _UpdatesScreenState();
}

class _UpdatesScreenState extends ConsumerState<UpdatesScreen> {
  bool _busy = false;
  AppRelease? _fetched;

  Future<void> _check() async {
    setState(() => _busy = true);
    final release = await ReleaseRepository().fetchRelease();
    if (!mounted) return;
    setState(() {
      _fetched = release;
      _busy = false;
    });
    final store = ref.read(sessionStoreProvider);
    await store.saveCachedRelease(release);
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final streamed = ref.watch(releaseProvider).valueOrNull;
    final release = _fetched ?? streamed;
    // Real installed build, shared with the app-level update gate.
    final appVersion = ref.watch(appVersionProvider);
    final currentVersionCode = appVersion.versionCode;
    final state = UpdateChecker.resolve(currentVersionCode: currentVersionCode, release: release);
    final isPublisher = ref.watch(isPublisherProvider);

    return ListView(
      padding: const EdgeInsets.fromLTRB(18, 12, 18, 100),
      children: <Widget>[
        const MonoLabel('Version check & release notes'),
        const SizedBox(height: 4),
        Text('Updates',
            style: TextStyle(fontSize: 28, fontWeight: FontWeight.w800, letterSpacing: -0.8, color: palette.ink)),
        const SizedBox(height: 18),
        GlassCard(
          child: Row(
            children: <Widget>[
              Expanded(
                child: StatBlock(
                  label: 'Installed build',
                  value: appVersion.isKnown
                      ? '$currentVersionCode'
                      : '$currentVersionCode (fallback)',
                ),
              ),
              Expanded(
                child: StatBlock(
                  label: 'Status',
                  value: state.hasUpdate ? 'Update ready' : 'Up to date',
                  color: state.hasUpdate ? palette.warning : palette.positive,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        PrimaryButton(label: 'Check for updates', busy: _busy, onPressed: _check),
        if (state.hasUpdate && state.release != null) ...<Widget>[
          const SizedBox(height: 16),
          GlassCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Expanded(
                      child: Text('Version ${state.release!.latestVersionName}',
                          style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: palette.ink)),
                    ),
                    StatusPill(
                      label: UpdateChecker.isMandatoryUpdate(currentVersionCode, state.release)
                          ? 'Required'
                          : 'Optional',
                      color: palette.warning,
                      dense: true,
                    ),
                  ],
                ),
                if (state.release!.releaseNotes.isNotEmpty) ...<Widget>[
                  const SizedBox(height: 10),
                  Text(state.release!.releaseNotes,
                      style: TextStyle(fontSize: 12.5, height: 1.55, color: palette.inkSoft)),
                ],
                if (state.release!.hasDownload) ...<Widget>[
                  const SizedBox(height: 14),
                  PrimaryButton(
                    label: 'Download update',
                    icon: Icons.download_rounded,
                    onPressed: () => launchUrl(
                      Uri.parse(state.release!.downloadUrl),
                      mode: LaunchMode.externalApplication,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
        if (isPublisher) ...<Widget>[
          const SizedBox(height: 16),
          OutlinedButton.icon(
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => const DeveloperPanelScreen()),
            ),
            icon: const Icon(Icons.construction_rounded, size: 18),
            label: const Text('Open developer panel'),
          ),
        ],
      ],
    );
  }
}
