import 'package:flutter_test/flutter_test.dart';
import 'package:pixora/core/models/wake.dart';

void main() {
  group('WakeRequest', () {
    test('a request without a target is addressed to both members', () {
      const request = WakeRequest(fromUid: 'a', targetUid: '', atMs: 0);
      expect(request.targets('a'), isTrue);
      expect(request.targets('b'), isTrue);
    });

    test('a request with a target is addressed to that member only', () {
      const request = WakeRequest(fromUid: 'a', targetUid: 'b', atMs: 0);
      expect(request.targets('b'), isTrue);
      expect(request.targets('a'), isFalse);
    });

    test('the request time is exposed as a date', () {
      final request = WakeRequest(
        fromUid: 'a',
        targetUid: 'b',
        atMs: 1700000000000,
      );
      expect(request.at.millisecondsSinceEpoch, 1700000000000);
    });

    test('a fresh request is not acknowledged yet', () {
      const request = WakeRequest(fromUid: 'a', targetUid: 'b', atMs: 0);
      expect(request.acknowledged, isFalse);
      expect(request.acknowledgedAtMs, 0);
    });

    test('an answered request carries the confirmation', () {
      const request = WakeRequest(
        fromUid: 'a',
        targetUid: 'b',
        atMs: 10,
        acknowledged: true,
        acknowledgedAtMs: 20,
      );
      expect(request.acknowledged, isTrue);
      expect(request.acknowledgedAtMs, 20);
    });
  });
}
