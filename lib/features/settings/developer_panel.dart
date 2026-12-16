import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/models/profile.dart';
import '../../core/theme/colors.dart';
import '../../core/theme/components/material_kit.dart';
import '../../core/version/app_version.dart';
import '../../providers.dart';
import 'profile_repository.dart';
import 'release_repository.dart';

/// Publisher-only panel: gates, broadcast update, popup ad, username registry.
class DeveloperPanelScreen extends ConsumerStatefulWidget {
  const DeveloperPanelScreen({super.key});

  @override
  ConsumerState<DeveloperPanelScreen> createState() => _DeveloperPanelScreenState();
}

class _DeveloperPanelScreenState extends ConsumerState<DeveloperPanelScreen> {
  final _versionCode = TextEditingController(text: '8');
  final _versionName = TextEditingController(text: '6.2.0');
  final _notes = TextEditingController(
    text:
        'Publisher panel for three developers: blocked users are locked out of '
        'the app, every username can be listed and renamed, popup ads have a '
        'daily limit, the engine wakes up four times a day and the app only '
        'runs with every permission granted.',
  );
  final _url = TextEditingController(
    text:
        'https://github.com/Ahmad79H/PIXERA-1/releases/download/'
        'v0.1.2-developer-panel/pixora-app-release.apk',
  );
  final _minSupported = TextEditingController(text: '8');
  final _forceMessage = TextEditingController(
    text: 'Update required: install the newest Pixora build to continue.',
  );
  final _adTitle = TextEditingController();
  final _adMessage = TextEditingController();
  final _adCta = TextEditingController();
  final _adUrl = TextEditingController();
  final _adMaxPerDay = TextEditingController(text: '2');
  final _adMinInterval = TextEditingController(text: '60');
  bool _force = true;
  bool _stopped = false;
  bool _busy = false;
  String? _error;
  String? _info;

