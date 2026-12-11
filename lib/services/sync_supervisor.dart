import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/session/room_session_store.dart';
import '../core/version/app_version.dart';
import '../features/settings/update_checker.dart';
import '../providers.dart';

/// What the supervisor decided to do for one reconcile pass.
enum SyncReconcileAction { none, start, recover, stop }

/// Pure decision function: session + auth + permissions + gate + engine status
/// -> one action. Deliberately device-free so it can be unit tested.
///
/// Lock state is NOT an input: starting while locked is allowed. The native
/// engine detects the lock itself, keeps its zero-wakeup locked mode and does
/// one locked flush; refusing to (re)start while locked caused the stale room.
SyncReconcileAction decideSyncReconcile({
  required RoomSession? session,
  required String? uid,
  required bool usageAccess,
  required bool consentAccepted,
  required bool platformSupported,
  bool blocked = false,
  bool mandatoryUpdate = false,
  bool publisher = false,
  bool engineRunning = false,
  bool engineSessionMatches = false,
}) {
  if (!platformSupported) return SyncReconcileAction.none;
  if (session == null ||
      session.roomCode.isEmpty ||
      session.password.isEmpty) {
    return SyncReconcileAction.none;
  }
  if (uid == null || uid.isEmpty) return SyncReconcileAction.none;
  // A gated session (blocked user / mandatory update) must not keep syncing,
  // but this path never deletes the room: Disconnect stays the only
  // destructive action and stop() only halts the local engine.
  final gated = !publisher && (blocked || mandatoryUpdate);
  if (gated) {
    return engineRunning ? SyncReconcileAction.stop : SyncReconcileAction.none;
  }
  if (!consentAccepted) return SyncReconcileAction.none;
  if (!usageAccess) return SyncReconcileAction.none;
  if (engineRunning && engineSessionMatches) return SyncReconcileAction.none;
  // Engine alive but bound to a different/unknown room: rebind via the
  // idempotent start. Engine dead: recover resumes it from the native
  // persisted session; start() is the fallback if that path fails.
  return engineRunning ? SyncReconcileAction.start : SyncReconcileAction.recover;
}

/// Result of one reconcile attempt, surfaced to the dashboard.
class SyncReconcileOutcome {
  const SyncReconcileOutcome(this.action, this.engineRunning);

  final SyncReconcileAction action;
  final bool engineRunning;
}

/// One idempotent reconcile path used everywhere: app start after the session
/// loads, Focus screen open/resume, room dashboard open, and whenever a status
/// snapshot shows the engine stopped.
///
/// It never disconnects, never deletes the room and never re-joins: it only
/// (re)starts or recovers the native engine for the existing session.
class SyncSupervisor {
  SyncSupervisor(this._ref);

  final Ref _ref;
  Future<SyncReconcileOutcome>? _inFlight;
  SyncReconcileOutcome? _lastOutcome;
  DateTime? _lastRecoverAttemptAt;

  /// Minimum spacing between reconcile passes (recover attempts included) so
  /// lifecycle churn cannot hot-loop the engine. Manual Resume passes [force].
  static const Duration recoverCooldown = Duration(seconds: 5);

  /// Coalesces concurrent triggers into a single pass.
  Future<SyncReconcileOutcome> reconcile({bool force = false}) {
    final existing = _inFlight;
    if (existing != null) return existing;
    final last = _lastOutcome;
    if (!force &&
        last != null &&
        _lastRecoverAttemptAt != null &&
        DateTime.now().difference(_lastRecoverAttemptAt!) < recoverCooldown) {
      // Throttled: report the last known outcome without touching the engine.
      return Future<SyncReconcileOutcome>.value(last);
    }
    final future = _reconcileOnce(force: force);
    _inFlight = future;
    return future.then((outcome) {
      _lastOutcome = outcome;
      if (identical(_inFlight, future)) _inFlight = null;
      return outcome;
    }, onError: (Object error, StackTrace stack) {
      if (identical(_inFlight, future)) _inFlight = null;
      Error.throwWithStackTrace(error, stack);
    });
  }

  Future<SyncReconcileOutcome> _reconcileOnce({required bool force}) async {
    _lastRecoverAttemptAt = DateTime.now();
    final service = _ref.read(syncServiceProvider);
    if (!service.isPlatformSupported) {
      return const SyncReconcileOutcome(SyncReconcileAction.none, false);
    }
    final session = _ref.read(roomSessionProvider);
    final auth = _ref.read(authControllerProvider);

    final usage = await service.hasUsageAccess();
    final consent = await _ref.read(sessionStoreProvider).getConsentAccepted();
    final store = _ref.read(sessionStoreProvider);
    final blockedUid = await store.loadBlockedUid();
    final publisher = UpdateChecker.isPublisherAccount(
      auth.email,
      verified: auth.emailVerified,
    );
    final release = _ref.read(releaseProvider).valueOrNull;
    final mandatory = UpdateChecker.isMandatoryUpdate(
      _ref.read(appVersionProvider).versionCode,
      release,
    );
    final status = await service.getStatus();
    final nativeRoom = status.roomCode;
    final matches = nativeRoom.isNotEmpty && nativeRoom == session?.roomCode;

    final action = decideSyncReconcile(
      session: session,
      uid: auth.uid,
      usageAccess: usage,
      consentAccepted: consent,
      platformSupported: true,
      blocked: blockedUid != null && blockedUid == auth.uid,
      mandatoryUpdate: mandatory,
      publisher: publisher,
      engineRunning: status.isServiceRunning,
      engineSessionMatches: matches,
    );

    switch (action) {
      case SyncReconcileAction.none:
        return SyncReconcileOutcome(action, status.isServiceRunning);
      case SyncReconcileAction.stop:
        // Gate closed: halt the reconcile, nothing more. We deliberately do
        // NOT call service.stop(): that is the Disconnect path (it queues the
        // durable room-leave job). The native engine enforces the same gates
        // itself (release/block observers -> stopAndTeardown), and the Dart
        // gates render above the shell so the user cannot bypass them.
        return const SyncReconcileOutcome(SyncReconcileAction.stop, false);
      case SyncReconcileAction.start:
        final ok = await service.start(
          roomCode: session!.roomCode,
          password: session.password,
          uid: auth.uid!,
        );
        return SyncReconcileOutcome(action, ok || status.isServiceRunning);
      case SyncReconcileAction.recover:
        // Recover resumes from the native persisted session without needing
        // the password from Dart; if that path fails, fall back to a full
        // (idempotent) start with the Dart session.
        final recovered = await service.recover();
        var running = status.isServiceRunning;
        if (recovered) {
          // Poll briefly for the freshly created service to publish its
          // running snapshot instead of trusting the intent dispatch alone.
          final deadline = DateTime.now().add(const Duration(seconds: 4));
          while (DateTime.now().isBefore(deadline)) {
            await Future<void>.delayed(const Duration(milliseconds: 400));
            final after = await service.getStatus();
            if (after.isServiceRunning) {
              running = true;
              break;
            }
          }
        }
        if (!running && session != null && auth.uid != null) {
          final started = await service.start(
            roomCode: session.roomCode,
            password: session.password,
            uid: auth.uid!,
          );
          running = started || running;
        }
        return SyncReconcileOutcome(action, running);
    }
  }
}

final syncSupervisorProvider = Provider<SyncSupervisor>(
  (ref) => SyncSupervisor(ref),
);