# Pixora — Flutter rebuild

Private reading shelf + end-to-end encrypted 2-person **Focus Room**, rebuilt in Flutter
against Ahmad's **existing** Firebase project (`pixora-da293`, default Firestore database).

## Build status

Every number below was produced by running the command in this repository. Anything not
verified is labelled as such.

| Check | Command | Result |
|---|---|---|
| Static analysis | `flutter analyze` | 0 errors, 1 info (`unused_element_parameter` on `_AgeLabel.staleAfter`) |
| Dart tests | `flutter test` | **48 / 48 passing** |
| Kotlin unit tests | `./gradlew :app:testDebugUnitTest` | **15 / 15 passing** |
| Release APK | `flutter build apk --release` | Built; see "Release signing" for the certificate |
| Device run | — | **Unverified.** No Android device or emulator in the build sandbox; the engine's runtime behaviour is reasoned about from code, not observed |

Toolchain actually used: Flutter 3.35.4 / Dart 3.9.2, Gradle 8.12, AGP 8.9.1, Kotlin 2.1.0,
JDK 17, minSdk 24, targetSdk 35, version `6.0.0+6`.

### Notes on running the Kotlin tests in a constrained sandbox

`android/gradle.properties` requests `-Xmx8G -XX:MaxMetaspaceSize=4G`, which is larger than
the 8 GB container total and made the Gradle daemon get OOM-killed (`dmesg` confirms
`Out of memory: Killed process (java)`). The tests pass with a smaller heap:

```bash
cd android
JAVA_HOME=/usr/lib/jvm/java-17-openjdk-amd64 ./gradlew :app:testDebugUnitTest --no-daemon \
  -Dorg.gradle.jvmargs="-Xmx2200m -XX:MaxMetaspaceSize=700m" \
  -Dkotlin.daemon.jvm.options="-Xmx512m" --max-workers=2
```

`JAVA_HOME` matters too: with the default Java 21 JRE on PATH, Gradle fails with
`Toolchain installation '/usr/lib/jvm/java-21-openjdk-amd64' does not provide the required
capabilities: [JAVA_COMPILER]`.

## Backend contract (unchanged)

| Setting | Value |
|---|---|
| Project ID | `pixora-da293` |
| Project number | `623297213169` |
| Android package / applicationId | `com.p7studio.pixora` |
| Android SDK app id | `1:623297213169:android:f0833da68f685a5d056f50` |
| Web OAuth client (Google Sign-In) | `623297213169-o1apsplosclv2kcssh5ndln5gnnjkem2.apps.googleusercontent.com` |
| Firestore database | `(default)` — `FirebaseFirestore.instance` only, never a named DB |
| Config file | `android/app/google-services.json` (owner-supplied, committed) |
| Publisher account (matches deployed rules) | `shitassguy1@gmail.com` |

No collection, field, document shape or security rule was invented or modified. All paths are
built in `lib/core/firebase/firestore_refs.dart` and mirrored natively in
`android/.../engine/FirestoreRoomClient.kt`.

## Crypto — wire compatible, vectors verified

`lib/core/crypto/folio_crypto.dart` and `android/.../engine/FolioCrypto.kt` implement the identical
scheme: `SHA-256("folio_auth_v2:code:password")` pass hash, PBKDF2-HMAC-SHA256
(`folio_enc_v2:code`, 10 000 iters, 32 bytes), AES-256-GCM, `v1:<b64 iv>:<b64 ct||tag>`.

`test/crypto_test.dart` passes **byte-identically** against the spec vectors:

```
passHash 9cbb3871432c650b681dab0edb2f0a28497a3b41e34c5ec3e5ab965a4fc7fb97  ✓
PBKDF2   26b869f2ee944fa120052ebbd9211a5eafc57b712bfb87ec49e279e6843f0a64  ✓
AES-GCM  fixed-IV ciphertext (base64)                                      ✓
round-trip / wrong password throws / tamper throws / size guard <= 21500   ✓
```

The scheme is unchanged and must stay that way: it is the wire format shared with the existing
native clients.

## What is implemented

**Dart** (`lib/`)

