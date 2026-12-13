import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/models/profile.dart';
import '../../core/theme/colors.dart';
import '../../core/theme/components/material_kit.dart';
import '../../providers.dart';
import 'release_repository.dart';

/// Publisher-only panel: gates, broadcast update, popup ad, username registry.
class DeveloperPanelScreen extends ConsumerStatefulWidget {
  const DeveloperPanelScreen({super.key});

  @override
  ConsumerState<DeveloperPanelScreen> createState() => _DeveloperPanelScreenState();
}

class _DeveloperPanelScreenState extends ConsumerState<DeveloperPanelScreen> {
  final _versionCode = TextEditingController(text: '7');
  final _versionName = TextEditingController(text: '6.1.0');
  final _notes = TextEditingController(
    text:
        'Background sync reliability: engine health is now visible to your '
        'partner, stale cards explain themselves, and the keep-alive alarm is '
        'un-throttleable.',
  );
  final _url = TextEditingController(
    text:
        'https://github.com/Ahmad79H/PIXERA-1/releases/download/'
        'v0.1.1-partner-diagnostics/pixora-app-release.apk',
  );
  final _minSupported = TextEditingController(text: '7');
  final _forceMessage = TextEditingController(
    text: 'Update required: background sync needs build 7 or newer.',
  );
  final _adTitle = TextEditingController();
  final _adMessage = TextEditingController();
  final _adCta = TextEditingController();
  final _adUrl = TextEditingController();
  bool _force = true;
  bool _stopped = false;
  bool _busy = false;
  String? _error;
  String? _info;

