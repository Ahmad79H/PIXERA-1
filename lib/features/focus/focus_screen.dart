import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/colors.dart';
import '../../providers.dart';
import '../auth/auth_gate.dart';
import 'dashboard.dart';
import 'permission_gate.dart';
import 'room_entry.dart';

/// Focus Room host: sign-in gate → permission gate → entry or dashboard.
class FocusScreen extends ConsumerStatefulWidget {
  const FocusScreen({super.key});

  @override
  ConsumerState<FocusScreen> createState() => _FocusScreenState();
}

class _FocusScreenState extends ConsumerState<FocusScreen> {
  bool _gatePassed = false;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final session = ref.watch(roomSessionProvider);

    return Scaffold(
      backgroundColor: palette.background,
      appBar: AppBar(
        title: Text('Focus Room', style: TextStyle(fontWeight: FontWeight.w800, color: palette.ink)),
        backgroundColor: Colors.transparent,
      ),
      body: SafeArea(
        child: AuthGate(
          title: 'Sign in for the Focus Room',
          message:
              'Focus Rooms are tied to your Google account so the encrypted slots can be attributed to you. The library keeps working without signing in.',
          child: session != null
              ? const Dashboard()
              : (_gatePassed
                  ? const RoomEntry()
                  : PermissionGate(onReady: () => setState(() => _gatePassed = true))),
        ),
      ),
    );
  }
}
