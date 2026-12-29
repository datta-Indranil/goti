# Releasing GOTI

A **release candidate** is a set of release builds from the `Release candidate` workflow (`.github/workflows/release.yml`). Nothing is published by it: on a version tag it creates a **draft** GitHub release, otherwise the files are workflow artifacts. Uploading to Google Play, the App Store or the Microsoft Store is a separate, manual step (checklist: [RELEASE_CHECKLIST.md](RELEASE_CHECKLIST.md), store texts: [STORE_LISTING.md](STORE_LISTING.md)).

## 1. Version

Each release changes three places, and a test fails if the first two disagree:

1. `version:` in `pubspec.yaml`: `0.6.0+6` = version name + build number. The build number must grow with every store upload (it becomes Android's `versionCode` and the App Store build number).
2. `AppInfo.version` / `AppInfo.build` in `lib/core/app_info.dart` (shown in Settings › About).
3. A `## 0.6.0 — date` section in `CHANGELOG.md` (used as the draft release notes).

The workflow refuses a tag that doesn't match `pubspec.yaml` (`v0.6.0` ↔ `0.6.0`).

## 2. One-time setup

### Build configuration (GitHub repository variables)

Settings › Secrets and variables › Actions › **Variables** (not secrets: they end up in the app):

| Variable | Example | Notes |
|---|---|---|
| `SUPABASE_URL` | `https://xyz.supabase.co` | empty = guest-only build |
| `SUPABASE_PUBLISHABLE_KEY` | `sb_publishable_…` | the publishable/anon key only; secret keys are refused |
| `TILE_STYLE_URL` | `https://tiles.openfreemap.org/styles/liberty` | default when empty |
| `ROUTING_PROVIDER` | `valhalla` | `goti`, `valhalla` or `none`. Empty = `valhalla` with the public FOSSGIS server |
| `ROUTING_BASE_URL` | `https://valhalla1.openstreetmap.de` | Valhalla only, https. Empty with an empty provider = the FOSSGIS server |
| `GEOCODER_BASE_URL` | `https://photon.komoot.io` | place search (Photon), https. Empty = the public komoot server |
| `OFFLINE_MAP_DOWNLOADS` | `false` | only for tile providers that allow bulk downloads |
| `PRIVACY_CONTACT` | `privacy@example.org` | shown in the privacy policy; required for store builds |

`tool/check_release_config.dart` checks these with the app's own rules before anything is built (`--store` also requires a backend and the contact).

### Android upload key

Create it once, keep it somewhere safe (with its passwords), and never commit it:

```bash
keytool -genkeypair -v -keystore upload-keystore.jks -keyalg RSA -keysize 2048 \
  -validity 10000 -alias upload
```

Use **Play App Signing**: Google keeps the key that signs what users install, and this upload key only proves uploads come from you (Google can reset it if it is lost).

- **CI:** repository *secrets* `ANDROID_KEYSTORE_BASE64` (`base64 -w0 upload-keystore.jks`), `ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_ALIAS`, `ANDROID_KEY_PASSWORD`.
- **Your machine:** copy `android/key.properties.example` to `android/key.properties` (git-ignored) and fill it in.

Without a key, release builds are signed with the debug key (fine for testing on your own phones, refused by Google Play), and the APK's file name says `test-signed`. Store builds (`v*` tags, or "store" ticked when running the workflow) set `GOTI_REQUIRE_RELEASE_SIGNING=true` and fail instead.

### Apple (iOS and macOS)

Needs an Apple Developer account and a Mac with Xcode. Bundle id: `app.goti.goti` for both.

1. Open `ios/Runner.xcworkspace` (and `macos/Runner.xcworkspace`), select the Runner target › Signing & Capabilities, choose your team. Background Modes › Location updates (iOS) and the App Sandbox entitlements (macOS) are already configured.
2. iOS: `flutter build ipa --dart-define-from-file=env/release.json`, then upload `build/ios/ipa/*.ipa` with Xcode's Organizer or Transporter.
3. macOS: `flutter build macos --release --dart-define-from-file=env/release.json`, then in Xcode Product › Archive, and either submit to the Mac App Store or export with Developer ID and notarise for direct download.

The workflow builds both **unsigned**, which proves they compile and lets you inspect them; signing in CI (an App Store Connect API key and certificates as secrets) is deliberately not set up yet.

### Windows

The workflow produces a zip of the release folder, which runs on 64-bit Windows 10/11 (maps need a Vulkan 1.1 driver). For the Microsoft Store, package it as MSIX (for example with the `msix` pub package or Microsoft's MSIX Packaging Tool) and submit it; the Store signs it. To distribute outside the Store without SmartScreen warnings, sign the executable or MSIX with a code-signing certificate.

### Server (Supabase): accounts, sync and Community

Without a server, GOTI works as a guest app: recording, history, routes and analytics stay on the phone, and Community says there's no server. To turn on accounts, sync and Community:

1. **Create a project** at supabase.com (free plan is enough for testing). Pick a region near your riders (for Bangladesh, Singapore or Mumbai). Write down the **database password** you choose.
2. **Repository settings** (Settings › Secrets and variables › Actions):
   - Secret `SUPABASE_ACCESS_TOKEN`: create one at supabase.com/dashboard/account/tokens.
   - Secret `SUPABASE_DB_PASSWORD`: the password from step 1.
   - Variable `SUPABASE_PROJECT_REF`: the id in the project's URL (Project Settings › General › Project ID).
   - Optional secret `ORS_API_KEY` (openrouteservice), only if you want `ROUTING_PROVIDER=goti`.
3. **Actions › Deploy backend › Run workflow** (`.github/workflows/backend.yml`). It links the project, applies every migration (tables, security rules, PostGIS, the photo bucket), pushes the sign-in email settings from `supabase/config.toml` (6-digit codes and GOTI's templates; if the CLI can't, the run warns and you paste `supabase/templates/*.html` under Authentication › Email Templates), and deploys the `route` and `delete-account` functions.
4. **Variables for the app:** `SUPABASE_URL` = `https://<project-ref>.supabase.co`, `SUPABASE_PUBLISHABLE_KEY` = the publishable (anon) key from Project Settings › API Keys, and `PRIVACY_CONTACT`.
5. **Run Release candidate** again (with `test_release` for phones). The new build has sign-up, sync and Community.

Before many real users: a custom SMTP provider for sign-in codes (Supabase's built-in sender allows only a few emails an hour and is meant for testing), the nightly tombstone purge (DATABASE.md §7b) and backups (MAPS_ROUTING_AND_COSTS.md §6). Free projects pause after a week without activity.

## 3. Cut a release candidate

```bash
git tag v0.6.0 && git push origin v0.6.0
```

or Actions › Release candidate › Run workflow (choose "store" and/or the Android emulator smoke test).

The workflow runs every CI check, writes and checks `env/release.json`, builds, and on a tag drafts a release with:

| File | What it is |
|---|---|
| `goti-0.6.0-android-upload-signed.apk` (or `-test-signed.apk`) | install directly on Android phones |
| `goti-0.6.0-android.aab` | for Google Play (only when signed with the upload key) |
| `goti-0.6.0-android-symbols.zip` | to read crash stack traces (the Dart code is obfuscated) |
| `goti-0.6.0-windows-x64.zip` | unzip and run `goti.exe` |
| `goti-0.6.0-macos-unsigned.zip` | `GOTI.app`; macOS asks before opening an unsigned app (right-click › Open) |
| `goti-0.6.0-ios-unsigned.zip` | `Runner.app`; can't be installed without signing, shows the build works |
| `SHA256SUMS.txt` | checksums of the above |

Reading an obfuscated Android stack trace:

```bash
flutter symbolize -i stacktrace.txt -d symbols/android/app.android-arm64.symbols
```

### Test builds for phones

Run **Release candidate** with **test_release** ticked (and **store** not ticked). Besides the usual artifacts, the run creates a GitHub **pre-release** named `test-<version>.<run number>` with three Android APKs, downloadable on a phone without signing in to GitHub:

| File | For |
|---|---|
| `goti-<version>-android-arm64-test-signed.apk` | Most phones (64-bit ARM), about a third of the universal size |
| `goti-<version>-android-32bit-test-signed.apk` | Older 32-bit phones |
| `goti-<version>-android-test-signed.apk` | Any phone (universal, largest) |

The repository is public, so anyone with the link can download these. They are signed with a test key: a store build later can't update over them, so testers export their rides and uninstall first. Delete old test pre-releases from the Releases page when they are no longer needed.

## 4. Local release builds (without CI)

Android release builds need **JDK 21**: the Android lint that runs during a release build crashes on JDK 17 (`NoSuchMethodError: List.removeLast()`, found in the first CI release run). Debug builds work on 17.

```bash
cp env/env.example.json env/release.json   # fill in, then:
dart run tool/check_release_config.dart env/release.json --store
flutter build apk --release --dart-define-from-file=env/release.json        # Android
flutter build appbundle --release --dart-define-from-file=env/release.json  # Play
flutter build ipa --dart-define-from-file=env/release.json                  # iOS (Mac)
flutter build macos --release --dart-define-from-file=env/release.json      # macOS (Mac)
flutter build windows --release --dart-define-from-file=env/release.json    # Windows
```

App icons come from `tool/make_icons.py`; platform settings from `tool/configure_platforms.py` (both safe to re-run).
