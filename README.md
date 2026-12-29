# GOTI (গতি)

**Track your movement. Discover your limits.**

GOTI is a cycling app that is free first, private first and works offline first. It runs on Android, iOS, Windows and macOS from one Flutter codebase, backed by Supabase (PostgreSQL + PostGIS).

> **Status: test build 0.6.1 (after release candidate 0.6.0).** All six phases are built and pass their automated tests: GPS recording with crash recovery, ride summaries with charts, history and calendar, analytics, records with improvement history, achievements, goals, GPX import/export, data export, multi-device sync, account deletion, maps with route planning, saved routes and offline maps, community (feed, likes, comments, follows and requests, notifications, search, block and report, privacy zones, ride photos without location data), and release setup (icons, signing, privacy policy, release workflow). `flutter analyze` is clean and 489 Flutter tests (including accessibility, layout and performance checks), 169 SQL assertions (with PostGIS) and 14 Edge Function tests pass. GitHub Actions builds Android, Windows, macOS and iOS, and an Android emulator smoke test passes. **Nothing has been tried on a real phone or computer yet.** See [PROJECT_STATUS.md](PROJECT_STATUS.md) for exactly what has and hasn't been verified, and [FEATURE_CHECKLIST](docs/FEATURE_CHECKLIST.md) for each feature.

## Quick start

Requirements:

