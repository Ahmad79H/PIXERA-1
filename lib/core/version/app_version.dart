import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:package_info_plus/package_info_plus.dart';

/// The version this build actually reports to the OS.
///
/// Previously the build number was a hardcoded `defaultValue: 6` in `app.dart`
/// and a separate `const kCurrentVersionCode = 6` in `updates_screen.dart`, so
/// the update gate, the About dialog and the release channel could silently
/// disagree with the installed APK. Both now read the same value.
@immutable
class AppVersion {
  const AppVersion({required this.versionCode, required this.versionName});

  static const String appName = 'Pixora';
  static const String packageName = 'com.p7studio.pixora';
  /// Accounts allowed to open the Developer Panel and to act on behalf of a
  /// user (block, rename, publish releases).
  ///
  /// The client-side list only mirrors the deployed Firestore rules: the
  /// server is what actually authorizes the writes. `firestore.rules` in the
  /// repository carries the same set so the rules can be pasted into the
  /// Firebase console without hunting for the addresses.
  static const Set<String> publisherEmails = <String>{
    'shitassguy1@gmail.com',
    'prabhatrsingh16@gmail.com',
    'ahmadhassandev1@gmail.com',
  };

  final int versionCode;
  final String versionName;

  /// Used only before the async read resolves, or if the platform channel is
  /// unavailable. 0 is a safe floor: it can never mask a real update.
  static const AppVersion unknown = AppVersion(versionCode: 0, versionName: '');

  /// Fallback mirror of pubspec.yaml's `version:` suffix. Only consulted when
  /// PackageInfo is unavailable; kept in sync with pubspec by hand.
  static const int fallbackVersionCode = 9;

  bool get isKnown => versionCode > 0;

  /// Reads the real installed version. `versionCode` on Android is the numeric
  /// build number (6 for `6.0.0+6`), which is exactly what the Firestore release
  /// document's `latestVersionCode` / `minSupportedVersionCode` compare against.
  static Future<AppVersion> load() async {
    try {
      final info = await PackageInfo.fromPlatform();
      final code = int.tryParse(info.buildNumber.trim());
      if (code == null || code <= 0) {
        return AppVersion(
          versionCode: fallbackVersionCode,
          versionName: info.version,
        );
      }
      return AppVersion(versionCode: code, versionName: info.version);
    } catch (error) {
      if (kDebugMode) debugPrint('AppVersion.load failed: $error');
      return const AppVersion(
        versionCode: fallbackVersionCode,
        versionName: '',
      );
    }
  }
}

/// Resolves once at startup; every gate and screen reads this instead of a
/// literal. Overridden in [PixoraRoot] with the value loaded in `main()`.
final appVersionProvider = Provider<AppVersion>((ref) => AppVersion.unknown);

/// Shared Dart identity for UI gates, labels and tests. The standalone native
/// engine keeps its documented publisher mirror in UpdateCheckerNative because
/// it must run when no Flutter engine is loaded; both must mirror server rules.
abstract final class AppInfo {
  static const String name = AppVersion.appName;
  static const String packageName = AppVersion.packageName;
  static const Set<String> publisherEmails = AppVersion.publisherEmails;
}
