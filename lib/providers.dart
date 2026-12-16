import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'core/models/book.dart';
import 'core/models/profile.dart';
import 'core/models/release.dart';
import 'core/models/telemetry.dart';
import 'core/session/room_session_store.dart';
import 'core/theme/colors.dart';
import 'services/sync_service.dart';
import 'services/sync_supervisor.dart';
import 'features/auth/auth_controller.dart';
import 'features/library/book_database.dart';
import 'features/library/library_controller.dart';
import 'features/settings/profile_repository.dart';
import 'features/settings/release_repository.dart';
import 'features/settings/update_checker.dart';

/// Local persistence (shared_preferences + secure storage).
final sessionStoreProvider = Provider<RoomSessionStore>((ref) => RoomSessionStore());

/// Native sync bridge.
final syncServiceProvider = Provider<SyncService>((ref) => SyncService());

/// Book database + controller.
final bookDatabaseProvider = Provider<BookDatabase>((ref) => BookDatabase());

final libraryControllerProvider =
    StateNotifierProvider<LibraryController, List<Book>>((ref) {
  return LibraryController(ref.watch(bookDatabaseProvider));
});

final shelfStatsProvider = Provider<ShelfStats>((ref) {
  final books = ref.watch(libraryControllerProvider);
  return ShelfStats.fromBooks(books);
});

/// Theme.
final themeModeProvider = StateNotifierProvider<ThemeModeController, AppThemeMode>((ref) {
  final store = ref.watch(sessionStoreProvider);
  return ThemeModeController(store);
});

class ThemeModeController extends StateNotifier<AppThemeMode> {
  ThemeModeController(this._store) : super(AppThemeMode.system) {
    _load();
  }

  final RoomSessionStore _store;

  Future<void> _load() async {
    final mode = await _store.loadThemeMode();
    if (mounted) state = mode;
  }

  Future<void> set(AppThemeMode mode) async {
    state = mode;
    await _store.saveThemeMode(mode);
  }

  AppThemeMode resolveForPlatform(Brightness brightness) {
    if (state != AppThemeMode.system) return state;
    return brightness == Brightness.dark ? AppThemeMode.dark : AppThemeMode.light;
  }
}

/// Auth.
final authControllerProvider =
    StateNotifierProvider<AuthController, AuthState>((ref) => AuthController());

/// Room session in memory (mirrors the persisted one).
final roomSessionProvider =
    StateNotifierProvider<RoomSessionController, RoomSession?>((ref) {
  return RoomSessionController(ref.watch(sessionStoreProvider));
});

class RoomSessionController extends StateNotifier<RoomSession?> {
  RoomSessionController(this._store) : super(null) {
    _load();
  }

  final RoomSessionStore _store;

  Future<void> _load() async {
    final session = await _store.loadSession();
    if (mounted) state = session;
  }

  Future<void> save(RoomSession session) async {
    await _store.saveSession(session);
    state = session;
  }

  Future<void> clear() async {
    await _store.clearSession();
    state = null;
  }
}

/// Live status snapshots from the native engine.
final syncStatusProvider = StreamProvider<SyncStatus>((ref) {
  final service = ref.watch(syncServiceProvider);
  return service.watchStatus();
});

/// The single reconcile watcher.
///
/// A swipe-away kills the Flutter engine; the native FGS usually survives, but
/// if it did not, nothing used to restart it: reopening the room only showed
/// the last persisted documents ("stale") forever. This watcher runs for the
/// whole app lifetime and calls the idempotent [SyncSupervisor.reconcile]:
///  * when the persisted room session finishes loading (app start),
///  * when auth becomes available,
///  * whenever the engine reports itself stopped while a session exists,
///  * on every app resume.
/// It never starts anything when no session exists; Disconnect stays the only
/// destructive path.
final syncSupervisorWatchProvider = Provider<void>((ref) {
  void reconcile({bool force = false}) {
    // Fire-and-forget: reconcile() swallows platform errors and coalesces.
    ref.read(syncSupervisorProvider).reconcile(force: force);
  }

  final lifecycle = _ReconcileLifecycleObserver(() => reconcile(force: true));
  WidgetsBinding.instance.addObserver(lifecycle);
  ref.onDispose(() => WidgetsBinding.instance.removeObserver(lifecycle));

  // App start after session load / session or auth changes.
  ref.listen<RoomSession?>(roomSessionProvider, (previous, next) {
    if (next != null) reconcile(force: true);
  });
  ref.listen(authControllerProvider, (previous, next) {
    if (next.uid != null && previous?.uid != next.uid) reconcile(force: true);
  });

  // Any status snapshot showing a stopped engine triggers a reconcile (the
  // supervisor itself throttles recover attempts).
  ref.listen<AsyncValue<SyncStatus>>(syncStatusProvider, (previous, next) {
    final status = next.valueOrNull;
    final session = ref.read(roomSessionProvider);
    if (session != null && status != null && !status.isServiceRunning) {
      reconcile();
    }
  });

  // Run once immediately for the already-loaded session case.
  reconcile(force: true);
});

