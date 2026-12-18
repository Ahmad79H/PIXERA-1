import 'package:cloud_firestore/cloud_firestore.dart';

import '../firebase/firebase_bootstrap.dart';

/// Typed handles on every Firestore path the app is allowed to touch.
///
/// The path shapes here are the backend contract from the spec; nothing outside
/// this file constructs collection strings.
class FirestoreRefs {
  FirestoreRefs(this._db);

  factory FirestoreRefs.instance() => FirestoreRefs(FirebaseBootstrap.firestore);

  final FirebaseFirestore _db;

  FirebaseFirestore get db => _db;

  // rooms/{roomCode}
  CollectionReference<Map<String, dynamic>> get rooms => _db.collection('rooms');

  DocumentReference<Map<String, dynamic>> room(String roomCode) => rooms.doc(roomCode);

  CollectionReference<Map<String, dynamic>> liveSlots(String roomCode) =>
      room(roomCode).collection('live');

  CollectionReference<Map<String, dynamic>> usageSlots(String roomCode) =>
      room(roomCode).collection('usage');

  CollectionReference<Map<String, dynamic>> controls(String roomCode) =>
      room(roomCode).collection('controls');

  DocumentReference<Map<String, dynamic>> liveSlot(String roomCode, String uid) =>
      liveSlots(roomCode).doc(uid);

  DocumentReference<Map<String, dynamic>> usageSlot(String roomCode, String uid) =>
      usageSlots(roomCode).doc(uid);

  DocumentReference<Map<String, dynamic>> control(String roomCode, String targetUid) =>
      controls(roomCode).doc(targetUid);

  // users/{uid}
  CollectionReference<Map<String, dynamic>> get users => _db.collection('users');

  DocumentReference<Map<String, dynamic>> user(String uid) => users.doc(uid);

  // usernames/{username}
  CollectionReference<Map<String, dynamic>> get usernames => _db.collection('usernames');

  DocumentReference<Map<String, dynamic>> username(String handle) => usernames.doc(handle);

  // rooms/{roomCode}/wake/{uid} — wake-up requests between the two members
  CollectionReference<Map<String, dynamic>> wakeRequests(String roomCode) =>
      room(roomCode).collection('wake');

  DocumentReference<Map<String, dynamic>> wakeRequest(String roomCode, String uid) =>
      wakeRequests(roomCode).doc(uid);

  // app_config/{release|popup_ad}
  DocumentReference<Map<String, dynamic>> get releaseConfig =>
      _db.collection('app_config').doc('release');

  DocumentReference<Map<String, dynamic>> get popupAdConfig =>
      _db.collection('app_config').doc('popup_ad');
}
