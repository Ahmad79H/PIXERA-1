import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/models/profile.dart';
import '../../core/theme/colors.dart';
import '../../core/theme/components/material_kit.dart';
import '../../providers.dart';
import 'profile_repository.dart';

/// Profile tab: account card, username claim/change, sign out.
class ProfileTab extends ConsumerStatefulWidget {
  const ProfileTab({super.key});

  @override
  ConsumerState<ProfileTab> createState() => _ProfileTabState();
}

class _ProfileTabState extends ConsumerState<ProfileTab> {
  final TextEditingController _handle = TextEditingController();
  bool _checking = false;
  bool _available = false;
  bool _busy = false;
  String? _error;
  String? _info;
  int _debounceToken = 0;

  @override
  void dispose() {
    _handle.dispose();
    super.dispose();
  }

  Future<void> _onHandleChanged(String value) async {
    final token = ++_debounceToken;
    final validation = UsernameValidator.validate(value);
    if (validation != null) {
      setState(() {
        _error = validation;
        _available = false;
      });
      return;
    }
    setState(() {
      _checking = true;
      _error = null;
    });
    // 350ms debounce before the availability query.
    await Future<void>.delayed(const Duration(milliseconds: 350));
    if (!mounted || token != _debounceToken) return;
    try {
      final available = await ref.read(profileRepositoryProvider).isUsernameAvailable(value);
      if (!mounted || token != _debounceToken) return;
      setState(() {
        _available = available;
        _checking = false;
        _error = available ? null : '@${UsernameValidator.normalize(value)} is already taken.';
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _checking = false;
        _error = 'Could not check that username right now.';
      });
    }
  }

  Future<void> _claim() async {
    final validation = UsernameValidator.validate(_handle.text);
    if (validation != null) {
      setState(() => _error = validation);
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref.read(profileRepositoryProvider).claimUsername(_handle.text);
      if (!mounted) return;
      setState(() => _info = 'Username saved.');
      ref.invalidate(profileProvider);
    } on ProfileException catch (e) {
      setState(() => _error = e.message);
    } catch (_) {
      setState(() => _error = 'Could not save the username.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final auth = ref.watch(authControllerProvider);
    final profile = ref.watch(profileProvider).valueOrNull as UserProfile?;

    return ListView(
      padding: const EdgeInsets.fromLTRB(18, 12, 18, 120),
      children: <Widget>[
        const MonoLabel('Account & unique username'),
        const SizedBox(height: 4),
        Text('Profile',
            style: TextStyle(fontSize: 28, fontWeight: FontWeight.w800, letterSpacing: -0.8, color: palette.ink)),
        const SizedBox(height: 18),
        GlassCard(
          child: Row(
            children: <Widget>[
              CircleAvatar(
                radius: 26,
                backgroundColor: palette.isBrutalist ? palette.accentGradient : palette.accent.withValues(alpha: 0.18),
                foregroundImage: auth.photoUrl == null ? null : NetworkImage(auth.photoUrl!),
                child: Text(
                  ((auth.displayName ?? '').trim().isEmpty
                          ? 'P'
                          : (auth.displayName ?? '').trim())
                      .characters
                      .first
                      .toUpperCase(),
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: palette.ink),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      auth.displayName ?? 'Signed in',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: palette.ink),
                    ),
                    const SizedBox(height: 3),
                    Text(auth.email ?? '',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 12, color: palette.inkSoft)),
                    if (profile?.hasUsername == true) ...<Widget>[
                      const SizedBox(height: 6),
                      StatusPill(label: '@${profile!.username}', color: palette.accent, dense: true),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 18),
        SectionHeader(
          title: profile?.hasUsername == true ? 'Change username' : 'Claim a username',
          subtitle: '3–20 lowercase letters, numbers or underscores',
        ),
        TextField(
          controller: _handle,
          onChanged: _onHandleChanged,
          decoration: InputDecoration(
            hintText: 'your_handle',
            prefixText: '@',
            suffixIcon: _checking
                ? const Padding(
                    padding: EdgeInsets.all(12),
                    child: SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)),
                  )
                : (_available && _handle.text.isNotEmpty
                    ? Icon(Icons.check_circle_rounded, color: palette.positive)
                    : null),
          ),
        ),
        if (_error != null) ...<Widget>[
          const SizedBox(height: 8),
          Text(_error!, style: TextStyle(color: palette.negative, fontSize: 12)),
        ],
        if (_info != null) ...<Widget>[
          const SizedBox(height: 8),
          Text(_info!, style: TextStyle(color: palette.positive, fontSize: 12)),
        ],
        const SizedBox(height: 14),
        PrimaryButton(label: 'Save username', busy: _busy, onPressed: _claim),
        const SizedBox(height: 30),
        OutlinedButton.icon(
          onPressed: () async {
            await ref.read(syncServiceProvider).stop();
            await ref.read(roomSessionProvider.notifier).clear();
            await ref.read(authControllerProvider.notifier).signOut();
          },
          icon: const Icon(Icons.logout_rounded, size: 18),
          label: const Text('Sign out'),
        ),
      ],
    );
  }
}
