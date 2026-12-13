# PROJECT_STATUS

_Last updated: 2026-12-13. Read this file and the actual source before continuing. Do not assume earlier work succeeded._

## Current phase

**Phase 3 (activity & analytics) is built and passes its automated tests.** Phases 1 and 2 compile and pass theirs. What is still missing for full acceptance of all three phases is the same kind of thing: a run against a live Supabase project, the CI platform builds, and tests on real devices (ROADMAP.md lists each item).

**Next: Phase 4 (routes & maps)**, unless field testing of Phases 1–3 comes first.

## Verified

| Item | Evidence |
|---|---|
| Phase 0: architecture, verified stack, ER diagram, navigation map, design system, GPS and sync design, capability matrix, roadmap | `docs/` |
| Compiles: `flutter analyze` clean, `dart format` clean | TEST_REPORT runs 4–5 |
| **195 Flutter tests pass** (unit, repository, widget, multi-device sync) | `flutter test` |
| GPS engine: Dart port matches the validated Python reference on 9 golden rides (1e-9) | `test/gps/golden_test.dart` |
| Calendar maths correct in 4 time zones incl. DST changes | `TZ=… flutter test test/analytics` |
| **75 SQL assertions pass**: RLS, privacy, constraints, upload finalize, tombstones | `supabase/tests/local/run_local.sh` |
| **7 Edge Function tests pass** (account deletion); `deno check` passes | `deno test supabase/functions/` |
| Local DB upgrade v2 → v3 equals the v3 snapshot | `test/core/database/migration_test.dart` |
| Platform configuration (Android, iOS, macOS, Windows), idempotent | `tool/configure_platforms.py` |

## Built in each phase

| Phase | What works (all from local data, offline) |
|---|---|
| 1 | Onboarding, sign up/in with email codes, password reset, guest mode, profile, settings with sync, adaptive shell (bottom bar / sidebar) |
| 2 | GPS recorder: live stats and map, pause/resume, background recording, crash recovery, ride summary, upload outbox with server finalize and privacy trimming |
| 3 | History (list, calendar, search, filters, sort); analytics (7D–All, previous-period changes, charts); best efforts 400 m–100 km, personal bests, 18 achievements; goals; ride charts; GPX import/export; CSV/JSON/zip export; account deletion; pull from other devices; goals sync; guest-ride prompt; sync issues |

## Not verified yet

- **Live Supabase:** `supabase start`, `supabase db reset` (including the three PostGIS migrations, never run), `supabase/tests/run_against.sh`, the Edge Function, and sync between two real installs.
- **Platform builds:** Android needs Gradle/Maven hosts this sandbox can't reach; Apple and Windows builds need those systems. CI (`build-android`, `build-apple`, `build-windows`) is set up but hasn't run.
- **Devices:** nothing has run on a phone or desktop. Phase 2 field tests (distance on a measured course, an hour with the screen locked, a killed app mid-ride, an offline ride syncing once) are outstanding. Phase 3 needs the share sheet, save dialog and file picker tried on each platform.

## Known bugs

None open. Fixed in run 5: retry back-off rounding to "now", server hard-deletes (now tombstones), chart thinning drift, odd chart axis values. See TEST_REPORT.

## Pending

- Phase 4: Explore map with current location, configurable tiles, openrouteservice → Valhalla routing client, route planner with elevation profile and difficulty, saved routes, GPX route import/export, offline map caching where MapLibre supports it.
- Phase 5: community (follow, feed, likes, comments, notifications, block/report, privacy-zone UI) and activity photos.
- Phase 6: signed release builds and store material (the user will handle publishing).

## Next recommended action

1. Push to GitHub and let CI run: database, Edge Function, GPS reference, Flutter analyze/test (+ DST runs), and the three platform builds.
2. With Docker: `supabase start && supabase db reset`, then `supabase/tests/run_against.sh "$DB_URL"` (covers PostGIS), `supabase functions serve delete-account`, and two app installs signed into one account to watch a ride, an edit and a delete travel between them.
3. Install the debug APK from CI on two Android phones and an iPhone build from Xcode; run the Phase 2 field tests and the Phase 3 file flows.
