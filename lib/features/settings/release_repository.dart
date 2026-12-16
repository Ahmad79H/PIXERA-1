import 'package:cloud_firestore/cloud_firestore.dart';

import '../../core/firebase/firebase_bootstrap.dart';
import '../../core/firebase/firestore_refs.dart';
import '../../core/models/release.dart';

/// Read-only client for app_config/{release} and app_config/{popup_ad}.
/// Publisher writes go through the Developer Panel; normal users never write.
class ReleaseRepository {
  ReleaseRepository({FirebaseFirestore? db, FirestoreRefs? refs})
      : _refs = refs ?? FirestoreRefs(db ?? FirebaseBootstrap.firestore);

  final FirestoreRefs _refs;

  Stream<AppRelease?> watchRelease() {
    return _refs.releaseConfig.snapshots().map((doc) {
      if (!doc.exists) return null;
      final data = doc.data() ?? const <String, dynamic>{};
      final versionCode = (data['latestVersionCode'] as num?)?.toInt() ?? 0;
      final forceUpdate = (data['forceUpdate'] as bool?) ?? false;
      final databaseStopped = (data['databaseStopped'] as bool?) ?? false;
      final minSupported = (data['minSupportedVersionCode'] as num?)?.toInt() ?? 0;
      if (versionCode <= 0 && !forceUpdate && !databaseStopped && minSupported <= 0) {
        return null;
      }
      final downloadUrl = ((data['downloadUrl'] as String?) ?? '').trim();
      if (!_isValidUrlOrEmpty(downloadUrl)) return null;
      return AppRelease(
        latestVersionCode: versionCode,
        latestVersionName: ((data['latestVersionName'] as String?) ?? '').trim().isEmpty
            ? (versionCode > 0 ? versionCode.toString() : 'Latest')
            : ((data['latestVersionName'] as String?) ?? '').trim(),
        releaseNotes: ((data['releaseNotes'] as String?) ?? '').trim(),
        downloadUrl: downloadUrl,
        updatedAtMs: (data['updatedAt'] as Timestamp?)?.millisecondsSinceEpoch ?? 0,
        forceUpdate: forceUpdate,
        databaseStopped: databaseStopped,
        minSupportedVersionCode: minSupported,
        forceMessage: ((data['forceMessage'] as String?) ?? '').trim(),
      );
    });
  }

  Future<AppRelease?> fetchRelease() async {
    try {
      final doc = await _refs.releaseConfig.get(const GetOptions(source: Source.server));
      if (!doc.exists) return null;
      return AppRelease.fromJson(doc.data());
    } catch (_) {
      return null;
    }
  }

  Stream<PopupAd?> watchPopupAd() {
    return _refs.popupAdConfig.snapshots().map((doc) {
      if (!doc.exists) return null;
      return PopupAd.fromMap(doc.data() ?? const <String, dynamic>{});
    });
  }

  /// Publisher-only broadcast of a new release.
  Future<void> publishRelease({
    required String uid,
    required int versionCode,
    required String versionName,
    required String downloadUrl,
    required String releaseNotes,
    bool forceUpdate = false,
    bool databaseStopped = false,
    int minSupportedVersionCode = 0,
    String forceMessage = '',
  }) async {
    await _refs.releaseConfig.set(<String, Object?>{
      'latestVersionCode': versionCode.clamp(0, 100000),
      'latestVersionName': versionName.trim().isEmpty ? versionCode.toString() : versionName.trim(),
      'releaseNotes': releaseNotes.trim(),
      'downloadUrl': downloadUrl.trim(),
      'forceUpdate': forceUpdate,
      'databaseStopped': databaseStopped,
      'minSupportedVersionCode': minSupportedVersionCode.clamp(0, 100000),
      'forceMessage': forceMessage.trim(),
      'updatedBy': uid,
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }

  /// Publisher-only popup ad publish.
  ///
  /// [maxPerDay] caps how many times the ad may be shown on a phone per local
  /// calendar day (default 2) and [minIntervalMinutes] keeps a minimum gap
  /// between two popups.
  Future<void> publishPopupAd({
    required String uid,
    required String title,
    required String message,
    String ctaLabel = '',
    String ctaUrl = '',
    int maxPerDay = 2,
    int minIntervalMinutes = 0,
  }) async {
    await _refs.popupAdConfig.set(<String, Object?>{
      'isActive': true,
      'adId': 'ad_${DateTime.now().millisecondsSinceEpoch}',
      'title': title.trim(),
      'message': message.trim(),
      'ctaLabel': ctaLabel.trim(),
      'ctaUrl': ctaUrl.trim(),
      'maxPerDay': maxPerDay.clamp(0, 50),
      'minIntervalMinutes': minIntervalMinutes.clamp(0, 1440),
      'updatedBy': uid,
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }

  Future<void> clearPopupAd({required String uid}) async {
    await _refs.popupAdConfig.set(<String, Object?>{
      'isActive': false,
      'adId': '',
      'title': '',
      'message': '',
      'ctaLabel': '',
      'ctaUrl': '',
      'maxPerDay': 2,
      'minIntervalMinutes': 0,
      'updatedBy': uid,
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }

  static bool _isValidUrlOrEmpty(String url) {
    if (url.trim().isEmpty) return true;
    return url.trim().startsWith('https://') && url.trim().length >= 12;
  }
}
