import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/crypto/folio_crypto.dart';
import '../../core/models/room.dart';
import '../../core/models/telemetry.dart';
import '../../core/models/wake.dart';
import '../../core/session/room_session_store.dart';
import '../../providers.dart';
import 'room_repository.dart';

/// Decrypted partner/self telemetry for a room.
class RoomTelemetry {
  const RoomTelemetry({
    this.live = const <String, LiveTelemetryPayload>{},
    this.usage = const <String, UsageHistoryPayload>{},
    this.liveUpdatedAt = const <String, DateTime>{},
  });

  final Map<String, LiveTelemetryPayload> live;
  final Map<String, UsageHistoryPayload> usage;
  final Map<String, DateTime> liveUpdatedAt;
}

final focusRepositoryProvider = Provider<FocusRoomRepository>((ref) => FocusRoomRepository());

final roomProvider = StreamProvider.autoDispose.family<FocusRoom?, String>((ref, code) {
  return ref.watch(focusRepositoryProvider).watchRoom(code);
});

final controlsProvider =
    StreamProvider.autoDispose.family<List<SyncControl>, String>((ref, code) {
  return ref.watch(focusRepositoryProvider).watchControls(code);
});

/// The wake-up requests of a room (one document per member).
final wakeRequestsProvider =
    StreamProvider.autoDispose.family<List<WakeRequest>, String>((ref, code) {
  return ref.watch(focusRepositoryProvider).watchWakeRequests(code);
});

/// Decrypts both live and usage slots for the room.
final telemetryProvider =
    StreamProvider.autoDispose.family<RoomTelemetry, String>((ref, code) {
  final session = ref.watch(roomSessionProvider);
  if (session == null) return Stream<RoomTelemetry>.value(const RoomTelemetry());
  final repo = ref.watch(focusRepositoryProvider);

  final controller = StreamController<RoomTelemetry>();
  final live = <String, LiveTelemetryPayload>{};
  final usage = <String, UsageHistoryPayload>{};
  final stamps = <String, DateTime>{};
  final subs = <StreamSubscription<dynamic>>[];

  void emit() => controller.add(RoomTelemetry(
        live: Map<String, LiveTelemetryPayload>.from(live),
        usage: Map<String, UsageHistoryPayload>.from(usage),
        liveUpdatedAt: Map<String, DateTime>.from(stamps),
      ));

  Future<void> decryptSlot(EncryptedSlot slot, bool isLive) async {
    try {
      final clear = await FolioCrypto.decrypt(slot.enc, code, session.password);
      if (isLive) {
        live[slot.uid] = FolioCrypto.decodeLivePayload(clear);
        if (slot.updatedAt != null) stamps[slot.uid] = slot.updatedAt!;
      } else {
        usage[slot.uid] = FolioCrypto.decodeUsageHistory(clear);
      }
      emit();
    } catch (_) {
      // Corrupt or foreign-key payloads are skipped, never fatal.
      if (isLive) live.remove(slot.uid);
      emit();
    }
  }

  subs.add(repo.watchLiveSlots(code).listen((slots) {
    for (final slot in slots) {
      decryptSlot(slot, true);
    }
  }, onError: (_) {}));
  subs.add(repo.watchUsageSlots(code).listen((slots) {
    for (final slot in slots) {
      decryptSlot(slot, false);
    }
  }, onError: (_) {}));

  controller.onCancel = () async {
    for (final sub in subs) {
      await sub.cancel();
    }
    await controller.close();
  };
  return controller.stream;
});

/// Room lifecycle actions shared by the entry screen and the dashboard.
class FocusController {
  FocusController(this._ref);

  final Ref _ref;

  Future<RoomSession> create(String password, {String? roomCode}) async {
    final repo = _ref.read(focusRepositoryProvider);
    final room = await repo.createRoom(password: password, roomCode: roomCode);
    final session = RoomSession(roomCode: room.roomCode, password: password);
    await _start(session);
    return session;
  }

  Future<RoomSession> join(String roomCode, String password) async {
    final repo = _ref.read(focusRepositoryProvider);
    final room = await repo.joinRoom(roomCode: roomCode, password: password);
    final session = RoomSession(roomCode: room.roomCode, password: password);
    await _start(session);
    return session;
  }

  Future<void> _start(RoomSession session) async {
    await _ref.read(roomSessionProvider.notifier).save(session);
    final auth = _ref.read(authControllerProvider);
    await _ref.read(syncServiceProvider).start(
          roomCode: session.roomCode,
          password: session.password,
          uid: auth.uid ?? '',
        );
  }

  /// Disconnect: stop sync, clear the session, delete slots + room.
  Future<void> disconnect() async {
    final session = _ref.read(roomSessionProvider);
    await _ref.read(syncServiceProvider).stop();
    await _ref.read(roomSessionProvider.notifier).clear();
    if (session == null) return;
    try {
      await _ref.read(focusRepositoryProvider).leaveRoom(session.roomCode);
    } catch (_) {
      // The native durable leave job retries this when connectivity returns.
    }
  }

  Future<void> setSync(String roomCode, String targetUid, List<String> members, bool enabled) async {
    await _ref.read(focusRepositoryProvider).setMemberSync(
          roomCode: roomCode,
          targetUid: targetUid,
          memberUids: members,
          enabled: enabled,
        );
  }
}

final focusControllerProvider = Provider<FocusController>((ref) => FocusController(ref));

/// Static helper for the create-room screen so the code can be regenerated.
String generateRoomCode() => FocusRoomRepository.generateRoomCode();
