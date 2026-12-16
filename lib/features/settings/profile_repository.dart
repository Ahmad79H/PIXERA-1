import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

import '../../core/firebase/firebase_bootstrap.dart';
import '../../core/firebase/firestore_refs.dart';
import '../../core/models/profile.dart';

class ProfileException implements Exception {
  ProfileException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// users/{uid} + usernames/{username} client.
///
/// Username claims are atomic: a single transaction claims the handle, upserts
/// the profile, and deletes the previous handle document.
class UserProfileRepository {
  UserProfileRepository({FirebaseFirestore? db, FirebaseAuth? auth, FirestoreRefs? refs})
      : _refs = refs ?? FirestoreRefs(db ?? FirebaseBootstrap.firestore),
        _auth = auth ?? FirebaseBootstrap.auth;

  final FirestoreRefs _refs;
  final FirebaseAuth _auth;

  String get _requireUid {
    final uid = _auth.currentUser?.uid;
    if (uid == null || uid.isEmpty) {
      throw ProfileException('Please sign in with Google first.');
    }
    return uid;
  }

  Stream<UserProfile?> watchProfile(String uid) {
    if (uid.isEmpty) return Stream<UserProfile?>.value(null);
    return _refs.user(uid).snapshots().map(
          (doc) => doc.exists ? UserProfile.fromMap(uid, doc.data() ?? const <String, dynamic>{}) : null,
        );
  }

  /// Server-first read with a cache fallback (rules allow self reads only).
  Future<UserProfile?> fetchProfile(String uid) async {
    if (uid.isEmpty) return null;
    try {
      final doc = await _refs.user(uid).get(const GetOptions(source: Source.server));
      return doc.exists ? UserProfile.fromMap(uid, doc.data() ?? const <String, dynamic>{}) : null;
    } catch (_) {
      final doc = await _refs.user(uid).get();
      return doc.exists ? UserProfile.fromMap(uid, doc.data() ?? const <String, dynamic>{}) : null;
    }
  }

  /// Live availability check with the rules' lowercase handle format.
  Future<bool> isUsernameAvailable(String rawUsername) async {
    final normalized = UsernameValidator.normalize(rawUsername);
    final validation = UsernameValidator.validate(normalized);
    if (validation != null) throw ProfileException(validation);
    final uid = _requireUid;
    try {
      final doc = await _refs.username(normalized).get(const GetOptions(source: Source.server));
      if (!doc.exists) return true;
      return (doc.data()?['uid'] as String?) == uid;
    } catch (_) {
      final doc = await _refs.username(normalized).get();
      if (!doc.exists) return true;
      return (doc.data()?['uid'] as String?) == uid;
    }
  }

  Future<UserProfile> claimUsername(String rawUsername, {String? displayNameOverride}) async {
    final normalized = UsernameValidator.normalize(rawUsername);
    final validation = UsernameValidator.validate(normalized);
    if (validation != null) throw ProfileException(validation);
    final user = _auth.currentUser;
    if (user == null) throw ProfileException('Please sign in with Google first.');
    final uid = user.uid;
    final displayName = (displayNameOverride ?? user.displayName ?? normalized).trim();
    final safeDisplay = displayName.length > 60 ? displayName.substring(0, 60) : displayName;

    try {
      await _refs.db.runTransaction<void>((transaction) async {
        final userRef = _refs.user(uid);
        final handleRef = _refs.username(normalized);
        final userSnap = await transaction.get(userRef);
        final handleSnap = await transaction.get(handleRef);

        if (handleSnap.exists && (handleSnap.data()?['uid'] as String?) != uid) {
          throw ProfileException('@$normalized is already taken. Choose another username.');
        }

        final previous = UsernameValidator.normalize(
          (userSnap.data()?['username'] as String?) ?? '',
        );
        if (previous.isNotEmpty && previous != normalized) {
          transaction.delete(_refs.username(previous));
        }

        final createdAt = userSnap.data()?['createdAt'] ?? FieldValue.serverTimestamp();

        transaction.set(userRef, <String, Object?>{
          'uid': uid,
          'username': normalized,
          'displayName': safeDisplay,
          'createdAt': createdAt,
          'updatedAt': FieldValue.serverTimestamp(),
        }, SetOptions(merge: true));

        if (!handleSnap.exists) {
          transaction.set(handleRef, <String, Object?>{
            'uid': uid,
            'username': normalized,
            'createdAt': FieldValue.serverTimestamp(),
          });
        }
      });
    } on ProfileException {
      rethrow;
    } catch (error) {
      if (error is FirebaseException && error.code == 'aborted') {
        throw ProfileException('That username was just claimed. Try another one.');
      }
      throw ProfileException('Could not save the username. Please try again.');
    }

    return UserProfile(uid: uid, username: normalized, displayName: safeDisplay);
  }