class _ReconcileLifecycleObserver with WidgetsBindingObserver {
  _ReconcileLifecycleObserver(this.onResume);

  final void Function() onResume;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) onResume();
  }
}

/// Profile of the signed-in user.
final profileProvider = StreamProvider.autoDispose<Object?>((ref) {
  final auth = ref.watch(authControllerProvider);
  if (auth.uid == null) return Stream<Object?>.value(null);
  final repo = UserProfileRepository();
  return repo.watchProfile(auth.uid!);
});

final profileRepositoryProvider = Provider<UserProfileRepository>((ref) => UserProfileRepository());

/// app_config/release.
final releaseProvider = StreamProvider.autoDispose<AppRelease?>((ref) {
  return ReleaseRepository().watchRelease();
});

final releaseRepositoryProvider = Provider<ReleaseRepository>((ref) => ReleaseRepository());

/// UID cached locally as blocked (fast gate before the server read resolves).
final blockedUidProvider = FutureProvider<String?>((ref) async {
  final store = ref.watch(sessionStoreProvider);
  return store.loadBlockedUid();
});

/// The uid that is blocked right now, or null.
///
/// Two sources, because neither alone is enough:
///  * the native engine owns the block observer and mirrors the decision into
///    the shared preferences (survives a cold start),
///  * the live status snapshot carries it while the app is open.
final effectiveBlockedUidProvider = Provider<String?>((ref) {
  final live = ref.watch(syncStatusProvider).valueOrNull?.blockedUid;
  final cached = ref.watch(blockedUidProvider).valueOrNull;
  return live ?? cached;
});

/// Publisher-only, paginated username registry.
final usernamesProvider =
    StateNotifierProvider<UsernamesController, UsernamesState>((ref) {
  final auth = ref.watch(authControllerProvider);
  final isPublisher = UpdateChecker.isPublisherAccount(
    auth.email,
    verified: auth.emailVerified,
  );
  return UsernamesController(
    ref.watch(profileRepositoryProvider),
    enabled: isPublisher,
  );
});

/// The state of the developer-panel username registry.
class UsernamesState {
  const UsernamesState({
    this.entries = const <UsernameEntry>[],
    this.loading = true,
    this.hasMore = false,
    this.error,
  });

  final List<UsernameEntry> entries;
  final bool loading;
  final bool hasMore;
  final String? error;
}

/// Loads the whole registry, page by page.
///
/// The old implementation took the first 30 documents of a 100-document
/// query, so a busy app simply hid most usernames from the developer.
class UsernamesController extends StateNotifier<UsernamesState> {
  UsernamesController(this._repo, {bool enabled = true})
      : super(
          UsernamesState(
            loading: enabled,
            hasMore: false,
          ),
        ) {
    if (enabled) refresh();
  }

  final UserProfileRepository _repo;

  /// Documents per page.
  static const int pageSize = 200;

  /// Reloads the registry from the beginning.
  Future<void> refresh() async {
    state = const UsernamesState(loading: true, hasMore: false);
    try {
      final page = await _repo.fetchUsernames(limit: pageSize);
      state = UsernamesState(
        entries: page,
        loading: false,
        hasMore: page.length >= pageSize,
      );
    } catch (error) {
      state = UsernamesState(
        loading: false,
        error: 'Could not read the username registry: $error',
      );
    }
  }

  /// Appends the next page.
  Future<void> loadMore() async {
    if (state.loading || !state.hasMore) return;
    final last = state.entries.isEmpty ? null : state.entries.last.username;
    try {
      final page = await _repo.fetchUsernames(
        limit: pageSize,
        startAfterUsername: last,
      );
      state = UsernamesState(
        entries: <UsernameEntry>[...state.entries, ...page],
        loading: false,
        hasMore: page.length >= pageSize,
      );
    } catch (error) {
      state = UsernamesState(
        entries: state.entries,
        loading: false,
        hasMore: state.hasMore,
        error: 'Could not load more usernames: $error',
      );
    }
  }
}

/// Publisher flag (gates the developer panel).
final isPublisherProvider = Provider<bool>((ref) {
  final auth = ref.watch(authControllerProvider);
  return UpdateChecker.isPublisherAccount(auth.email, verified: auth.emailVerified);
});
