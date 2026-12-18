import 'package:cloud_firestore/cloud_firestore.dart';

/// A wake-up request from one member of a Focus Room to the other.
///
/// The requester writes one document per room. The receiver answers it by
/// publishing immediately and by raising a notification, so a partner whose
/// phone was asleep (or whose process was killed) comes back to life instead
/// of showing a stale card for hours.
class WakeRequest {
  const WakeRequest({
    required this.fromUid,
    required this.targetUid,
    required this.atMs,
    this.message = '',
    this.acknowledged = false,
    this.acknowledgedAtMs = 0,
  });

  factory WakeRequest.fromDoc(DocumentSnapshot<Map<String, dynamic>> doc) {
    final data = doc.data() ?? const <String, dynamic>{};
    final requestedAt = data['requestedAt'];
    final atMs = requestedAt is Timestamp
        ? requestedAt.millisecondsSinceEpoch
        : DateTime.now().millisecondsSinceEpoch;
    final acknowledgedAt = data['acknowledgedAt'];
    final rawUid = (data['uid'] as String?)?.trim() ?? '';
    return WakeRequest(
      fromUid: rawUid.isEmpty ? doc.id : rawUid,
      targetUid: (data['targetUid'] as String?)?.trim() ?? '',
      atMs: atMs,
      message: (data['message'] as String?) ?? '',
      acknowledged: data['acknowledged'] == true,
      acknowledgedAtMs: acknowledgedAt is Timestamp
          ? acknowledgedAt.millisecondsSinceEpoch
          : 0,
    );
  }

  /// Who asked for the wake-up.
  final String fromUid;

  /// Who is supposed to wake up. Empty means "both members".
  final String targetUid;

  /// When the request was made.
  final int atMs;

  /// Optional short message shown with the notification.
  final String message;

  /// True once the other side confirmed that it woke up.
  final bool acknowledged;

  /// When the other side confirmed.
  final int acknowledgedAtMs;

  DateTime get at => DateTime.fromMillisecondsSinceEpoch(atMs);

  /// True when this request is addressed to [uid].
  bool targets(String uid) => targetUid.isEmpty || targetUid == uid;
}
