# Technology Stack — verified versions

Verified on 2026-12-11 against the pub.dev package API and Flutter release notes. Where an API was in doubt, it was also checked against the library source on GitHub at the release tag.

> **Built and tested since run 4 (2026-12-13)** with Flutter 3.50.3 / Dart 3.14.3; `pubspec.lock` is committed and is the source of truth for resolved versions. The tables below record why each package was chosen. Platform binaries are built only in CI so far (KNOWN_LIMITATIONS §1).

## Toolchain

| Item | Version | Notes |
|---|---|---|
| Flutter | **3.50.x stable** (3.50.0 released 2026-11-11; 3.50.1 on 2026-11-20) | Minimum 3.47.0, set by `maplibre` and `material_ui` |
| Dart | **3.14** (ships with Flutter 3.50) | `sdk: ^3.13.0`, because freezed 4 and material_ui need 3.13 |
| Material library | **`material_ui` 1.13.0** | Flutter 3.50 formally deprecates in-SDK `package:flutter/material.dart`. GOTI imports `package:material_ui/material_ui.dart` from day one and wraps the app in `MaterialUiCompatibilityBridge` for dependencies that have not migrated yet (e.g. fl_chart) |
| Android | AGP with built-in Kotlin support (Flutter 3.50 template) | minSdk 24 (Supabase/secure storage), target the SDK level required by Play at release time |
| iOS | 15+ | Swift Package Manager on (Flutter 3.50 warns if it is off; CocoaPods stopped accepting updates in Dec 2026) |
| macOS | 14.3+ (MapLibre) | App Sandbox entitlements: network client, user-selected files, location |
| Windows | 10 1809+ | MSIX packaging in Phase 6 |

## Runtime dependencies (Phase 1)

| Package | Constraint | Published | Licence | Why |
|---|---|---|---|---|
| material_ui | ^1.13.0 | 2026-12-07 | BSD-3 | Material widgets, now a standalone package |
| flutter_riverpod | ^3.5.0 | 2026-11-06 | MIT | State management |
| go_router | ^18.2.0 | 2026-12-07 | BSD-3 | Declarative routing, shell routes |
| supabase_flutter | ^2.18.5 | 2026-12-11 | MIT | Auth, Postgres REST, Storage. `Supabase.initialize(publishableKey:)`. `anonKey` is deprecated |
| drift | ^2.36.0 | 2026-12-09 | MIT | Typed SQLite, migrations, streams |
| drift_flutter | ^0.3.1 | 2026-07-11 | MIT | Opens the platform database file. SQLite binaries come from `sqlite3` 3.x build hooks (`sqlite3_flutter_libs` is end-of-life) |
| freezed_annotation | ^3.1.0 | — | MIT | Pinned exactly by freezed 4.0.3 |
| json_annotation | ^4.12.0 | — | BSD-3 | json_serializable 6.15 requires >=4.12.0 <4.13.0 |
| flutter_secure_storage | ^11.2.0 | 2026-09-16 | BSD-3 | Supabase session in Keychain / Keystore / DPAPI |
| image_picker | ^1.2.4 | 2026-10-06 | BSD-3 | Profile photo, ride photos (Phase 5; `requestFullMetadata: false`). Endorsed desktop implementations for macOS and Windows |
| uuid | ^4.7.0 | 2026-12-09 | MIT | Client-generated UUIDv7 IDs, the basis of idempotent sync |
| intl | ^0.20.2 | 2026-06-25 | BSD-3 | Number/date formatting. material_ui requires ^0.20.2 |
| logging | ^1.3.0 | — | BSD-3 | Structured logs (already transitive via supabase) |
| path_provider | ^2.1.6 | 2026-06-15 | BSD-3 | Export directories (transitive via drift_flutter, declared for direct use) |
| geolocator | ^14.2.0 | 2026-12-07 | MIT | Location stream. Android foreground service, iOS background mode (added in Phase 2b) |
| permission_handler | ^13.1.1 | 2026-12-07 | MIT | Android 13+ notification permission for the recording notification (Phase 2b) |
| maplibre | ^0.4.1 | 2026-12-02 | MIT | Live and summary route maps on Android, iOS, macOS and Windows (Phase 2b). Needs iOS 15+ and macOS 14.3+ |
| fl_chart | ^1.3.2 | 2026-11-27 | MIT | Analytics bars and ride elevation/speed lines (Phase 3). Still imports in-SDK Material, covered by the compatibility bridge |
| share_plus | ^13.3.1 | 2026-10-01 | BSD-3 | Phones: hand exports to the share sheet (Phase 3) |
| file_selector | ^1.1.0 | 2025-11-21 | BSD-3 | Desktop save dialog; GPX file picker on all platforms (Phase 3) |
| xml | ^7.2.0 | 2026-12-04 | MIT | GPX writing and parsing (Phase 3). No external entity resolution |
| archive | ^4.7.1 | 2026-11-13 | MIT | Zip for the full data export (Phase 3) |
| path | ^1.9.1 | 2024-10-17 | BSD-3 | File names for exports (Phase 3) |
| http | ^1.6.0 (1.7.0 resolved) | — | BSD-3 | Valhalla routing client (Phase 4). Already used by supabase; Dio turned out unnecessary because the GOTI engine goes through `functions.invoke` |
| image | ^4.13.1 | — | MIT | Phase 5: decode ride photos, bake EXIF rotation, drop EXIF/XMP/ICC, resize, re-encode JPEG, in a background isolate. Pure Dart, so the same code runs on every platform |

