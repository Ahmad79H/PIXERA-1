import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/colors.dart';
import '../../providers.dart';
import '../../services/sync_supervisor.dart';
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

class _FocusScreenState extends ConsumerState<FocusScreen>
    with WidgetsBindingObserver {
  bool _gatePassed = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // Reopening the room must resume live sync within seconds even when the
    // engine died with the process: one idempotent reconcile on open.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) ref.read(syncSupervisorProvider).reconcile(force: true);
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      ref.read(syncSupervisorProvider).reconcile(force: true);
    }
  }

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