- `main.dart` — Firebase bootstrap, error-widget installation, `ProviderScope`, real installed
  version read via `package_info_plus`; a failed bootstrap renders a readable screen.
- `app.dart` — theme scope, 3-tab shell, mandatory-update / blocked-account gates, once-per-day
  popup ad.
- `core/theme/` — Light / Dark / Brutalist tokens, `GlassCard`, `StatusPill`, `CompletionRing`,
  `BookCover` gradients, `PrimaryButton`, `EmptyState`, formatters.
- `core/version/app_version.dart` — single source of the installed build number. The update gate,
  Settings → Build version and the Updates screen all read this; nothing hardcodes `6` any more.
- `core/crypto/`, `core/models/` (book, room, telemetry, profile, release), `core/session/`
  (prefs + secure storage), `core/firebase/` (bootstrap + typed refs).
- `features/auth/` — Google-only sign-in with `serverClientId`, actionable `DEVELOPER_ERROR`
  message, lazily constructed `GoogleSignIn`.
- `features/library/` — SQLite (`pixora_library.db`, starts empty), stats ring, filter chips,
  search, hidden 10-digit-code entry, 6s long-press entry, full book editor bottom sheet.
- `features/focus/` — create/join with 2-member cap, permission+consent gate, dashboard with
  partner/self cards, per-member sync toggles, stale marker, 24h screen-time sheet, disconnect.
  The self card prefers the live local engine snapshot; age labels tick every second.
- `features/settings/` — Profile with debounced username claim, Updates, Developer Panel.
- `features/gates/` — mandatory update, blocked account, popup ad.
- `services/sync_service.dart` — MethodChannel `com.pixora/sync` + EventChannel status stream.

**Kotlin** (`android/app/src/main/kotlin/com/p7studio/pixora/`)

- `FocusSyncService` — foreground service with immediate `startForeground` on every start and
  recovery path, 6s/30s heartbeats, screen-off final flush, cadence + watchdog + call monitors,
  single-flight publisher, connectivity gate that keeps only the latest pending payload, auth
  observer, 5s local self-tick that reconciles missed lock/unlock broadcasts without ever touching
  `lastSyncedAtMs`, bounded 1.5s×40 unlock recheck for swipe-only keyguard dismissal.
- `SyncStatusBridge` — synchronized read-modify-write of the status snapshot.
- `SyncWatchdogReceiver` — non-waking `ELAPSED_REALTIME` alarm; boot/package-replace recovery only
  when session + consent + permissions + auth + gates pass and the device is unlocked.
- `SyncKeepAliveWorker`, `SyncCadenceStateMachine`, `SyncPrefs`, `SyncMethodChannel`,
  `FirestoreRoomClient`, `FolioCrypto`, `PermissionHelper`, `UsageTelemetryTracker`.

## Release signing

The keystore is **never** committed (`android/release-key.jks` and `android/key.properties` are
gitignored).

`android/app/build.gradle.kts` reads `android/key.properties` when present and otherwise falls
back to the debug signing config so `flutter build apk --release` still succeeds. The certificate
that signed the current APK is reported in the commit message / handover notes, together with its
SHA-1. It is **not** the original owner keystore: the repository never contained one, so a fresh
key was generated in the build sandbox. See "Known gaps" below for what that implies.

## Known gaps and risks

- **Google Sign-In will fail on the generated-key APK.** Firebase's registered Android OAuth
  client was minted for the owner's original keystore SHA-1, and the APK here is signed with a new
  key, so the play-services auth flow raises `ApiException: 10` / `DEVELOPER_ERROR`. It works
  once either the original keystore is supplied or this build's SHA-1 + SHA-256 are registered in
  the Firebase project and a matching Android OAuth client exists.
- **Nothing has run on a physical device.** Background-sync behaviour (Doze, OEM battery managers,
  screen-off flush, watchdog recovery) is designed and unit-tested at the state-machine level but
  not observed on hardware.
- **Native status bridge is not covered by tests.** `./gradlew test` exercises
  `SyncCadenceStateMachine` and `UsageTelemetryTracker` only; `SyncStatusBridge` and
  `FocusSyncService` need instrumentation tests, which were deliberately not added.