  /// Blocked state per uid (null = unknown because the rules hide it).
  final Map<String, bool?> _blocked = <String, bool?>{};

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
      _adMaxPerDay,
      _adMinInterval,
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
      setState(() => _error = _describeError('Publish failed', e));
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
    final maxPerDay = int.tryParse(_adMaxPerDay.text.trim()) ?? 2;
    final minInterval = int.tryParse(_adMinInterval.text.trim()) ?? 0;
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
        maxPerDay: maxPerDay < 0 ? 0 : maxPerDay,
        minIntervalMinutes: minInterval < 0 ? 0 : minInterval,
      );
      setState(() => _info = 'Popup ad published (max $maxPerDay per day).');
    } catch (e) {
      setState(() => _error = _describeError('Publish failed', e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _clearAd() async {
    final uid = ref.read(authControllerProvider).uid;
    if (uid == null) return;
    try {
      await ReleaseRepository().clearPopupAd(uid: uid);
      if (mounted) setState(() => _info = 'Popup ad turned off.');
    } catch (e) {
      if (mounted) setState(() => _error = _describeError('Could not turn it off', e));
    }
  }

  /// Turns the raw Firebase error into something actionable.
  String _describeError(String prefix, Object error) {
    final text = error.toString();
    final denied =
        text.contains('permission-denied') ||
        text.contains('PERMISSION_DENIED') ||
        text.contains('insufficient permissions');
    if (denied) {
      return '$prefix: the Firestore rules rejected this write. Paste the '
          'updated firestore.rules from the repository into the Firebase '
          'console (Firestore → Rules) and publish them.';
    }
    return '$prefix: ${text.split('\n').first}';
  }

  Future<void> _toggleBlocked(UsernameEntry entry) async {
    final repo = ref.read(profileRepositoryProvider);
    final current = _blocked[entry.uid];
    final next = !(current ?? false);
    setState(() => _busy = true);
    try {
      await repo.setBlocked(uid: entry.uid, blocked: next);
      setState(() {
        _blocked[entry.uid] = next;
        _info = '@${entry.username} ${next ? 'blocked' : 'unblocked'}.';
      });
    } catch (e) {
      setState(() => _error = _describeError('Could not update the block', e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _editUsername(UsernameEntry entry) async {
    final result = await showDialog<_UsernameEdit>(
      context: context,
      builder: (context) => _UsernameEditDialog(entry: entry),
    );
    if (result == null) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref.read(profileRepositoryProvider).setUsername(
            uid: entry.uid,
            newUsername: result.username,
            displayName: result.displayName,
          );
      await ref.read(usernamesProvider.notifier).refresh();
      if (mounted) {
        setState(() => _info = '@${entry.username} renamed to @${result.username}.');
      }
    } catch (e) {
      if (mounted) {
        setState(() => _error = e is ProfileExceptionLike
            ? e.message
            : _describeError('Could not rename', e));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _loadBlockedState(List<UsernameEntry> entries) async {
    final repo = ref.read(profileRepositoryProvider);
    for (final entry in entries) {
      if (_blocked.containsKey(entry.uid)) continue;
      final state = await repo.fetchBlockedState(entry.uid);
      if (!mounted) return;
      setState(() => _blocked[entry.uid] = state);
    }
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
          message: 'This panel is restricted to the developer accounts that own the Pixora backend.',
        ),
      );
    }

    final auth = ref.watch(authControllerProvider);
    final usernames = ref.watch(usernamesProvider);
    // Load the block state of the visible rows once.
    if (usernames.entries.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _loadBlockedState(usernames.entries);
      });
    }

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
                Text('Publisher bypass active — update, block and permission gates are skipped for this account.',
                    style: TextStyle(fontSize: 12.5, height: 1.5, color: palette.positive)),
                const SizedBox(height: 10),
                Text(
                  'Developer accounts: ${(AppVersion.publisherEmails.toList()..sort()).join(', ')}',
                  style: TextStyle(fontSize: 11.5, height: 1.5, color: palette.inkSoft),
                ),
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
          TextField(controller: _versionCode, keyboardType: TextInputType.number, decoration: const InputDecoration(hintText: 'Version code (e.g. 8)')),
          const SizedBox(height: 10),
          TextField(controller: _versionName, decoration: const InputDecoration(hintText: 'Version name (e.g. 6.2.0)')),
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
          const SizedBox(height: 10),
          Row(
            children: <Widget>[
              Expanded(
                child: TextField(
                  controller: _adMaxPerDay,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Popups per day',
                    hintText: '2',
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: TextField(
                  controller: _adMinInterval,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Min gap (minutes)',
                    hintText: '60',
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            'The ad is shown at most "popups per day" times per phone, and never '
            'twice inside the "min gap" window.',
            style: TextStyle(fontSize: 11.5, height: 1.5, color: palette.inkSoft),
          ),
          const SizedBox(height: 12),
          PrimaryButton(label: 'Publish popup ad', busy: _busy, onPressed: _publishAd),
          const SizedBox(height: 10),
          OutlinedButton(onPressed: _clearAd, child: const Text('Turn off popup ad')),
          if (_error != null) ...<Widget>[
            const SizedBox(height: 12),
            Text(_error!, style: TextStyle(color: palette.negative, fontSize: 12.5, height: 1.5)),
          ],
          if (_info != null) ...<Widget>[
            const SizedBox(height: 12),
            Text(_info!, style: TextStyle(color: palette.positive, fontSize: 12.5)),
          ],
          const SizedBox(height: 22),
          SectionHeader(
            title: 'Username registry',
            subtitle: 'Every claimed username (${usernames.entries.length} loaded)',
          ),
          if (usernames.loading && usernames.entries.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 20),
              child: Center(child: CircularProgressIndicator(color: palette.accent)),
            )
          else if (usernames.entries.isEmpty)
            Text(
              usernames.error ?? 'No usernames claimed yet.',
              style: TextStyle(fontSize: 12.5, color: palette.inkSoft),
            )
          else
            for (final entry in usernames.entries)
              _UserRow(
                entry: entry,
                blocked: _blocked[entry.uid],
                onEdit: () => _editUsername(entry),
                onToggleBlock: () => _toggleBlocked(entry),
              ),
          if (usernames.hasMore)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: OutlinedButton(
                onPressed: usernames.loading
                    ? null
                    : () => ref.read(usernamesProvider.notifier).loadMore(),
                child: Text(
                  usernames.loading ? 'Loading…' : 'Load more usernames',
                ),
              ),
            ),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            onPressed: () => ref.read(usernamesProvider.notifier).refresh(),
            icon: const Icon(Icons.refresh_rounded, size: 18),
            label: const Text('Refresh registry'),
          ),
        ],
      ),
    );
  }
}

/// Thrown by the repository when a rename is impossible.
typedef ProfileExceptionLike = ProfileException;

class _UserRow extends StatelessWidget {
  const _UserRow({
    required this.entry,
    required this.blocked,
    required this.onEdit,
    required this.onToggleBlock,
  });

  final UsernameEntry entry;
  final bool? blocked;
  final VoidCallback onEdit;
  final VoidCallback onToggleBlock;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final isBlocked = blocked ?? false;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: GlassCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    '@${entry.username}',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w800,
                      color: palette.ink,
                    ),
                  ),
                ),
                if (blocked == null)
                  Tooltip(
                    message: 'Block state hidden by the Firestore rules',
                    child: Icon(Icons.help_outline_rounded, size: 16, color: palette.inkSoft),
                  )
                else
                  StatusPill(
                    label: isBlocked ? 'Blocked' : 'Active',
                    color: isBlocked ? palette.negative : palette.positive,
                    dense: true,
                  ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              '${entry.displayName.isEmpty ? 'no display name' : entry.displayName} · ${entry.uid}',
              style: TextStyle(fontSize: 11.5, color: palette.inkSoft),
            ),
            const SizedBox(height: 8),
            Row(
              children: <Widget>[
                OutlinedButton.icon(
                  onPressed: onEdit,
                  icon: const Icon(Icons.edit_rounded, size: 16),
                  label: const Text('Edit username'),
                ),
                const SizedBox(width: 8),
                OutlinedButton.icon(
                  onPressed: onToggleBlock,
                  icon: Icon(
                    isBlocked ? Icons.lock_open_rounded : Icons.block_rounded,
                    size: 16,
                  ),
                  label: Text(isBlocked ? 'Unblock' : 'Block'),
                  style: isBlocked
                      ? OutlinedButton.styleFrom(foregroundColor: palette.positive)
                      : OutlinedButton.styleFrom(foregroundColor: palette.negative),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// The result of the rename dialog.
class _UsernameEdit {
  const _UsernameEdit({required this.username, required this.displayName});

  final String username;
  final String displayName;
}

class _UsernameEditDialog extends StatefulWidget {
  const _UsernameEditDialog({required this.entry});

  final UsernameEntry entry;

  @override
  State<_UsernameEditDialog> createState() => _UsernameEditDialogState();
}

class _UsernameEditDialogState extends State<_UsernameEditDialog> {
  late final TextEditingController _handle =
      TextEditingController(text: widget.entry.username);
  late final TextEditingController _display =
      TextEditingController(text: widget.entry.displayName);
  String? _error;

  @override
  void dispose() {
    _handle.dispose();
    _display.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return AlertDialog(
      backgroundColor: palette.card,
      title: Text('Edit @${widget.entry.username}',
          style: TextStyle(color: palette.ink, fontWeight: FontWeight.w800)),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          TextField(
            controller: _handle,
            autofocus: true,
            decoration: const InputDecoration(
              labelText: 'Username',
              hintText: 'lowercase letters, numbers, underscore',
            ),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _display,
            decoration: const InputDecoration(labelText: 'Display name'),
          ),
          if (_error != null) ...<Widget>[
            const SizedBox(height: 10),
            Text(_error!, style: TextStyle(color: palette.negative, fontSize: 12)),
          ],
        ],
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () {
            final handle = UsernameValidator.normalize(_handle.text);
            final validation = UsernameValidator.validate(handle);
            if (validation != null) {
              setState(() => _error = validation);
              return;
            }
            Navigator.of(context).pop(
              _UsernameEdit(
                username: handle,
                displayName: _display.text.trim(),
              ),
            );
          },
          child: const Text('Save'),
        ),
      ],
    );
  }
}