  /// Publisher-only: block / unblock a user by flipping users/{uid}.blocked.
  Future<void> setBlocked({required String uid, required bool blocked}) async {
    await _refs.user(uid).set(<String, Object?>{
      'blocked': blocked,
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
  }

  /// Publisher-only: the block state of an arbitrary user.
  ///
  /// Returns null when the deployed Firestore rules do not let publishers read
  /// other users' documents; the panel then shows "unknown" instead of lying.
  Future<bool?> fetchBlockedState(String uid) async {
    try {
      final doc = await _refs.user(uid).get(const GetOptions(source: Source.server));
      if (!doc.exists) return false;
      final data = doc.data() ?? const <String, dynamic>{};
      return data['blocked'] == true;
    } catch (_) {
      return null;
    }
  }

  /// Publisher-only: list the username registry for the developer panel.
  Stream<List<UsernameEntry>> watchUsernames({int limit = 100}) {
    return _refs.usernames.limit(limit).snapshots().map((snapshot) {
      return snapshot.docs.map((doc) {
        final data = doc.data();
        return UsernameEntry(
          username: (data['username'] as String?) ?? doc.id,
          uid: (data['uid'] as String?) ?? '',
          displayName: (data['displayName'] as String?) ?? '',
          claimedAtMs: (data['createdAt'] as Timestamp?)?.millisecondsSinceEpoch ?? 0,
        );
      }).toList(growable: false);
    });
  }

  /// Publisher-only: one page of the username registry.
  ///
  /// Ordered by document id (the handle itself) so the pages never overlap
  /// and every claimed username is reachable, no matter how many exist.
  Future<List<UsernameEntry>> fetchUsernames({
    int limit = 200,
    String? startAfterUsername,
  }) async {
    Query<Map<String, dynamic>> query = _refs.usernames
        .orderBy(FieldPath.documentId)
        .limit(limit.clamp(1, 500));
    final cursor = (startAfterUsername ?? '').trim();
    if (cursor.isNotEmpty) {
      query = query.startAfter(<Object>[FieldPath.documentId, cursor]);
    }
    final snapshot = await query.get();
    return snapshot.docs.map((doc) {
      final data = doc.data();
      return UsernameEntry(
        username: (data['username'] as String?) ?? doc.id,
        uid: (data['uid'] as String?) ?? '',
        displayName: (data['displayName'] as String?) ?? '',
        claimedAtMs: (data['createdAt'] as Timestamp?)?.millisecondsSinceEpoch ?? 0,
      );
    }).toList(growable: false);
  }

  /// Publisher-only: rename a user's handle (and optionally their display name).
  ///
  /// Atomic, exactly like [claimUsername]: the new handle is checked for
  /// collisions, the old handle document is deleted so the name becomes free
  /// again, and the user document is updated in the same transaction.
  Future<void> setUsername({
    required String uid,
    required String newUsername,
    String? displayName,
  }) async {
    final normalized = UsernameValidator.normalize(newUsername);
    final validation = UsernameValidator.validate(normalized);
    if (validation != null) throw ProfileException(validation);
    if (uid.trim().isEmpty) throw ProfileException('Missing user id.');

    final safeDisplay = (displayName ?? '').trim();
    try {
      await _refs.db.runTransaction<void>((transaction) async {
        final userRef = _refs.user(uid);
        final handleRef = _refs.username(normalized);
        final userSnap = await transaction.get(userRef);
        final handleSnap = await transaction.get(handleRef);

        if (handleSnap.exists && (handleSnap.data()?['uid'] as String?) != uid) {
          throw ProfileException('@$normalized is already taken.');
        }

        final previous = UsernameValidator.normalize(
          (userSnap.data()?['username'] as String?) ?? '',
        );
        if (previous.isNotEmpty && previous != normalized) {
          transaction.delete(_refs.username(previous));
        }

        final userUpdate = <String, Object?>{
          'uid': uid,
          'username': normalized,
          'updatedAt': FieldValue.serverTimestamp(),
        };
        // Only touch the display name when one was actually provided.
        if (displayName != null) userUpdate['displayName'] = safeDisplay;
        transaction.set(userRef, userUpdate, SetOptions(merge: true));

        transaction.set(handleRef, <String, Object?>{
          'uid': uid,
          'username': normalized,
          'createdAt': handleSnap.data()?['createdAt'] ?? FieldValue.serverTimestamp(),
        }, SetOptions(merge: true));
      });
    } on ProfileException {
      rethrow;
    } catch (error) {
      if (error is FirebaseException && error.code == 'aborted') {
        throw ProfileException('That username was just claimed. Try another one.');
      }
      throw ProfileException('Could not rename the user. Please try again.');
    }
  }
}
