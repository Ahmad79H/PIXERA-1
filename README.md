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

`android/gradle.properties` is tuned for small containers (`-Xmx2200m -XX:MaxMetaspaceSize=700m`);
the earlier 8 GB heap request made the Gradle daemon get OOM-killed in an 8 GB sandbox. The
plain command is now:

```bash
cd android
JAVA_HOME=/usr/lib/jvm/java-17-openjdk-amd64 ./gradlew :app:testDebugUnitTest --no-daemon
```

`JAVA_HOME` matters: with the default Java 21 JRE on PATH, Gradle fails with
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

## Background guarantee (continuous sync)

The Focus Room must survive a locked screen, a swiped-away app, an offline hour and an OEM
process kill. Four mechanisms cooperate, all of them native (a Flutter isolate dies with the
process):

| Layer | What it does | Where |
| --- | --- | --- |
| Foreground service | The engine itself, promoted to the foreground on every start, `START_STICKY` so the system restarts it too | `engine/FocusSyncService.kt` |
| Continuous mode ("live mode") | Holds a **bounded, self-renewing partial wake lock** for the whole session so Doze cannot freeze the cadence; the cadence keeps publishing while the screen is off (30 s locked heartbeat instead of the 6 s live one) | `SyncPrefs.liveMode`, `ensureHoldWakeLock()` |
| Keep-alive alarm | An `AlarmManager` alarm that **outlives the process**. Every minute it checks the engine heartbeat and the engine PID: a dead PID means the process was killed, and the service is started again. A live-but-quiet PID only gets a nudge | `engine/KeepAliveReceiver.kt`, `engine/KeepAlivePolicy.kt` |
| Watchdog + WorkManager | In-process recovery ladder and an expedited worker for the Android 12+ background-start restriction | `engine/SyncWatchdogReceiver.kt`, `engine/SyncKeepAliveWorker.kt` |

The keep-alive alarm is scheduled with **`setAlarmClock`** while continuous mode is on. That is
deliberate: a plain exact idle alarm is deferred to roughly one wakeup per 9 minutes in deep
Doze, so the room would come back minutes late after every process kill. `setAlarmClock` is not
throttled by Doze and needs no permission. The price is one alarm icon in the status bar — the
owner's explicit trade for always-on reliability. The engine also re-arms the ladder itself if it
notices the alarm has stopped ticking.

The session wake lock carries a 2 hour timeout and is renewed by the self-tick every 30 minutes:
a healthy session never loses it, and a missed release can never keep the CPU awake forever.

Two bugs that made "the app stops after a few hours" are fixed here as well:

1. **The sign-out race.** `FirebaseAuth.currentUser == null` was treated as a sign-out even when
   it only meant "the process restarted and the session has not been restored yet". The engine
   wiped the room session and stopped. There is now a 15 s grace period, and only a persistent null
   counts as a sign-out.
2. **The screen-off policy.** The cadence used to be cancelled the moment the screen went off, so
   the "live" room silently died after a couple of hours. In continuous mode the cadence survives
   the lock, the wake lock keeps the CPU out of Doze, and the keep-alive alarm resurrects the
   service if the OEM kills it anyway.

Offline behaviour is unchanged and deliberate: the latest state wins (one flush on reconnect, never
a queue of stale ticks).

### Permissions that matter for a week-long session

| Permission | Why | Where to grant |
| --- | --- | --- |
| Usage access (`PACKAGE_USAGE_STATS`) | Reads the foreground app | Settings → App special access → Usage access |
| Battery optimization exemption | Without it Android freezes the app after a few hours | Settings → Apps → Pixora → Battery → Unrestricted |
| Notifications (`POST_NOTIFICATIONS`) | Android 13+ needs it to show the ongoing sync notification | Requested in-app |
| Exact alarms (`SCHEDULE_EXACT_ALARM`) | Keeps the keep-alive ladder punctual through Doze | Settings → Alarms & reminders → Pixora |
| OEM auto-start | Xiaomi/Oppo/vivo/Huawei have their own switch | Vendor settings (in-app link tries the vendor screen) |

Settings → *Sync reliability* shows the live proof of life: engine heartbeat age, keep-alive age,
how many times the engine had to be resurrected, and why it stopped the last time.

### Seeing why a partner went stale (build 7)

Before build 7 a frozen partner card only said `Stale · 28m`, which is impossible to act on: an
outdated app, a killed process, a paused sync and a disabled continuous mode all look identical.

Every live slot now carries the publisher's own health — app build, engine heartbeat, keep-alive
tick, engine restart count and whether continuous mode is on — so the viewer can name the cause:

| Signal in the slot | What the partner card says |
| --- | --- |
| Build number < `minSupportedVersionCode` | "Partner runs build 6. Build 7+ is required for background sync." |
| Sync control switched off by the viewer | "You paused this partner's sync, so nothing is being published." |
| `liveModeOn == false` | "Partner has continuous mode off, so their card only updates while their screen is on." |
| Current build, no heartbeat | "Partner's engine stopped publishing. Ask them to reopen Pixora and turn off battery optimisation." |

The dashboard also shows a **Partner engine** card with the build, continuous-mode state, age of the
last publish, restart count and keep-alive age, and the permission gate now lists the OEM steps
(Samsung "Never sleeping apps", Xiaomi/Oppo autostart, Huawei app launch) that still kill the
engine even on a current build.

The old slot format is still readable, so a partner on build 6 simply shows "Build unknown" and the
generic hint. The publisher can close the gap with the forced-update gate: *Developer panel →
Broadcast update* publishes `app_config/release` with `minSupportedVersionCode`, `forceUpdate` and
the download URL, and the native engine treats a mandatory update as a reason to stop rather than
to pretend the room is alive.

### Hard limits (no app can beat these)

- **Force stop / "Clear app data"** from Android settings kills the service *and* cancels its
  alarms. Android does not allow an app to undo this.
- **"Clear all" from the launcher** keeps the foreground service and the alarms alive on most
  ROMs, but some OEM battery managers (Xiaomi, Oppo, vivo) still kill the process when the app is
  swiped away. That is exactly what the keep-alive alarm and the auto-start switch exist for.
- **A reboot** is survived: the keep-alive receiver re-arms itself on `BOOT_COMPLETED`.
- **Doze** never enters while the session wake lock is held. Once the process is killed, the
  alarm-clock ladder still fires roughly every minute.
- **iOS** cannot do any of this. This repository ships Android only.

### Play Console notes (for a release)

- The foreground service uses `foregroundServiceType="specialUse"`. Play requires a declaration
  and a justification for this type: state that the Focus Room is a continuous, user-initiated
  shared session that must keep publishing while the screen is off.
- `REQUEST_IGNORE_BATTERY_OPTIMIZATIONS` is accepted by Play when the exemption is the **core
  functionality** of the app (here: the continuous session itself). The in-app screen asks for
  it with a plain explanation.
- `SCHEDULE_EXACT_ALARM` is a user-grantable permission on Android 12+; the app asks for it in
  the permission gate. The keep-alive ladder works without it (it falls back to a doze-allowed
  idle alarm).
- `setAlarmClock` needs no permission but shows the alarm icon in the status bar.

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
