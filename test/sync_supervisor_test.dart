import 'package:flutter_test/flutter_test.dart';
import 'package:pixora/core/session/room_session_store.dart';
import 'package:pixora/services/sync_supervisor.dart';

void main() {
  const session = RoomSession(roomCode: '1234567890', password: 'pw');

  SyncReconcileAction decide({
    RoomSession? session = session,
    String? uid = 'uid_a',
    bool usageAccess = true,
    bool consentAccepted = true,
    bool platformSupported = true,
    bool blocked = false,
    bool mandatoryUpdate = false,
    bool publisher = false,
    bool engineRunning = false,
    bool engineSessionMatches = false,
  }) =>
      decideSyncReconcile(
        session: session,
        uid: uid,
        usageAccess: usageAccess,
        consentAccepted: consentAccepted,
        platformSupported: platformSupported,
        blocked: blocked,
        mandatoryUpdate: mandatoryUpdate,
        publisher: publisher,
        engineRunning: engineRunning,
        engineSessionMatches: engineSessionMatches,
      );

  group('decideSyncReconcile — the swipe-kill stale-room decision', () {
    test('dead engine + valid session + auth + permissions -> recover', () {
      expect(decide(), SyncReconcileAction.recover);
    });

    test('live engine bound to the same room -> none (idempotent)', () {
      expect(
        decide(engineRunning: true, engineSessionMatches: true),
        SyncReconcileAction.none,
      );
    });

    test('live engine bound to another room -> start (rebind)', () {
      expect(
        decide(engineRunning: true, engineSessionMatches: false),
        SyncReconcileAction.start,
      );
    });

    test('no session -> none, never a start', () {
      expect(decide(session: null), SyncReconcileAction.none);
      expect(
        decide(session: const RoomSession(roomCode: '', password: 'pw')),
        SyncReconcileAction.none,
      );
      expect(
        decide(session: const RoomSession(roomCode: '1234567890', password: '')),
        SyncReconcileAction.none,
      );
    });

    test('signed out -> none (never start without auth)', () {
      expect(decide(uid: null), SyncReconcileAction.none);
      expect(decide(uid: ''), SyncReconcileAction.none);
    });

    test('missing usage access or consent -> none', () {
      expect(decide(usageAccess: false), SyncReconcileAction.none);
      expect(decide(consentAccepted: false), SyncReconcileAction.none);
    });

    test('unsupported platform -> none', () {
      expect(decide(platformSupported: false), SyncReconcileAction.none);
    });

    test('blocked user: running engine -> stop, dead engine -> none', () {
      expect(decide(blocked: true, engineRunning: true),
          SyncReconcileAction.stop);
      expect(decide(blocked: true), SyncReconcileAction.none);
    });

    test('mandatory update gates the engine the same way', () {
      expect(decide(mandatoryUpdate: true, engineRunning: true),
          SyncReconcileAction.stop);
      expect(decide(mandatoryUpdate: true), SyncReconcileAction.none);
    });

    test('publisher bypasses the gates but still needs a session', () {
      expect(
        decide(blocked: true, mandatoryUpdate: true, publisher: true),
        SyncReconcileAction.recover,
      );
      expect(
        decide(
          blocked: true,
          mandatoryUpdate: true,
          publisher: true,
          engineRunning: true,
          engineSessionMatches: true,
        ),
        SyncReconcileAction.none,
      );
    });

    test(
        'lock state is not a veto: locked phones still recover '
        '(the native engine handles the locked state itself)', () {
      // There is intentionally no `locked` parameter; the decision must be
      // identical regardless of device lock state, and a stopped engine on a
      // locked phone must recover so the locked flush + presence ladder run.
      expect(decide(engineRunning: false), SyncReconcileAction.recover);
    });
  });
}