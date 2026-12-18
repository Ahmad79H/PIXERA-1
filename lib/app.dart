import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'core/models/release.dart';
import 'core/session/room_session_store.dart';
import 'core/theme/colors.dart';
import 'core/theme/theme.dart';
import 'core/version/app_version.dart';
import 'features/auth/auth_gate.dart';
import 'features/gates/app_permissions.dart';
import 'features/gates/blocked_gate.dart';
import 'features/gates/mandatory_update_gate.dart';
import 'features/gates/permissions_gate.dart';
import 'features/gates/popup_ad_dialog.dart';
import 'features/library/library_screen.dart';
import 'features/settings/profile_screen.dart';
import 'features/settings/release_repository.dart';
import 'features/settings/settings_screen.dart';
import 'features/settings/update_checker.dart';
import 'providers.dart';

/// Root widget: theme + gates + shell.
class PixoraApp extends ConsumerStatefulWidget {
  const PixoraApp({super.key});

  @override
  ConsumerState<PixoraApp> createState() => _PixoraAppState();
}

class _PixoraAppState extends ConsumerState<PixoraApp> with WidgetsBindingObserver {
  bool _popupInFlight = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // Arm the reconcile sentinel for the whole app lifetime: it resumes the
    // native engine after session load, auth, resumed lifecycle and any
    // stopped status snapshot (the swipe-away stale-room fix).
    ref.read(syncSupervisorWatchProvider);
    WidgetsBinding.instance.addPostFrameCallback((_) => _maybeShowPopup());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // The popup ad may be shown up to N times per day, so every foreground
    // moment is a chance to show it again.
    if (state == AppLifecycleState.resumed) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _maybeShowPopup());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Future<void> _maybeShowPopup() async {
    if (_popupInFlight || !mounted) return;
    _popupInFlight = true;
    // Runs from a post-frame callback: any throw here is an unhandled async
    // error and would surface as a blank screen, so everything is guarded.
    try {
      final auth = ref.read(authControllerProvider);
      // Never interrupt a blocked account.
      final blocked = ref.read(effectiveBlockedUidProvider);
      if (blocked != null && blocked == auth.uid) return;
      final store = ref.read(sessionStoreProvider);
      final ad = await ReleaseRepository().watchPopupAd().first.timeout(
            const Duration(seconds: 4),
            onTimeout: () => null,
          );
      final today = RoomSessionStore.localDayKey();
      final shownToday = await store.loadPopupShowCount(today);
      final lastShownAtMs = await store.loadPopupLastShownAtMs();
      final nowMs = DateTime.now().millisecondsSinceEpoch;
      final shouldShow = UpdateChecker.shouldShowPopup(
        ad: ad is PopupAd ? ad : null,
        shownToday: shownToday,
        lastShownAtMs: lastShownAtMs,
        nowMs: nowMs,
      );
      if (!shouldShow || !mounted) return;
      await store.savePopupShowCount(today, shownToday + 1);
      await store.savePopupLastShownAtMs(nowMs);
      if (!mounted) return;
      await showPopupAdDialog(context, ad is PopupAd ? ad : PopupAd.empty);
    } catch (error) {
      if (kDebugMode) debugPrint('Popup ad check skipped: $error');
    } finally {
      _popupInFlight = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final themeMode = ref.watch(themeModeProvider);
    final brightness = MediaQuery.maybePlatformBrightnessOf(context) ?? Brightness.light;
    final palette = AppTheme.paletteFor(themeMode, platformBrightness: brightness);

    return MaterialApp(
      title: 'Pixora',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.build(themeMode, platformBrightness: brightness),
      builder: (context, child) {
        return AppPaletteScope(
          palette: palette,
          child: ScrollConfiguration(
            behavior: const _NoGlowScrollBehavior(),
            child: child ?? const SizedBox.shrink(),
          ),
        );
      },
      home: const _AppGates(child: AppShell()),
    );
  }
}

class _NoGlowScrollBehavior extends ScrollBehavior {
  const _NoGlowScrollBehavior();

  @override
  Widget buildOverscrollIndicator(BuildContext context, Widget child, ScrollableDetails details) {
    return child;
  }
}

