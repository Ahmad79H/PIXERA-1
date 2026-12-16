import 'package:cloud_firestore/cloud_firestore.dart';

/// app_config/release — read-only in the app, edited by the publisher.
class AppRelease {
  const AppRelease({
    required this.latestVersionCode,
    required this.latestVersionName,
    required this.releaseNotes,
    required this.downloadUrl,
    this.updatedAtMs = 0,
    this.forceUpdate = false,
    this.databaseStopped = false,
    this.minSupportedVersionCode = 0,
    this.forceMessage = '',
  });

  final int latestVersionCode;
  final String latestVersionName;
  final String releaseNotes;
  final String downloadUrl;
  final int updatedAtMs;
  final bool forceUpdate;
  final bool databaseStopped;
  final int minSupportedVersionCode;
  final String forceMessage;

  bool get hasDownload => downloadUrl.trim().isNotEmpty;

  Map<String, Object?> toJson() => <String, Object?>{
        'latestVersionCode': latestVersionCode,
        'latestVersionName': latestVersionName,
        'releaseNotes': releaseNotes,
        'downloadUrl': downloadUrl,
        'updatedAtMs': updatedAtMs,
        'forceUpdate': forceUpdate,
        'databaseStopped': databaseStopped,
        'minSupportedVersionCode': minSupportedVersionCode,
        'forceMessage': forceMessage,
      };

  factory AppRelease.fromJson(Map<String, Object?>? json) {
    if (json == null) {
      return const AppRelease(
        latestVersionCode: 0,
        latestVersionName: '',
        releaseNotes: '',
        downloadUrl: '',
      );
    }
    int asInt(String key) => (json[key] as num?)?.toInt() ?? 0;
    bool asBool(String key) => json[key] == true;
    String asString(String key) => (json[key] as String?) ?? '';
    return AppRelease(
      latestVersionCode: asInt('latestVersionCode'),
      latestVersionName: asString('latestVersionName'),
      releaseNotes: asString('releaseNotes'),
      downloadUrl: asString('downloadUrl'),
      updatedAtMs: asInt('updatedAtMs'),
      forceUpdate: asBool('forceUpdate'),
      databaseStopped: asBool('databaseStopped'),
      minSupportedVersionCode: asInt('minSupportedVersionCode'),
      forceMessage: asString('forceMessage'),
    );
  }
}

/// app_config/popup_ad — read-only in the app.
class PopupAd {
  const PopupAd({
    this.isActive = false,
    this.adId = '',
    this.title = '',
    this.message = '',
    this.ctaLabel = '',
    this.ctaUrl = '',
    this.updatedAtMs = 0,
    this.maxPerDay = 2,
    this.minIntervalMinutes = 0,
  });

  final bool isActive;
  final String adId;
  final String title;
  final String message;
  final String ctaLabel;
  final String ctaUrl;
  final int updatedAtMs;

  /// How many times the ad may be shown per local calendar day.
  final int maxPerDay;

  /// Minimum gap between two popups, in minutes. 0 = no gap.
  final int minIntervalMinutes;

  static const PopupAd empty = PopupAd();

  /// The daily cap used when the publisher did not set one.
  static const int defaultMaxPerDay = 2;

  factory PopupAd.fromMap(Map<String, dynamic> data) {
    final rawUpdatedAt = data['updatedAt'];
    final updatedAtMs = rawUpdatedAt is Timestamp
        ? rawUpdatedAt.millisecondsSinceEpoch
        : (rawUpdatedAt as num?)?.toInt() ?? 0;
    return PopupAd(
      isActive: (data['isActive'] as bool?) ?? false,
      adId: (data['adId'] as String?) ?? '',
      title: ((data['title'] as String?) ?? '').trim(),
      message: ((data['message'] as String?) ?? '').trim(),
      ctaLabel: ((data['ctaLabel'] as String?) ?? '').trim(),
      ctaUrl: ((data['ctaUrl'] as String?) ?? '').trim(),
      updatedAtMs: updatedAtMs,
      maxPerDay: (data['maxPerDay'] as num?)?.toInt() ?? defaultMaxPerDay,
      minIntervalMinutes: (data['minIntervalMinutes'] as num?)?.toInt() ?? 0,
    );
  }
}
