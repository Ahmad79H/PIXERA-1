import '../../core/models/release.dart';

/// Pure update / popup-ad policy. No Firebase dependencies so it is unit
/// testable and shared by the UI, the gates and the native engine's contract.
class UpdateChecker {
  UpdateChecker._();

  /// Publisher accounts allowed to open the Developer Panel.
  ///
  /// The deployed Firestore rules authorize `shitassguy1@gmail.com` (the
  /// owner's account). The other addresses are legacy AI Studio developer
  /// accounts kept only so the client-side gate matches the original app; they
  /// have no server-side publisher rights unless they are added to the rules.
  static const Set<String> publisherEmails = <String>{
    'shitassguy1@gmail.com',
    'prabhatrsingh16@gmail.com',
    'ahmadhassanhaha1@gmail.com',
  };

  static const int maxVersionCode = 100000;
  static const int maxUrlLength = 500;

  static bool isPublisherAccount(String? email, {bool verified = true}) {
    if (!verified) return false;
    final normalized = email?.trim().toLowerCase();
    if (normalized == null || normalized.isEmpty) return false;
    return publisherEmails.contains(normalized);
  }

  /// Validates an https URL (or accepts an empty string).
  static bool isValidUrlOrEmpty(String rawUrl) {
    final url = rawUrl.trim();
    if (url.isEmpty) return true;
    if (url.length < 12 || url.length > maxUrlLength) return false;
    if (!url.startsWith('https://')) return false;
    for (final code in url.codeUnits) {
      if (code < 0x21) return false; // whitespace / control characters
    }
    final hostAndPath = url.substring('https://'.length);
    var authority = hostAndPath.split('/').first;
    authority = authority.split('?').first;
    authority = authority.split('#').first;
    if (authority.contains('@')) return false;
    final host = authority.split(':').first;
    if (host.toLowerCase() == 'localhost') return false;
    return host.length >= 4 &&
        host.contains('.') &&
        !host.startsWith('.') &&
        !host.endsWith('.') &&
        !host.contains('..');
  }

  /// A mandatory update is: a new min-supported floor, a stopped database, or a
  /// forced release newer than the installed build.
  static bool isMandatoryUpdate(int currentVersionCode, AppRelease? release) {
    if (release == null) return false;
    if (!isValidUrlOrEmpty(release.downloadUrl)) return false;
    if (release.minSupportedVersionCode > 0) {
      return currentVersionCode < release.minSupportedVersionCode;
    }
    if (release.databaseStopped) return true;
    return release.forceUpdate &&
        (release.latestVersionCode <= 0 || currentVersionCode < release.latestVersionCode);
  }

  static bool isUpdateAvailable(int currentVersionCode, AppRelease? release) {
    if (release == null) return false;
    if (!isValidUrlOrEmpty(release.downloadUrl)) return false;
    if (isMandatoryUpdate(currentVersionCode, release)) return true;
    return release.latestVersionCode > currentVersionCode;
  }

  static String effectiveUpdateMessage(AppRelease? release) {
    final custom = (release?.forceMessage ?? '').trim();
    if (custom.isNotEmpty) return custom;
    final notes = (release?.releaseNotes ?? '').trim();
    if (notes.isNotEmpty) return notes;
    return 'Access has been paused for this version of Pixora. Please install the updated Pixora APK shared with you to continue.';
  }

  /// Up-to-date / update-available state used by the Updates screen.
  static UpdateCheckState resolve({
    required int currentVersionCode,
    required AppRelease? release,
  }) {
    if (isUpdateAvailable(currentVersionCode, release) && release != null) {
      return UpdateCheckState.available(release);
    }
    return UpdateCheckState.upToDate(release);
  }

  static bool shouldShowPopup({
    required PopupAd? ad,
    required String? lastShownDayKey,
    required String todayKey,
  }) {
    if (ad == null || !ad.isActive) return false;
    if (ad.title.trim().isEmpty) return false;
    if (!isValidUrlOrEmpty(ad.ctaUrl)) return false;
    return lastShownDayKey != todayKey;
  }
}

class UpdateCheckState {
  const UpdateCheckState({required this.hasUpdate, this.release});

  factory UpdateCheckState.upToDate(AppRelease? release) =>
      UpdateCheckState(hasUpdate: false, release: release);

  factory UpdateCheckState.available(AppRelease release) =>
      UpdateCheckState(hasUpdate: true, release: release);

  final bool hasUpdate;
  final AppRelease? release;
}
