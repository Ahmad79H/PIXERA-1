import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

import '../../core/crypto/folio_crypto.dart';
import '../../core/firebase/firebase_bootstrap.dart';
import '../../core/firebase/firestore_refs.dart';
import '../../core/models/room.dart';
import '../../core/models/wake.dart';

/// A user-facing, already-humanized error so the UI can show it verbatim.
class RoomException implements Exception {
  RoomException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Firestore client for the Focus Room contract (section 6).
///
/// Rules reminders baked into this class:
///  * room create writes exactly 5 keys and memberUids == [uid]
///  * join is a transaction touching only memberUids + updatedAt
///  * slots always carry uid + memberUids + enc + updatedAt
///  * disconnect deletes own live/usage/control slots, then the room doc
class FocusRoomRepository {
  FocusRoomRepository({FirebaseFirestore? db, FirebaseAuth? auth, FirestoreRefs? refs})
      : _refs = refs ?? FirestoreRefs(db ?? FirebaseBootstrap.firestore),
        _auth = auth ?? FirebaseBootstrap.auth;

  final FirestoreRefs _refs;
  final FirebaseAuth _auth;

  String get _requireUid {
    final uid = _auth.currentUser?.uid;
    if (uid == null || uid.isEmpty) {
      throw RoomException('Please sign in with Google before entering a Focus Room.');
    }
    return uid;
  }

  /// Random 10-digit code, first digit 1-9 (never a leading zero).
  static String generateRoomCode([Random? random]) {
    final rng = random ?? Random.secure();
    final buffer = StringBuffer(1 + rng.nextInt(9));
    for (var i = 0; i < 9; i++) {
      buffer.write(rng.nextInt(10));
    }
    return buffer.toString();
  }

  /// Creates the room (up to 3 collision retries) plus the creator's control doc.
  Future<FocusRoom> createRoom({required String password, String? roomCode}) async {
    final uid = _requireUid;
    if (password.trim().length < 4) {
      throw RoomException('Room password must be at least 4 characters.');
    }
    final code = roomCode ?? generateRoomCode();
    if (!FocusRoom.roomCodePattern.hasMatch(code)) {
      throw RoomException('Room code must be exactly 10 digits.');
    }
    final passHash = FolioCrypto.derivePassHash(code, password);
    final roomRef = _refs.room(code);

    try {
      await _refs.db.runTransaction<void>((transaction) async {
        final snapshot = await transaction.get(roomRef);
        if (snapshot.exists) {
          throw RoomException('A Focus Room with code $code already exists.');
        }
        transaction.set(roomRef, <String, Object?>{
          'passHash': passHash,
          'creatorUid': uid,
          'memberUids': <String>[uid],
          'createdAt': FieldValue.serverTimestamp(),
          'updatedAt': FieldValue.serverTimestamp(),
        });
      });
    } on RoomException {
      rethrow;
    } catch (error) {
      throw RoomException(_describe(error, 'Could not create the room.'));
    }

    await _refs.control(code, uid).set(<String, Object?>{
      'targetUid': uid,
      'memberUids': <String>[uid],
      'syncEnabled': true,
      'updatedBy': uid,
      'updatedAt': FieldValue.serverTimestamp(),
    });

    return FocusRoom(
      roomCode: code,
      passHash: passHash,
      creatorUid: uid,
      memberUids: <String>[uid],
    );
  }

  /// Join with the 2-member cap enforced inside the transaction.
  Future<FocusRoom> joinRoom({required String roomCode, required String password}) async {
    final uid = _requireUid;
    final code = roomCode.trim();
    if (!FocusRoom.roomCodePattern.hasMatch(code)) {
      throw RoomException('Room code must be exactly 10 digits.');
    }
    if (password.isEmpty) {
      throw RoomException('Please enter the room password.');
    }
    final expectedHash = FolioCrypto.derivePassHash(code, password);
    final roomRef = _refs.room(code);

    List<String> finalMembers;
    try {
      finalMembers = await _refs.db.runTransaction<List<String>>((transaction) async {
        final snapshot = await transaction.get(roomRef);
        if (!snapshot.exists) {
          throw RoomException('No Focus Room found for code $code.');
        }
        final data = snapshot.data() ?? const <String, dynamic>{};
        if ((data['passHash'] as String? ?? '') != expectedHash) {
          throw RoomException('Incorrect room password.');
        }
        final current = ((data['memberUids'] as List<dynamic>?) ?? const <dynamic>[])
            .whereType<String>()
            .toList(growable: false);
        switch (evaluateJoinEligibility(current, uid)) {
          case JoinEligibility.alreadyMember:
            return current.toList(growable: false);
          case JoinEligibility.roomFull:
            throw RoomException(
              'Room is full. The other member must disconnect from their old device first.',
            );
          case JoinEligibility.canJoin:
            final updated = <String>[...current, uid];
            transaction.update(roomRef, <String, Object?>{
              'memberUids': updated,
              'updatedAt': FieldValue.serverTimestamp(),
            });
            return updated;
        }
      });
    } on RoomException {
      rethrow;
    } catch (error) {
      throw RoomException(_describe(error, 'Could not join the room.'));
    }

    await _refs.control(code, uid).set(<String, Object?>{
      'targetUid': uid,
      'memberUids': finalMembers,
      'syncEnabled': true,
      'updatedBy': uid,
      'updatedAt': FieldValue.serverTimestamp(),
    });

    return FocusRoom(
      roomCode: code,
      passHash: expectedHash,
      creatorUid: '',
      memberUids: finalMembers,
    );
  }

