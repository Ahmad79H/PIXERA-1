import 'package:flutter_test/flutter_test.dart';
import 'package:pixora/core/session/room_session_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  group('popup ad counter', () {
    test('starts at zero and counts up', () async {
      final RoomSessionStore store = RoomSessionStore();
      expect(await store.loadPopupShowCount('2026-12-16'), 0);
      await store.savePopupShowCount('2026-12-16', 1);
      expect(await store.loadPopupShowCount('2026-12-16'), 1);
      await store.savePopupShowCount('2026-12-16', 2);
      expect(await store.loadPopupShowCount('2026-12-16'), 2);
    });

    test('a new day starts from zero again', () async {
      final RoomSessionStore store = RoomSessionStore();
      await store.savePopupShowCount('2026-12-16', 2);
      expect(await store.loadPopupShowCount('2026-12-17'), 0);
    });

    test('the last shown moment is remembered', () async {
      final RoomSessionStore store = RoomSessionStore();
      expect(await store.loadPopupLastShownAtMs(), 0);
      await store.savePopupLastShownAtMs(1_700_000_000_000);
      expect(await store.loadPopupLastShownAtMs(), 1_700_000_000_000);
    });
  });

  group('local day key', () {
    test('is YYYY-MM-DD', () {
      expect(RoomSessionStore.localDayKey(DateTime(2026, 12, 16)), '2026-12-16');
      expect(RoomSessionStore.localDayKey(DateTime(2026, 1, 5)), '2026-01-05');
    });
  });
}
