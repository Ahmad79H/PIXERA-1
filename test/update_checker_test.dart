import 'package:flutter_test/flutter_test.dart';
import 'package:pixora/core/models/release.dart';
import 'package:pixora/features/settings/update_checker.dart';

AppRelease release({
  int latestVersionCode = 7,
  String latestVersionName = '7',
  String releaseNotes = 'Notes',
  String downloadUrl = 'https://github.com/p7studio/pixora/releases/download/v7/pixora.apk',
  bool forceUpdate = false,
  bool databaseStopped = false,
  int minSupportedVersionCode = 0,
  String forceMessage = '',
}) {
  return AppRelease(
    latestVersionCode: latestVersionCode,
    latestVersionName: latestVersionName,
    releaseNotes: releaseNotes,
    downloadUrl: downloadUrl,
    forceUpdate: forceUpdate,
    databaseStopped: databaseStopped,
    minSupportedVersionCode: minSupportedVersionCode,
    forceMessage: forceMessage,
  );
}

void main() {
  group('isValidUrlOrEmpty', () {
    test('accepts empty and blank values', () {
      expect(UpdateChecker.isValidUrlOrEmpty(''), isTrue);
      expect(UpdateChecker.isValidUrlOrEmpty('   '), isTrue);
    });

    test('accepts a normal https URL', () {
      expect(UpdateChecker.isValidUrlOrEmpty('https://example.com/app.apk'), isTrue);
      expect(UpdateChecker.isValidUrlOrEmpty('  https://drive.google.com/file/d/12345/view  '), isTrue);
    });

    test('rejects non-https and dangerous schemes', () {
      for (final bad in [
        'http://example.com/app.apk',
        'javascript:alert(1)',
        'file:///sdcard/app.apk',
        'ftp://example.com/app.apk',
        'https://bad',
        'https://localhost/app.apk',
        'https://user:pass@evil.com/app.apk',
        'https://evil..com/app.apk',
        'https://.com/app.apk',
        'https://com./app.apk',
        'https://exa mple.com/app.apk',
        'https://example.com/\u0000app.apk',
        'https://${'a' * 500}.com',
      ]) {
        expect(
          UpdateChecker.isValidUrlOrEmpty(bad),
          isFalse,
          reason: 'should reject "$bad"',
        );
      }
    });
  });

  group('isMandatoryUpdate', () {
    test('is false without a release', () {
      expect(UpdateChecker.isMandatoryUpdate(6, null), isFalse);
    });

    test('is false when the download URL is invalid', () {
      expect(
        UpdateChecker.isMandatoryUpdate(6, release(forceUpdate: true, downloadUrl: 'http://insecure.example.com/a.apk')),
        isFalse,
      );
    });

    test('honors the minimum supported version floor', () {
      expect(UpdateChecker.isMandatoryUpdate(6, release(minSupportedVersionCode: 7)), isTrue);
      expect(UpdateChecker.isMandatoryUpdate(7, release(minSupportedVersionCode: 7)), isFalse);
      expect(UpdateChecker.isMandatoryUpdate(8, release(minSupportedVersionCode: 7)), isFalse);
    });

    test('a stopped database is mandatory even on the latest build', () {
      expect(UpdateChecker.isMandatoryUpdate(7, release(latestVersionCode: 7, databaseStopped: true)), isTrue);
    });

    test('forceUpdate only blocks builds older than the release', () {
      expect(UpdateChecker.isMandatoryUpdate(6, release(latestVersionCode: 7, forceUpdate: true)), isTrue);
      expect(UpdateChecker.isMandatoryUpdate(7, release(latestVersionCode: 7, forceUpdate: true)), isFalse);
      expect(UpdateChecker.isMandatoryUpdate(8, release(latestVersionCode: 7, forceUpdate: true)), isFalse);
    });

    test('forceUpdate with no version code blocks everyone', () {
      expect(UpdateChecker.isMandatoryUpdate(6, release(latestVersionCode: 0, forceUpdate: true)), isTrue);
    });

    test('a non-forced newer release is not mandatory', () {
      expect(UpdateChecker.isMandatoryUpdate(6, release(latestVersionCode: 7)), isFalse);
    });
  });

  group('isUpdateAvailable', () {
    test('covers mandatory and merely newer releases', () {
      expect(UpdateChecker.isUpdateAvailable(6, release(latestVersionCode: 7)), isTrue);
      expect(UpdateChecker.isUpdateAvailable(7, release(latestVersionCode: 7)), isFalse);
      expect(UpdateChecker.isUpdateAvailable(8, release(latestVersionCode: 7)), isFalse);
      expect(UpdateChecker.isUpdateAvailable(6, null), isFalse);
      expect(
        UpdateChecker.isUpdateAvailable(6, release(latestVersionCode: 0, databaseStopped: true)),
        isTrue,
      );
    });
  });

  group('effectiveUpdateMessage', () {
    test('prefers the custom force message, then notes, then the default', () {
      expect(
        UpdateChecker.effectiveUpdateMessage(release(forceMessage: 'Custom', releaseNotes: 'Notes')),
        'Custom',
      );
      expect(UpdateChecker.effectiveUpdateMessage(release(releaseNotes: ' Notes ')), 'Notes');
      expect(
        UpdateChecker.effectiveUpdateMessage(release(releaseNotes: '  ', forceMessage: ' ')),
        contains('Pixora'),
      );
      expect(UpdateChecker.effectiveUpdateMessage(null), contains('Pixora'));
    });
  });

  group('resolve', () {
    test('returns available for a newer release', () {
      final state = UpdateChecker.resolve(currentVersionCode: 6, release: release());
      expect(state.hasUpdate, isTrue);
      expect(state.release, isNotNull);
    });

    test('returns up to date for the same build', () {
      final state = UpdateChecker.resolve(currentVersionCode: 7, release: release());
      expect(state.hasUpdate, isFalse);
    });

    test('returns up to date without a release', () {
      expect(UpdateChecker.resolve(currentVersionCode: 6, release: null).hasUpdate, isFalse);
    });
  });

  group('shouldShowPopup', () {
    const liveAd = PopupAd(
      isActive: true,
      adId: 'ad_1',
      title: 'Promo',
      message: 'Message',
      ctaLabel: 'Learn more',
      ctaUrl: 'https://pixora.example.com/offer',
    );

    test('shows up to the daily cap (default 2)', () {
      expect(
        UpdateChecker.shouldShowPopup(ad: liveAd, shownToday: 0, lastShownAtMs: 0, nowMs: 1000),
        isTrue,
      );
      expect(
        UpdateChecker.shouldShowPopup(ad: liveAd, shownToday: 1, lastShownAtMs: 0, nowMs: 1000),
        isTrue,
      );
      expect(
        UpdateChecker.shouldShowPopup(ad: liveAd, shownToday: 2, lastShownAtMs: 0, nowMs: 1000),
        isFalse,
      );
      expect(
        UpdateChecker.shouldShowPopup(ad: liveAd, shownToday: 5, lastShownAtMs: 0, nowMs: 1000),
        isFalse,
      );
    });

    test('honours a publisher-set daily cap', () {
      const capped = PopupAd(isActive: true, title: 'Promo', maxPerDay: 5);
      expect(
        UpdateChecker.shouldShowPopup(ad: capped, shownToday: 4, lastShownAtMs: 0, nowMs: 1000),
        isTrue,
      );
      expect(
        UpdateChecker.shouldShowPopup(ad: capped, shownToday: 5, lastShownAtMs: 0, nowMs: 1000),
        isFalse,
      );
    });

    test('honours the minimum gap between two popups', () {
      const gapped = PopupAd(isActive: true, title: 'Promo', minIntervalMinutes: 60);
      const now = 1700000000000;
      expect(
        UpdateChecker.shouldShowPopup(
          ad: gapped,
          shownToday: 0,
          lastShownAtMs: now - 30 * 60 * 1000,
          nowMs: now,
        ),
        isFalse,
      );
      expect(
        UpdateChecker.shouldShowPopup(
          ad: gapped,
          shownToday: 0,
          lastShownAtMs: now - 90 * 60 * 1000,
          nowMs: now,
        ),
        isTrue,
      );
    });

    test('requires an active ad with a title', () {
      expect(
        UpdateChecker.shouldShowPopup(ad: null, shownToday: 0, lastShownAtMs: 0, nowMs: 1),
        isFalse,
      );
      expect(
        UpdateChecker.shouldShowPopup(
          ad: const PopupAd(isActive: false, title: 'Promo'),
          shownToday: 0,
          lastShownAtMs: 0,
          nowMs: 1,
        ),
        isFalse,
      );
      expect(
        UpdateChecker.shouldShowPopup(
          ad: const PopupAd(isActive: true, title: '  '),
          shownToday: 0,
          lastShownAtMs: 0,
          nowMs: 1,
        ),
        isFalse,
      );
    });

    test('rejects an invalid CTA url', () {
      expect(
        UpdateChecker.shouldShowPopup(
          ad: const PopupAd(isActive: true, title: 'Promo', ctaUrl: 'http://insecure.example.com'),
          shownToday: 0,
          lastShownAtMs: 0,
          nowMs: 1,
        ),
        isFalse,
      );
    });
  });

  group('isPublisherAccount', () {
    test('accepts the owner account case-insensitively and trimmed', () {
      expect(UpdateChecker.isPublisherAccount('shitassguy1@gmail.com'), isTrue);
      expect(UpdateChecker.isPublisherAccount('  SHITASSGUY1@GMAIL.COM '), isTrue);
    });

    test('accepts every developer account', () {
      expect(UpdateChecker.isPublisherAccount('prabhatrsingh16@gmail.com'), isTrue);
      expect(UpdateChecker.isPublisherAccount('ahmadhassandev1@gmail.com'), isTrue);
      expect(UpdateChecker.isPublisherAccount('  PRABHATRSINGH16@GMAIL.COM '), isTrue);
      expect(UpdateChecker.publisherEmails.length, 3);
    });

    test('rejects unverified, empty, and unrelated accounts', () {
      expect(UpdateChecker.isPublisherAccount('shitassguy1@gmail.com', verified: false), isFalse);
      expect(UpdateChecker.isPublisherAccount(null), isFalse);
      expect(UpdateChecker.isPublisherAccount(''), isFalse);
      expect(UpdateChecker.isPublisherAccount('other@example.com'), isFalse);
    });
  });
}