- Flutter **3.50 stable** (minimum 3.47) with Dart 3.13+
- Xcode (iOS/macOS), Android Studio (Android), Visual Studio with "Desktop development with C++" (Windows)
- Optional: [Supabase CLI](https://supabase.com/docs/guides/cli) and Docker, for a local backend

```bash
# 1. Get packages, run code generation, analyze and test (platform folders are committed)
flutter pub get && dart run build_runner build
flutter analyze && flutter test

# 2a. Run without a backend (guest / local-only mode)
flutter run

# 2b. …or with a local Supabase backend
supabase start                       # prints the API URL and the publishable (anon) key
supabase db reset                    # applies supabase/migrations
supabase functions serve             # optional: delete-account and route
# Road routing needs an openrouteservice key (free plan), kept on the server:
#   echo "ORS_API_KEY=your-key" > supabase/functions/.env   (local)
#   supabase secrets set ORS_API_KEY=your-key                (hosted)
cp env/env.example.json env/dev.json # paste the URL + publishable key
flutter run --dart-define-from-file=env/dev.json
```

Configuration keys (`env/env.example.json`): `TILE_STYLE_URL`, `ROUTING_PROVIDER` (`goti`, `valhalla` or `none`), `ROUTING_BASE_URL` (Valhalla only) and `OFFLINE_MAP_DOWNLOADS` (only for tile providers that allow bulk downloads). See docs/MAPS_ROUTING_AND_COSTS.md.

On the Android emulator, use `http://10.0.2.2:54321` as the Supabase URL. Local Supabase sends emails to Inbucket/Mailpit (`supabase status` shows the URL), where you will find the 6-digit codes for sign-up and password reset.

**Never** put a `service_role` or `sb_secret_…` key in an env file. The app refuses to start with one.

## Tests

| What | Command |
|---|---|
| Dart unit + widget tests | `flutter test` |
| Calendar maths in a DST time zone | `TZ=America/New_York flutter test test/analytics` |
| Screens rendered to PNG for review | `GOTI_SCREENSHOTS=1 flutter test test/screenshots` → `build/screenshots/` |
| Edge Functions (account deletion, routing) | `deno test supabase/functions/` |
| Database migrations, RLS and privacy (throw-away PostgreSQL; spatial tests need PostGIS, `REQUIRE_POSTGIS=1` fails without it) | `supabase/tests/local/run_local.sh` |
| GPS algorithm accuracy on simulated rides | `python3 tool/gps_reference/evaluate.py` |
| Same SQL tests against a local Supabase stack | `supabase/tests/run_against.sh postgresql://postgres:postgres@127.0.0.1:54322/postgres` |
| Accessibility, 200 % text and layouts on 26 screens | `flutter test test/quality` |
| Performance budgets (6-hour ride, 3,000 rides) | `flutter test test/performance` |
| On a device or emulator: smoke test, frame timing | `flutter test integration_test/app_smoke_test.dart -d <device>`; `flutter drive --profile --driver=test_driver/perf_driver.dart --target=integration_test/perf_test.dart` |
| Release configuration check | `dart run tool/check_release_config.dart env/release.json [--store]` |
| Everything, in CI | `.github/workflows/ci.yml` |

## Project layout

```
lib/
  core/        config, database (Drift), design system, errors, router, units, validation
  gps/         recording engine (pure Dart) and recorder
  analytics/   periods, totals, best efforts, records, goals, achievements
  files/       GPX, CSV/JSON/zip export, save and share
  sync/        outbox push, pull from other devices, guest rides, sync status
  routing/     routing engines (GOTI/openrouteservice, Valhalla), planner, saved routes
  community/   community models, server access, feed/likes/comments/people/inbox controllers
  photos/      metadata-free photo re-encoding, local photo store
  features/    onboarding, auth, profile, settings, home, record, activities,
               progress (history, analytics, records, goals), data, explore,
               community, shell
supabase/      migrations, SQL tests, Edge Functions, email templates, CLI config
docs/          architecture and specs (start with docs/ARCHITECTURE.md)
tool/          bootstrap.sh, configure_platforms.py, make_icons.py, check_release_config.dart
integration_test/, test_driver/   on-device smoke and frame-timing tests
assets/        Inter font, in-app privacy policy
```

## Release candidates

Push a tag `v0.6.0` (or run **Release candidate** from the Actions tab) and `.github/workflows/release.yml` runs every check, builds Android (APK and AAB), Windows (zip), macOS and iOS (unsigned), runs a smoke test on an Android emulator and opens a draft GitHub release with checksums. Without the upload-key secrets the Android files are signed with a debug key and named `-test-signed`. Nothing is published to a store. Step by step: [RELEASE](docs/RELEASE.md); before publishing: [RELEASE_CHECKLIST](docs/RELEASE_CHECKLIST.md).

## Documentation

| | |
|---|---|
| [ARCHITECTURE](docs/ARCHITECTURE.md) | Layers, runtime modes, folder structure |
| [TECH_STACK](docs/TECH_STACK.md) | Verified package versions and rejected options |
| [DATABASE](docs/DATABASE.md) | ER diagram, RLS model, idempotency |
| [DESIGN_SYSTEM](docs/DESIGN_SYSTEM.md) | Tokens, components, navigation map |
| [GPS_RECORDING](docs/GPS_RECORDING.md) | Recording engine design |
| [GPS_VALIDATION](docs/GPS_VALIDATION.md) | Simulated accuracy results and rejected approaches |
| [OFFLINE_SYNC](docs/OFFLINE_SYNC.md) | Outbox, retries, conflicts |
| [PLATFORMS](docs/PLATFORMS.md) | Capability matrix and platform config |
| [MAPS_ROUTING_AND_COSTS](docs/MAPS_ROUTING_AND_COSTS.md) | Tile and routing providers, free tiers, costs |
| [SECURITY_PRIVACY](docs/SECURITY_PRIVACY.md) | Controls and threat notes |
| [ROADMAP](docs/ROADMAP.md) | Phases and acceptance criteria |
| [KNOWN_LIMITATIONS](docs/KNOWN_LIMITATIONS.md) | Honest list of what doesn't work |
| [FEATURE_CHECKLIST](docs/FEATURE_CHECKLIST.md) | Every feature in the brief and its status |
| [API](docs/API.md) | Tables, database functions, storage and Edge Functions the app uses |
| [RELEASE](docs/RELEASE.md) / [RELEASE_CHECKLIST](docs/RELEASE_CHECKLIST.md) | Building release candidates; device matrix and store readiness |
| [STORE_LISTING](docs/STORE_LISTING.md) / [PRIVACY_POLICY](docs/PRIVACY_POLICY.md) | Store texts, data-safety answers, privacy policy |
| [CHANGELOG](CHANGELOG.md) | What changed in each version |
| [TEST_REPORT](docs/TEST_REPORT.md) / [DEV_LOG](docs/DEV_LOG.md) | Results and history |

## Credits and licences

- Map data © OpenStreetMap contributors (ODbL). Default tiles: OpenFreeMap.
- Inter typeface © The Inter Project Authors, SIL Open Font License 1.1 (`assets/fonts/OFL.txt`).
- GOTI's name, logo and interface are original. GOTI is not affiliated with Strava.
