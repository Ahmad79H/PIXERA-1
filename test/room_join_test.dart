import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:pixora/core/models/room.dart';
import 'package:pixora/features/focus/room_repository.dart';

void main() {
  group('evaluateJoinEligibility', () {
    test('a member re-joining is already a member', () {
      expect(
        evaluateJoinEligibility(const ['uid_a', 'uid_b'], 'uid_b'),
        JoinEligibility.alreadyMember,
      );
    });

    test('an existing member is recognized even in a solo room', () {
      expect(
        evaluateJoinEligibility(const ['uid_a'], 'uid_a'),
        JoinEligibility.alreadyMember,
      );
    });

    test('a new user may join a one-member room', () {
      expect(
        evaluateJoinEligibility(const ['uid_a'], 'uid_b'),
        JoinEligibility.canJoin,
      );
    });

    test('a third user is rejected when the room is full', () {
      expect(
        evaluateJoinEligibility(const ['uid_a', 'uid_b'], 'uid_c'),
        JoinEligibility.roomFull,
      );
    });

    test('the cap is exactly 2, not more', () {
      for (var i = 2; i < 10; i++) {
        final members = List.generate(i, (index) => 'uid_$index');
        expect(
          evaluateJoinEligibility(members, 'uid_new'),
          JoinEligibility.roomFull,
          reason: 'room with $i members must be full',
        );
      }
    });
  });

  group('room code pattern', () {
    test('accepts exactly ten digits, including a leading zero', () {
      expect(FocusRoom.roomCodePattern.hasMatch('0123456789'), isTrue);
      expect(FocusRoom.roomCodePattern.hasMatch('4829103847'), isTrue);
    });

    test('rejects shorter, longer, and non-numeric codes', () {
      for (final bad in ['', '123456789', '12345678901', 'abcdefghij', '482910384a', ' 4829103847']) {
        expect(
          FocusRoom.roomCodePattern.hasMatch(bad),
          isFalse,
          reason: 'should reject "$bad"',
        );
      }
    });
  });

  group('generateRoomCode', () {
    test('always produces ten digits and never a leading zero', () {
      for (var seed = 0; seed < 500; seed++) {
        final code = FocusRoomRepository.generateRoomCode(Random(seed));
        expect(FocusRoom.roomCodePattern.hasMatch(code), isTrue, reason: code);
        expect(code[0], isNot('0'), reason: code);
        expect(code.length, 10);
      }
    });

    test('is deterministic for the same seed', () {
      expect(
        FocusRoomRepository.generateRoomCode(Random(42)),
        FocusRoomRepository.generateRoomCode(Random(42)),
      );
    });

    test('is effectively unique across seeds', () {
      final seen = <String>{};
      for (var seed = 0; seed < 200; seed++) {
        seen.add(FocusRoomRepository.generateRoomCode(Random(seed)));
      }
      expect(seen.length, greaterThan(195));
    });
  });

  group('FocusRoom model', () {
    test('isFull reflects the 2-member cap', () {
      expect(const FocusRoom(roomCode: '1', passHash: '', creatorUid: '', memberUids: ['a']).isFull, isFalse);
      expect(const FocusRoom(roomCode: '1', passHash: '', creatorUid: '', memberUids: ['a', 'b']).isFull, isTrue);
    });

    test('partnerOf returns the other member or null when solo', () {
      const solo = FocusRoom(roomCode: '1', passHash: '', creatorUid: '', memberUids: ['a']);
      const pair = FocusRoom(roomCode: '1', passHash: '', creatorUid: '', memberUids: ['a', 'b']);
      expect(solo.partnerOf('a'), isNull);
      expect(pair.partnerOf('a'), 'b');
      expect(pair.partnerOf('b'), 'a');
    });

    test('fromMap parses the document shape and tolerates missing fields', () {
      final parsed = FocusRoom.fromMap('4829103847', <String, dynamic>{
        'passHash': 'a' * 64,
        'creatorUid': 'uid_creator',
        'memberUids': <dynamic>['uid_creator', 'uid_partner', 42],
      });
      expect(parsed.roomCode, '4829103847');
      expect(parsed.memberUids, <String>['uid_creator', 'uid_partner']);
      expect(parsed.updatedAt, isNull);

      final empty = FocusRoom.fromMap('0000000000', <String, dynamic>{});
      expect(empty.passHash, '');
      expect(empty.memberUids, isEmpty);
      expect(empty.isFull, isFalse);
    });
  });
}
