import 'package:flutter/material.dart';

import '../../core/theme/colors.dart';
import '../../core/theme/components/material_kit.dart';

/// Full-screen gate for accounts blocked by the publisher.
class BlockedGate extends StatelessWidget {
  const BlockedGate({super.key, required this.onSignOut});

  final VoidCallback onSignOut;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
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
                Icon(Icons.block_rounded, color: palette.negative, size: 38),
                const SizedBox(height: 18),
                Text(
                  'Access suspended',
                  style: TextStyle(fontSize: 26, fontWeight: FontWeight.w800, letterSpacing: -0.6, color: palette.ink),
                ),
                const SizedBox(height: 12),
                Text(
                  'This account can no longer use Pixora. If you believe this is a mistake, contact the developer who shared the app with you.',
                  style: TextStyle(fontSize: 13.5, height: 1.6, color: palette.inkSoft),
                ),
                const SizedBox(height: 22),
                PrimaryButton(label: 'Sign out', icon: Icons.logout_rounded, onPressed: onSignOut),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
