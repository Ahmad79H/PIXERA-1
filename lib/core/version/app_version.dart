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

  final int versionCode;
  final String versionName;

  /// Used only before the async read resolves, or if the platform channel is
  /// unavailable. 0 is a safe floor: it can never mask a real update.
  static const AppVersion unknown = AppVersion(versionCode: 0, versionName: '');

  /// Fallback mirror of pubspec.yaml's `version:` suffix. Only consulted when
  /// PackageInfo is unavailable; kept in sync with pubspec by hand.
  static const int fallbackVersionCode = 6;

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