/// Applies the mandatory-update and blocked-access gates above the shell.
class _AppGates extends ConsumerWidget {
  const _AppGates({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isPublisher = ref.watch(isPublisherProvider);
    final release = ref.watch(releaseProvider).valueOrNull;
    final auth = ref.watch(authControllerProvider);
    // Real installed build number, not a hardcoded literal.
    final currentVersion = ref.watch(appVersionProvider).versionCode;

    if (UpdateChecker.isMandatoryUpdate(currentVersion, release) && !isPublisher) {
      return MandatoryUpdateGate(release: release);
    }

    if (!isPublisher && auth.isSignedIn) {
      // valueOrNull matters: comparing the AsyncValue itself to a uid always
      // evaluated false, so the gate silently never triggered.
      final blocked = ref.watch(effectiveBlockedUidProvider);
      if (blocked != null && blocked == auth.uid) {
        return BlockedGate(onSignOut: () => ref.read(authControllerProvider.notifier).signOut());
      }
      // Permissions are NOT a gate any more. A missing usage-access grant
      // must never lock the user out of the app: that dead end is what left a
      // partner's phone silent for hours. The shell shows a banner instead.
    }
    return child;
  }
}

/// The signed-in/out shell with bottom navigation.
class AppShell extends ConsumerStatefulWidget {
  const AppShell({super.key});

  @override
  ConsumerState<AppShell> createState() => _AppShellState();
}

class _AppShellState extends ConsumerState<AppShell> with WidgetsBindingObserver {
  int _index = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      ref.invalidate(blockedUidProvider);
      // Permissions can change in the system settings while we were away.
      ref.read(appPermissionsProvider.notifier).refresh();
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final pages = <Widget>[
      const LibraryScreen(),
      const AuthGate(child: ProfileTab()),
      const SettingsTab(),
    ];

    return PopScope(
      canPop: _index == 0,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _index != 0) setState(() => _index = 0);
      },
      child: Scaffold(
        backgroundColor: palette.background,
        extendBody: true,
        body: SafeArea(
          bottom: false,
          child: Column(
            children: <Widget>[
              // The permission banner never blocks the app: it says what is
              // missing and offers the fix, then gets out of the way.
              const PermissionBanner(),
              Expanded(
                child: IndexedStack(index: _index, children: pages),
              ),
            ],
          ),
        ),
        bottomNavigationBar: _BottomBar(
          index: _index,
          onChanged: (i) => setState(() => _index = i),
        ),
      ),
    );
  }
}

class _BottomBar extends StatelessWidget {
  const _BottomBar({required this.index, required this.onChanged});

  final int index;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final items = const <({IconData icon, String label})>[
      (icon: Icons.menu_book_rounded, label: 'Shelf'),
      (icon: Icons.person_rounded, label: 'Profile'),
      (icon: Icons.tune_rounded, label: 'Settings'),
    ];
    return Container(
      margin: EdgeInsets.fromLTRB(16, 0, 16, 16 + MediaQuery.of(context).padding.bottom * 0.2),
      decoration: BoxDecoration(
        color: palette.card,
        borderRadius: BorderRadius.circular(palette.isBrutalist ? 0 : 26),
        border: Border.all(
          color: palette.isBrutalist ? palette.ink : palette.hairline,
          width: palette.isBrutalist ? 2 : 1,
        ),
        boxShadow: palette.isBrutalist
            ? const <BoxShadow>[]
            : <BoxShadow>[
                BoxShadow(
                  color: palette.ink.withValues(alpha: 0.10),
                  blurRadius: 26,
                  offset: const Offset(0, 12),
                ),
              ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(palette.isBrutalist ? 0 : 26),
        child: NavigationBarTheme(
          data: NavigationBarThemeData(
            height: 64,
            backgroundColor: Colors.transparent,
            indicatorColor: palette.isBrutalist
                ? palette.accentGradient
                : palette.accent.withValues(alpha: 0.14),
            labelTextStyle: WidgetStateProperty.all(
              TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: palette.ink,
                letterSpacing: palette.isBrutalist ? 1.2 : 0.2,
              ),
            ),
          ),
          child: NavigationBar(
            selectedIndex: index,
            onDestinationSelected: onChanged,
            labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
            destinations: <Widget>[
              for (final item in items)
                NavigationDestination(
                  icon: Icon(item.icon, color: palette.inkSoft),
                  selectedIcon: Icon(item.icon, color: palette.ink),
                  label: item.label,
                ),
            ],
          ),
        ),
      ),
    );
  }
}
