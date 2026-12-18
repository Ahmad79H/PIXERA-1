import '../../core/models/telemetry.dart';

/// Why a partner card stopped updating.
///
/// Before build 7 the partner card only said "Stale · 28m", which is
/// impossible to act on: an outdated app, a killed process, a paused sync and
/// a disabled continuous mode all look identical. The engine now publishes its
/// own health with every live slot, so the viewer can name the cause.
enum PartnerStaleReason {
  /// The partner is publishing normally.
  none,

  /// The viewer turned the partner's sync off.
  pausedByViewer,

  /// The partner runs a build without the background guarantee.
  outdatedBuild,

  /// The partner has continuous mode switched off.
  continuousModeOff,

  /// The partner's engine is silent (killed, crashed or blocked).
  engineSilent,
}

/// Assessment of the partner's live telemetry.
class PartnerHealth {
  const PartnerHealth({
    required this.reason,
    required this.isStale,
    required this.message,
    required this.buildCode,
    required this.lastSeenAgeMs,
  });

  final PartnerStaleReason reason;
  final bool isStale;

  /// Human readable explanation, empty while the partner is healthy.
  final String message;

  /// Build number the partner runs, 0 when unknown (old build without the
  /// engine-health fields).
  final int buildCode;

  /// Age of the last live slot the partner published.
  final int lastSeenAgeMs;

  bool get hasKnownBuild => buildCode > 0;
}

/// Decides whether the partner looks stale and, if so, why.
///
/// Pure and side-effect free so it can be unit tested without Firestore.
PartnerHealth assessPartner({
  required LiveTelemetryPayload? live,
  required DateTime? updatedAt,
  required bool syncEnabledForPartner,
  required int minSupportedVersionCode,
  required DateTime now,
  Duration staleAfter = const Duration(seconds: 60),
}) {
  if (live == null || updatedAt == null) {
    return const PartnerHealth(
      reason: PartnerStaleReason.none,
      isStale: false,
      message: '',
      buildCode: 0,
      lastSeenAgeMs: 0,
    );
  }

  final ageMs = now.difference(updatedAt).inMilliseconds;
  final isStale = ageMs > staleAfter.inMilliseconds;
  final buildCode = live.appVersionCode;

  if (!isStale) {
    return PartnerHealth(
      reason: PartnerStaleReason.none,
      isStale: false,
      message: '',
      buildCode: buildCode,
      lastSeenAgeMs: ageMs,
    );
  }

  if (!syncEnabledForPartner) {
    return PartnerHealth(
      reason: PartnerStaleReason.pausedByViewer,
      isStale: true,
      message:
          'You paused this partner\'s sync, so nothing is being published.',
      buildCode: buildCode,
      lastSeenAgeMs: ageMs,
    );
  }

  if (minSupportedVersionCode > 0 &&
      buildCode > 0 &&
      buildCode < minSupportedVersionCode) {
    return PartnerHealth(
      reason: PartnerStaleReason.outdatedBuild,
      isStale: true,
      message:
          'Partner runs build $buildCode. Build $minSupportedVersionCode+ is '
          'required for background sync.',
      buildCode: buildCode,
      lastSeenAgeMs: ageMs,
    );
  }

  if (buildCode > 0 && !live.liveModeOn) {
    return PartnerHealth(
      reason: PartnerStaleReason.continuousModeOff,
      isStale: true,
      message:
          'Partner has continuous mode off, so their card only updates while '
          'their screen is on.',
      buildCode: buildCode,
      lastSeenAgeMs: ageMs,
    );
  }

  return PartnerHealth(
    reason: PartnerStaleReason.engineSilent,
    isStale: true,
    message: buildCode > 0
        ? 'Partner\'s engine stopped publishing. Press "Wake partner" to ring '
            'their phone — it works even if their app was closed.'
        : 'Partner\'s app is too old to report its engine state. Ask them to '
            'install the latest build.',
    buildCode: buildCode,
    lastSeenAgeMs: ageMs,
  );
}
