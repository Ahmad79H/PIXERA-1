import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/colors.dart';
import '../../core/theme/components/material_kit.dart';
import '../../providers.dart';

/// Gates an auth-requiring screen behind Google Sign-In.
///
/// The Library works signed-out; Focus Room, Profile, sync and updates all come
/// through this gate.
class AuthGate extends ConsumerWidget {
  const AuthGate({super.key, required this.child, this.title, this.message});

  final Widget child;
  final String? title;
  final String? message;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final auth = ref.watch(authControllerProvider);
    if (auth.isSignedIn) return child;
    return SignInPrompt(
      title: title ?? 'Sign in to continue',
      message: message ??
          'Pixora keeps your reading shelf on this device. Signing in with Google unlocks the Focus Room, your profile and software updates.',
    );
  }
}

/// Reusable sign-in card with the DEVELOPER_ERROR guidance baked in.
class SignInPrompt extends ConsumerWidget {
  const SignInPrompt({super.key, required this.title, required this.message, this.compact = false});

  final String title;
  final String message;
  final bool compact;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.palette;
    final auth = ref.watch(authControllerProvider);

    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 28),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          if (!compact) ...<Widget>[
            const SizedBox(height: 12),
            Container(
              width: 64,
              height: 64,
              decoration: BoxDecoration(
                color: palette.isBrutalist ? palette.accentGradient : palette.accent.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(palette.isBrutalist ? 0 : 20),
                border: Border.all(
                  color: palette.isBrutalist ? palette.ink : palette.hairline,
                  width: palette.isBrutalist ? 2 : 1,
                ),
              ),
              child: Icon(Icons.auto_stories_rounded, color: palette.isBrutalist ? palette.ink : palette.accent, size: 30),
            ),
            const SizedBox(height: 20),
          ],
          Text(
            title,
            style: TextStyle(
              fontSize: compact ? 20 : 27,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.5,
              color: palette.ink,
            ),
          ),
          const SizedBox(height: 10),
          Text(
            message,
            style: TextStyle(fontSize: 13.5, height: 1.55, color: palette.inkSoft),
          ),
          const SizedBox(height: 22),
          GlassCard(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Icon(Icons.g_mobiledata_rounded, color: palette.accent, size: 26),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        'Google Sign-In only',
                        style: TextStyle(fontWeight: FontWeight.w800, fontSize: 14, color: palette.ink),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  'Pixora never asks for a password. Your Google account is the only identity, and Focus Room telemetry is end-to-end encrypted before it leaves the device.',
                  style: TextStyle(fontSize: 12.5, height: 1.5, color: palette.inkSoft),
                ),
              ],
            ),
          ),
          const SizedBox(height: 18),
          PrimaryButton(
            label: auth.busy ? 'Signing in…' : 'Continue with Google',
            icon: Icons.login_rounded,
            busy: auth.busy,
            onPressed: () => ref.read(authControllerProvider.notifier).signInWithGoogle(),
          ),
          if (auth.error != null) ...<Widget>[
            const SizedBox(height: 14),
            _ErrorNote(message: auth.error!),
          ],
        ],
      ),
    );
  }
}

class _ErrorNote extends StatelessWidget {
  const _ErrorNote({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: palette.negative.withValues(alpha: palette.isBrutalist ? 0.0 : 0.10),
        borderRadius: BorderRadius.circular(palette.isBrutalist ? 0 : 14),
        border: Border.all(
          color: palette.isBrutalist ? palette.ink : palette.negative.withValues(alpha: 0.4),
          width: palette.isBrutalist ? 2 : 1,
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Icon(Icons.error_outline_rounded, size: 18, color: palette.negative),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              message,
              style: TextStyle(fontSize: 12.5, height: 1.5, color: palette.ink),
            ),
          ),
        ],
      ),
    );
  }
}