  Stream<FocusRoom?> watchRoom(String roomCode) {
    return _refs.room(roomCode).snapshots().map(
          (doc) => doc.exists ? FocusRoom.fromDoc(doc) : null,
        );
  }

  Future<FocusRoom?> fetchRoom(String roomCode) async {
    final doc = await _refs.room(roomCode).get();
    return doc.exists ? FocusRoom.fromDoc(doc) : null;
  }

  /// Live slots: query filtered by memberUids arrayContains uid (rules reject
  /// unfiltered list queries).
  Stream<List<EncryptedSlot>> watchLiveSlots(String roomCode) {
    final uid = _requireUid;
    return _refs
        .liveSlots(roomCode)
        .where('memberUids', arrayContains: uid)
        .snapshots()
        .map((snapshot) => snapshot.docs.map(EncryptedSlot.fromDoc).toList(growable: false));
  }

  Stream<List<EncryptedSlot>> watchUsageSlots(String roomCode) {
    final uid = _requireUid;
    return _refs
        .usageSlots(roomCode)
        .where('memberUids', arrayContains: uid)
        .snapshots()
        .map((snapshot) => snapshot.docs.map(EncryptedSlot.fromDoc).toList(growable: false));
  }

  Stream<List<SyncControl>> watchControls(String roomCode) {
    final uid = _requireUid;
    return _refs
        .controls(roomCode)
        .where('memberUids', arrayContains: uid)
        .snapshots()
        .map((snapshot) => snapshot.docs.map(SyncControl.fromDoc).toList(growable: false));
  }

  /// Either member may toggle the other member's sync (by design).
  Future<void> setMemberSync({
    required String roomCode,
    required String targetUid,
    required List<String> memberUids,
    required bool enabled,
  }) async {
    final uid = _requireUid;
    final members = memberUids.toSet().toList(growable: false);
    await _refs.control(roomCode, targetUid).set(<String, Object?>{
      'targetUid': targetUid,
      'memberUids': members,
      'syncEnabled': enabled,
      'updatedBy': uid,
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }

  /// Asks the other member to wake up.
  ///
  /// The request is a document in the room, so it survives the death of the
  /// receiver's app process: the keep-alive alarm on that phone picks it up
  /// and restarts the engine.
  Future<void> sendWakeRequest({
    required String roomCode,
    required String targetUid,
    required List<String> memberUids,
    String message = '',
  }) async {
    final uid = _requireUid;
    await _refs.wakeRequest(roomCode, uid).set(<String, Object?>{
      'uid': uid,
      'targetUid': targetUid,
      'memberUids': memberUids.toSet().toList(growable: false),
      'message': message,
      'requestedAt': FieldValue.serverTimestamp(),
    });
  }

  /// Confirms that this phone woke up, so the requester sees it.
  Future<void> acknowledgeWake({
    required String roomCode,
    required String partnerUid,
    String message = '',
  }) async {
    final uid = _requireUid;
    await _refs.wakeRequest(roomCode, uid).set(
      <String, Object?>{
        'uid': uid,
        'targetUid': partnerUid,
        'acknowledged': true,
        'acknowledgedAt': FieldValue.serverTimestamp(),
        'message': message,
      },
      SetOptions(merge: true),
    );
  }

  /// The wake-up requests of this room, newest last.
  Stream<List<WakeRequest>> watchWakeRequests(String roomCode) {
    return _refs
        .wakeRequests(roomCode)
        .snapshots()
        .map((snapshot) =>
            snapshot.docs.map(WakeRequest.fromDoc).toList(growable: false));
  }

  /// Leaves the room: own slots → control → room document.
  /// Queued/retried by the caller when offline.
  Future<void> leaveRoom(String roomCode) async {
    final uid = _requireUid;
    final roomRef = _refs.room(roomCode);

    await _refs.liveSlot(roomCode, uid).delete();
    await _refs.usageSlot(roomCode, uid).delete();
    await _refs.control(roomCode, uid).delete();

    await _refs.db.runTransaction<void>((transaction) async {
      final snapshot = await transaction.get(roomRef);
      if (!snapshot.exists) return;
      final members = ((snapshot.data()?['memberUids'] as List<dynamic>?) ?? const <dynamic>[])
          .whereType<String>()
          .toList(growable: false);
      if (!members.contains(uid)) return;
      // The product behaviour is to delete the room on disconnect so the partner
      // is never left with a ghost member.
      transaction.delete(roomRef);
    });
  }

  static String _describe(Object error, String fallback) {
    if (error is FirebaseException) {
      switch (error.code) {
        case 'permission-denied':
          return 'The room could not be updated. Check your sign-in and try again.';
        case 'unavailable':
        case 'deadline-exceeded':
          return 'No connection to the server. Check your network and retry.';
        case 'aborted':
          return 'The room changed while joining. Please try again.';
        case 'not-found':
          return 'That Focus Room no longer exists.';
      }
      final message = error.message;
      if (message != null && message.trim().isNotEmpty) return message;
    }

    final text = error.toString();
    if (text.contains('permission')) {
      return 'The room could not be updated. Check your sign-in and try again.';
    }
    return fallback;
  }
}
