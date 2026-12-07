# Pixora — Flutter rebuild

Private reading shelf + end-to-end encrypted 2-person **Focus Room**, rebuilt in Flutter
against Ahmad's **existing** Firebase project (`pixora-da293`, default Firestore database).

> **STATUS: PARTIAL BUILD — P0 in progress, not finished.**
> This session ran out of execution budget before the release APK could be built and pushed.
> See "What remains" at the bottom. Nothing here is a mockup: all committed Dart/Kotlin is real
> and `flutter analyze` reports **0 errors**, `flutter test` passes **11/11**.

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

## What is implemented

**Dart** (`lib/`)
- `main.dart`, `app.dart` — Firebase bootstrap, theme scope, 3-tab shell, gates, once-per-day popup ad.
- `core/theme/` — Light / Dark / Brutalist tokens exactly as specified, `GlassCard`, `StatusPill`,
  `CompletionRing`, `BookCover` gradients, `PrimaryButton`, `EmptyState`, formatters.
- `core/crypto/`, `core/models/` (book, room, telemetry, profile, release), `core/session/` (prefs +
  secure storage), `core/firebase/` (bootstrap + typed refs).
- `features/auth/` — Google-only sign-in with `serverClientId`, actionable DEVELOPER_ERROR message.
- `features/library/` — SQLite (`pixora_library.db`, starts empty), stats ring, filter chips, search,
  hidden 10-digit-code entry, 6s long-press entry, full book editor bottom sheet.
- `features/focus/` — create/join with 2-member cap, permission+consent gate, dashboard with
  partner/self cards, per-member sync toggles, stale >60s marker, 24h screen-time sheet, disconnect.
- `features/settings/` — Profile with debounced username claim, Updates, Developer Panel, `UpdateChecker`.
- `features/gates/` — mandatory update, blocked, popup ad.
- `services/sync_service.dart` — MethodChannel `com.pixora/sync` + EventChannel status stream.

**Kotlin** (`android/app/src/main/kotlin/com/p7studio/pixora/`) — full port with the mandated fixes:
`FocusSyncService` (immediate `startForeground`, 6s/30s heartbeats in constants, screen-off final
flush, unlock resume **without** forcing `syncEnabled`, connectivity gate + single reconnect flush,
single-flight publisher, auth gate, `stopService`, wake lock 10s/7.5s timeout, idempotent start,
stale threshold 30s), `SyncCadenceStateMachine`, `UsageTelemetryTracker` (24h aggregation),
`SyncKeepAliveWorker`, `SyncWatchdogReceiver`, `SyncPrefs`, `FirestoreRoomClient`, `FolioCrypto`,
`SyncMethodChannel`, `SyncStatusBridge`, `PermissionHelper`. Manifest: FGS specialUse + subtype,
POST_NOTIFICATIONS, WAKE_LOCK, BOOT_COMPLETED, REQUEST_IGNORE_BATTERY_OPTIMIZATIONS,
PACKAGE_USAGE_STATS — **no** `QUERY_ALL_PACKAGES`.

## Verified in this session

| Check | Result |
|---|---|
| `flutter analyze` | **0 errors** (6 infos/warnings: `unnecessary_underscores` ×2, unused imports) |
| `flutter test` | **11 / 11 passed** (crypto vectors + payload/decrypt/size-guard) |
| `flutter build apk --debug` | **succeeded** — native engine + manifest compile |
| `flutter build apk --release` | **NOT RUN** — out of budget |
| push to `shitassguy1-blip/Pixora-Ahmad` | **NOT DONE** — out of budget |

## Build & run

```bash
cd flutter_app
flutter pub get
flutter test
flutter build apk --release      # → build/app/outputs/flutter-apk/app-release.apk
```
Release signing reads `android/key.properties` if present and silently falls back to debug keys
otherwise, so a release APK always builds. Keystores and passwords are git-ignored.

## What remains (honest list)

**P0 gaps**
1. `flutter build apk --release` + push the tree to the output repo.
2. `room_join_test.dart`, `publish_planner_test.dart`, `usage_aggregation_test.dart`,
   `update_checker_test.dart` — the pure logic is written and unit-testable but the test files
   are not added yet.
3. Release keystore: the owner's registered SHA-1 (`7C:4F:...:3A:AA`) belongs to his release key.
   To make Google Sign-In work on the shipped APK it must be signed with that key (or the new
   SHA-1 added in the Firebase console).
4. `PIXORA_VERSION_CODE` is hardcoded (`6`, from `pubspec.yaml`); wire it to `package_info` or a
   build define.

**P1/P2**: notification-permission prompt flow, OEM "keep sync alive" guidance screen, update
notification, developer-panel "edit username" (block/unblock present), wide-screen layouts,
widget tests.

**Design decisions documented**
- `UpdateChecker.publisherEmails` includes `shitassguy1@gmail.com` (the owner's account). The
  deployed Firestore rules authorize that account as publisher; the legacy AI Studio addresses
  have no server-side publisher rights.
- Web preview uses explicit `FirebaseOptions`; Android reads `google-services.json`.