  @override
  void dispose() {
    for (final c in <TextEditingController>[
      _versionCode,
      _versionName,
      _notes,
      _url,
      _minSupported,
      _forceMessage,
      _adTitle,
      _adMessage,
      _adCta,
      _adUrl,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _publishRelease() async {
    final uid = ref.read(authControllerProvider).uid;
    if (uid == null) return;
    final code = int.tryParse(_versionCode.text.trim()) ?? 0;
    if (code <= 0 && !_force && !_stopped) {
      setState(() => _error = 'Enter a version code, or use force update / stop database.');
      return;
    }
    if (!_isValidUrlOrEmpty(_url.text)) {
      setState(() => _error = 'Download URL must start with https:// or be empty.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
      _info = null;
    });
    try {
      await ReleaseRepository().publishRelease(
        uid: uid,
        versionCode: code,
        versionName: _versionName.text,
        downloadUrl: _url.text,
        releaseNotes: _notes.text,
        forceUpdate: _force,
        databaseStopped: _stopped,
        minSupportedVersionCode:
            int.tryParse(_minSupported.text.trim()) ?? 0,
        forceMessage: _forceMessage.text,
      );
      setState(() => _info = 'Release broadcast published.');
    } catch (e) {
      setState(() => _error = 'Publish failed: ${e.toString().split('\n').first}');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _publishAd() async {
    final uid = ref.read(authControllerProvider).uid;
    if (uid == null) return;
    if (_adTitle.text.trim().isEmpty) {
      setState(() => _error = 'Enter a headline for the popup ad.');
      return;
    }
    if (!_isValidUrlOrEmpty(_adUrl.text)) {
      setState(() => _error = 'Action link must start with https:// or be empty.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
      _info = null;
    });
    try {
      await ReleaseRepository().publishPopupAd(
        uid: uid,
        title: _adTitle.text,
        message: _adMessage.text,
        ctaLabel: _adCta.text,
        ctaUrl: _adUrl.text,
      );
      setState(() => _info = 'Popup ad published.');
    } catch (e) {
      setState(() => _error = 'Publish failed: ${e.toString().split('\n').first}');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _clearAd() async {
    final uid = ref.read(authControllerProvider).uid;
    if (uid == null) return;
    await ReleaseRepository().clearPopupAd(uid: uid);
    if (mounted) setState(() => _info = 'Popup ad turned off.');
  }

  static bool _isValidUrlOrEmpty(String raw) {
    final url = raw.trim();
    if (url.isEmpty) return true;
    return url.startsWith('https://') && url.length >= 12 && !url.contains(' ');
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final isPublisher = ref.watch(isPublisherProvider);
    if (!isPublisher) {
      return Scaffold(
        backgroundColor: palette.background,
        appBar: AppBar(title: const Text('Developer panel')),
        body: const EmptyState(
          icon: Icons.lock_outline_rounded,
          title: 'Publisher access only',
          message: 'This panel is restricted to the developer account that owns the Pixora backend.',
        ),
      );
    }

    final auth = ref.watch(authControllerProvider);
    final usernames = ref.watch(usernamesProvider).valueOrNull ?? const <UsernameEntry>[];

    return Scaffold(
      backgroundColor: palette.background,
      appBar: AppBar(
        title: Text('Developer panel', style: TextStyle(fontWeight: FontWeight.w800, color: palette.ink)),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(18, 8, 18, 40),
        children: <Widget>[
          GlassCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                const MonoLabel('App gate status'),
                const SizedBox(height: 8),
                Text('Signed in as ${auth.email ?? 'unknown'}',
                    style: TextStyle(fontSize: 12.5, color: palette.inkSoft)),
                const SizedBox(height: 4),
                Text('Publisher bypass active — update and block gates are skipped for this account.',
                    style: TextStyle(fontSize: 12.5, height: 1.5, color: palette.positive)),
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  onPressed: () async {
                    await ref.read(syncServiceProvider).stop();
                    await ref.read(syncServiceProvider).start(
                          roomCode: ref.read(roomSessionProvider)?.roomCode ?? '',
                          password: ref.read(roomSessionProvider)?.password ?? '',
                          uid: auth.uid ?? '',
                        );
                    if (mounted) setState(() => _info = 'Sync restart requested.');
                  },
                  icon: const Icon(Icons.restart_alt_rounded, size: 18),
                  label: const Text('Resume app & re-enable sync'),
                ),
              ],
            ),
          ),
          const SizedBox(height: 18),
          const SectionHeader(title: 'Broadcast update', subtitle: 'Writes app_config/release'),
          TextField(controller: _versionCode, keyboardType: TextInputType.number, decoration: const InputDecoration(hintText: 'Version code (e.g. 7)')),
          const SizedBox(height: 10),
          TextField(controller: _versionName, decoration: const InputDecoration(hintText: 'Version name (e.g. 7)')),
          const SizedBox(height: 10),
          TextField(controller: _url, decoration: const InputDecoration(hintText: 'https:// download URL (optional)')),
          const SizedBox(height: 10),
          TextField(controller: _notes, maxLines: 3, decoration: const InputDecoration(hintText: 'Release notes / message')),
          const SizedBox(height: 10),
          TextField(
            controller: _minSupported,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(
              hintText: 'Min supported version code (blocks older builds)',
            ),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _forceMessage,
            decoration: const InputDecoration(
              hintText: 'Message shown when an update is mandatory',
            ),
          ),
          const SizedBox(height: 10),
          SwitchListTile(value: _force, onChanged: (v) => setState(() => _force = v), title: const Text('Force update')),
          SwitchListTile(value: _stopped, onChanged: (v) => setState(() => _stopped = v), title: const Text('Stop database access')),
          const SizedBox(height: 6),
          PrimaryButton(label: 'Publish release', busy: _busy, onPressed: _publishRelease),
          const SizedBox(height: 22),
          const SectionHeader(title: 'Popup ad', subtitle: 'Writes app_config/popup_ad'),
          TextField(controller: _adTitle, decoration: const InputDecoration(hintText: 'Headline')),
          const SizedBox(height: 10),
          TextField(controller: _adMessage, maxLines: 3, decoration: const InputDecoration(hintText: 'Message')),
          const SizedBox(height: 10),
          TextField(controller: _adCta, decoration: const InputDecoration(hintText: 'CTA label')),
          const SizedBox(height: 10),
          TextField(controller: _adUrl, decoration: const InputDecoration(hintText: 'https:// CTA URL (optional)')),
          const SizedBox(height: 12),
          PrimaryButton(label: 'Publish popup ad', busy: _busy, onPressed: _publishAd),
          const SizedBox(height: 10),
          OutlinedButton(onPressed: _clearAd, child: const Text('Turn off popup ad')),
          if (_error != null) ...<Widget>[
            const SizedBox(height: 12),
            Text(_error!, style: TextStyle(color: palette.negative, fontSize: 12.5)),
          ],
          if (_info != null) ...<Widget>[
            const SizedBox(height: 12),
            Text(_info!, style: TextStyle(color: palette.positive, fontSize: 12.5)),
          ],
          const SizedBox(height: 22),
          const SectionHeader(title: 'Username registry', subtitle: 'Live claims'),
          if (usernames.isEmpty)
            Text('No usernames claimed yet.', style: TextStyle(fontSize: 12.5, color: palette.inkSoft))
          else
            for (final entry in usernames.take(30))
              ListTile(
                dense: true,
                title: Text('@${entry.username}'),
                subtitle: Text(entry.uid, maxLines: 1, overflow: TextOverflow.ellipsis),
                trailing: TextButton(
                  onPressed: () async {
                    await ref.read(profileRepositoryProvider).setBlocked(uid: entry.uid, blocked: true);
                    if (mounted) setState(() => _info = '@${entry.username} blocked.');
                  },
                  child: const Text('Block'),
                ),
              ),
        ],
      ),
    );
  }
}
