# PROJECT_STATUS

_Last updated: 2026-12-13. Read this file and the actual source before continuing. Do not assume earlier work succeeded._

## Current phase

**Phase 1: Working foundation.** The code is written. **Acceptance is pending**, because the Flutter code has not been compiled or tested yet (no Flutter SDK could be installed in the authoring sandbox; see KNOWN_LIMITATIONS §1).

**Phase 2a: GPS processing engine.** Done ahead of Phase 1 acceptance, because it was the next piece that could be verified without Flutter. The algorithm is validated in simulation. The Dart port is waiting for `flutter test test/gps`.

**Phase 2b: the recorder.** The code is written: location source, local storage v2, recorder controller with crash recovery, Record screen with a live map, ride summary, upload outbox and server finalize. The SQL part is tested. The Dart part is waiting for `flutter test` and for field tests on real phones.

## Completed

| Item | Evidence |
|---|---|
| Phase 0: architecture, verified stack, ER diagram, navigation map, design system, GPS and sync architecture, capability matrix, roadmap, folder structure | `docs/` |
| Supabase schema: 17 tables, enums, constraints, indexes, triggers (updated_at, last-writer-wins, immutable owner, follow status, block cleanup, notifications, rate limits) | `supabase/migrations/…0100`, `…0200` |
| Row Level Security on every table plus the avatar storage policies | 55 SQL assertions pass (`docs/TEST_REPORT.md`) |
| Upload completion: `finalize_activity_upload` (idempotent, owner-only, refuses incomplete uploads) | 8 SQL assertions pass. The PostGIS trimming is untested |
| Local SQL test harness + Supabase-stack runner + CI workflow | `supabase/tests/`, `.github/workflows/ci.yml` |
| Platform configuration script (Android/iOS/macOS/Windows) | Tested on Flutter's real templates; idempotent |
| GPS algorithm (executable spec): validation, jumps with re-anchoring, Kalman smoothing, Doppler speed integration, median motion detection, stop-hold correction, max speed, elevation, quality stats | 21 simulated scenarios × 8 seeds; clean rides within ±1% (`docs/GPS_VALIDATION.md`) |

## Written, awaiting first compile and test run

| Feature | Files |
|---|---|
| Design system (tokens, theme, cards, stat tiles, buttons, banners, empty states, logo) | `lib/core/design/` |
| Adaptive shell: bottom bar < 840 px, sidebar ≥ 840 px, Ctrl/Cmd+1–5 | `lib/features/shell/` |
| Router with pure, unit-tested redirect rules (splash → onboarding → auth/guest → app) | `lib/core/router/` |
| Onboarding (3 pages, unit choice, no permission prompts) | `lib/features/onboarding/` |
| Auth: sign in, sign up, 6-digit code verification, forgot and reset password, change password, sign out, guest mode | `lib/features/auth/` |
| Secure session storage (Keychain / Keystore / DPAPI) | `lib/core/platform/` |
| Local database (Drift): settings, cached profile, activities | `lib/core/database/` |
| Settings: units, default visibility, start/end trim, follow approval; local-first with server push and pull | `lib/features/settings/` |
| Profile: view (works offline from cache), edit, avatar upload | `lib/features/profile/` |
| Home dashboard: weekly totals and recent rides computed from local data, informative empty state | `lib/features/home/` |
| Honest "arrives in Phase N" screens for Explore, Record, Community | `lib/features/planned/` |
| 13 test files, 59 tests (unit, repository, widget) | `test/` |
| GPS engine, Dart port: `TrackProcessor`, `replay()`, `Kalman2D`, `GpsConfig`, `RecordingStateMachine` | `lib/gps/domain/` |
| GPS tests: 19 unit + 9 golden fixtures generated from the reference | `test/gps/` |
| Recorder: geolocator source, `RecordingRepository` (Drift v2), `RecorderController` (+ crash recovery) | `lib/gps/data`, `lib/gps/application` |
| Record screen (live stats, map toggle, controls, permission banners), ride summary (stats, map, GPS quality, edit, delete) | `lib/features/record`, `lib/features/activities` |
| Activity outbox + `ActivitySyncService` (upload, update, delete, back-off) | `lib/sync/` |
| Phase 2b tests: repository, controller, sync, Record screen, summary | `test/gps`, `test/sync`, `test/features/record` |

## In progress

None. The session ended after Phase 1 code and documentation.

## Pending

- **Phase 1 acceptance** (ROADMAP.md): bootstrap, analyze, test, spatial migration on Supabase, device launch on 4 platforms, offline launch check.
- **Phase 2 acceptance:** `flutter test`, then 📱 field tests (distance against a measured course, 60 minutes with the screen locked, a killed app mid-ride, an offline ride syncing exactly once).
- **Phase 3 (next):**
  - history list, calendar and filters
  - analytics with period filters and charts
  - personal records (best efforts), goals, achievements
  - GPX import/export, CSV/JSON export, account deletion
  - pulling rides from other devices, and attaching guest rides to an account
- Phases 4–6 as in ROADMAP.md.

## Known bugs

None confirmed, because the Dart code has never run. Treat the first `flutter analyze` / `flutter test` output as the bug list.

## Test results

- SQL: **63/63 pass** (PostgreSQL 16.15). The PostGIS migrations are not tested.
- GPS reference: all scenarios evaluated. Golden fixtures generated (3,135 samples).
- Dart: syntax 81/81 files OK. **analyze/test not run** (22 test files, 107 tests + 9 golden cases waiting).

## Next recommended action

1. On a machine with Flutter 3.50: run `tool/bootstrap.sh`. Fix every analyzer error and test failure, and record the results in `docs/TEST_REPORT.md`.
2. Run `supabase start && supabase db reset`, then `supabase/tests/run_against.sh …`, to verify the spatial migration and the RLS tests on real Supabase.
3. Run on an Android phone, an iPhone, a Mac and a Windows PC. Work through onboarding → sign up (code from Mailpit) → home → edit profile → settings → sign out, then the guest flow and an offline launch.
4. Run `flutter test test/gps`. If a golden test fails, the Dart port differs from `tool/gps_reference/reference.py`: fix the port, not the fixture.
5. Record a real ride on an Android phone and an iPhone (ROADMAP Phase 2 acceptance).