## Dev dependencies

| Package | Constraint | Notes |
|---|---|---|
| build_runner | ^2.17.1 | analyzer >=14.3 <15, build >=5.0.0 <5.1.0 |
| drift_dev | ^2.36.0 | analyzer >=13 <15, build >=3 <6, drift >=2.30 <2.37 ✔ |
| freezed | ^4.0.3 | analyzer >=14 <15, build >=3 <6 ✔ |
| json_serializable | ^6.15.2 | analyzer >=10 <15, build >=4.0.4 <6 ✔ |
| flutter_lints | ^6.0.0 | Latest release (May 2025) |
| mocktail | ^1.0.5 | Fakes for repositories |
| integration_test, flutter_driver | Flutter SDK | Added in Phase 6 for the on-device smoke test and frame-timing test (`integration_test/`, `test_driver/perf_driver.dart`). Part of the SDK, so no new version to track |

Edge Function: Deno 2.x with `npm:@supabase/supabase-js@2` (2.120 at the time of writing). Tests use only `node:assert`, so they run without network access.

The resolved intersection is **analyzer 14.3–14.x, build 5.0.x**. All four generators accept it.

## Added in later phases (checked now, not yet in pubspec)

Rule 12 says no dependencies before they are needed. These are planned:

| Package | Version seen | Phase | Purpose |
|---|---|---|---|
| connectivity_plus | — | 2 | Sync trigger hints only. Reachability is decided by real requests |

## Options considered and rejected

| Option | Reason |
|---|---|
| `flutter_background_geolocation` (Transistor) | Excellent, but Android release builds need a paid licence, which conflicts with the free-first, no-mandatory-spend goal. It stays as a fallback if field tests show geolocator plus a native service is not reliable enough |
| `maplibre_gl` | Older plugin, with no desktop support for Windows/macOS. The newer `maplibre` package covers all four target platforms |
| `google_fonts` | Fetches fonts at runtime and breaks offline-first. Inter is bundled instead (SIL OFL 1.1) |
| `riverpod_generator` | Not needed for this app's provider count. It would add codegen coupling |
| Isar / Hive / ObjectBox | Drift gives SQL, migrations, streams and exact control over write transactions, which matter for GPS sample durability |
| Firebase | Proprietary lock-in, no PostGIS, harder to self-host |
| FIT import (evaluated 2026-12-18, Feature 11) | Not implemented. Candidates on pub.dev: `fit_tool` (BSD, no release since 2022), `fit_sdk` 0.3.0 (MIT, pre-1.0), `dart_fit_decoder` 0.1.0 (pre-1.0), `fit_dart_sdk` (no stated licence), `fit_parser` (AGPL, which would put the whole app under AGPL), `activity_files` 0.9.2 (BSD-3, maintained, but pre-1.0 and its FIT side is young). None is 1.0 with a compatible licence, and there is no corpus of real device FIT files here to validate an importer against. The prompt allows FIT only with a reliable parser, so GPX remains the import format. Revisit `activity_files` when it reaches 1.0 and test on files from at least Garmin, Wahoo and Coros |
| Push notifications (FCM/APNs) | Not built. Needs a sender (an Edge Function holding FCM credentials), a Firebase project per platform and an APNs key. FCM itself is free, but it adds a Google service to the app, so in-app notifications come first |
