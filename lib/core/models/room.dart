import 'package:cloud_firestore/cloud_firestore.dart';

/// rooms/{roomCode}
class FocusRoom {
  const FocusRoom({
    required this.roomCode,
    required this.passHash,
    required this.creatorUid,
    required this.memberUids,
    this.updatedAt,
  });

  final String roomCode;
  final String passHash;
  final String creatorUid;
  final List<String> memberUids;
  final DateTime? updatedAt;

  static const int maxMembers = 2;
  static final RegExp roomCodePattern = RegExp(r'^[0-9]{10}$');

  bool get isFull => memberUids.length >= maxMembers;

  String? partnerOf(String uid) {
    for (final member in memberUids) {
      if (member != uid) return member;
    }
    return null;
  }

  factory FocusRoom.fromDoc(DocumentSnapshot<Map<String, dynamic>> doc) {
    final data = doc.data() ?? const <String, dynamic>{};
    return FocusRoom(
      roomCode: doc.id,
      passHash: (data['passHash'] as String?) ?? '',
      creatorUid: (data['creatorUid'] as String?) ?? '',
      memberUids: ((data['memberUids'] as List<dynamic>?) ?? const <dynamic>[])
          .whereType<String>()
          .toList(growable: false),
      updatedAt: (data['updatedAt'] as Timestamp?)?.toDate(),
    );
  }

  factory FocusRoom.fromMap(String roomCode, Map<String, dynamic> data) {
    return FocusRoom(
      roomCode: roomCode,
      passHash: (data['passHash'] as String?) ?? '',
      creatorUid: (data['creatorUid'] as String?) ?? '',
      memberUids: ((data['memberUids'] as List<dynamic>?) ?? const <dynamic>[])
          .whereType<String>()
          .toList(growable: false),
      updatedAt: (data['updatedAt'] as Timestamp?)?.toDate(),
    );
  }
}

/// rooms/{roomCode}/live|usage/{memberUid}
class EncryptedSlot {
  const EncryptedSlot({
    required this.uid,
    required this.memberUids,
    required this.enc,
    this.updatedAt,
  });

  final String uid;
  final List<String> memberUids;
  final String enc;
  final DateTime? updatedAt;

  factory EncryptedSlot.fromDoc(DocumentSnapshot<Map<String, dynamic>> doc) {
    final data = doc.data() ?? const <String, dynamic>{};
    return EncryptedSlot(
      uid: (data['uid'] as String?) ?? doc.id,
      memberUids: ((data['memberUids'] as List<dynamic>?) ?? const <dynamic>[])
          .whereType<String>()
          .toList(growable: false),
      enc: (data['enc'] as String?) ?? '',
      updatedAt: (data['updatedAt'] as Timestamp?)?.toDate(),
    );
  }
}

/// rooms/{roomCode}/controls/{targetUid}
class SyncControl {
  const SyncControl({
    required this.targetUid,
    required this.memberUids,
    required this.syncEnabled,
    required this.updatedBy,
    this.updatedAt,
  });

  final String targetUid;
  final List<String> memberUids;
  final bool syncEnabled;
  final String updatedBy;
  final DateTime? updatedAt;

  factory SyncControl.fromDoc(DocumentSnapshot<Map<String, dynamic>> doc) {
    final data = doc.data() ?? const <String, dynamic>{};
    return SyncControl(
      targetUid: (data['targetUid'] as String?) ?? doc.id,
      memberUids: ((data['memberUids'] as List<dynamic>?) ?? const <dynamic>[])
          .whereType<String>()
          .toList(growable: false),
      syncEnabled: (data['syncEnabled'] as bool?) ?? true,
      updatedBy: (data['updatedBy'] as String?) ?? '',
      updatedAt: (data['updatedAt'] as Timestamp?)?.toDate(),
    );
  }
}

/// Outcome of the transactional join eligibility evaluation.
enum JoinEligibility {
  alreadyMember,
  canJoin,
  roomFull,
}

/// Pure join-eligibility rules (mirrored 1:1 from the Kotlin client, enforced
/// server-side by Firestore rules as well).
JoinEligibility evaluateJoinEligibility(List<String> currentMembers, String joiningUid) {
  if (currentMembers.contains(joiningUid)) return JoinEligibility.alreadyMember;
  if (currentMembers.length >= FocusRoom.maxMembers) return JoinEligibility.roomFull;
  return JoinEligibility.canJoin;
}
