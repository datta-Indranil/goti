# Development Log

## 2026-12-13: Phase 2b, the recorder (session 3)

The user asked to continue through building and testing, and to leave publishing for later. pub.dev is still blocked.

**Built**
- **Location source.** A geolocator adapter. On Android it runs a foreground service with a "GOTI is recording your ride" notification; on iOS it uses background updates (fitness activity type, auto-pause off). Notification permission is requested on Android 13+.
- **Local storage.** Drift schema v2 with a migration from v1. `RecordingRepository` stores raw samples in batches (idempotent), events, the processed result, the upload queue in the same transaction, tombstone deletes, and recovery queries.
- **Recorder controller.** It runs the state machine and permissions, flushes raw samples every 5 fixes or 2 s (and when the app goes to the background), and runs the live TrackProcessor. Finishing replays from the database, so the saved result is reproducible. A crashed ride is restored as paused.
- **Screens.** The Record screen has giant tabular numbers, a stats/map toggle, a 72 dp control, confirmations, permission banners with a Settings link, and a desktop explanation. The ride summary has stats, a route map, GPS quality, title/description/visibility editing, and delete.
- **Sync.** `ActivitySyncService` follows the documented protocol. The server side is `finalize_activity_upload` plus the PostGIS route trimming.
- **Platform script.** It now adds the location, background, foreground-service and notification permissions, and the macOS 14.3 target.

**Tests written**
- Repository (8), recorder controller (5, including crash recovery), sync service (7), Record screen (6), summary screen (1).
- SQL `upload.test.sql` (8 assertions, passing).

**Next:** Phase 3, the activity and analytics features.

## 2026-12-13: Phase 2a, GPS processing engine (session 2)

**Context**
- pub.dev and Google storage are still blocked, so Phase 1 still cannot be compiled.
- I continued with the part of Phase 2 that can be verified here: the algorithm. Device integration is left for Phase 2b.

**Approach**
- I wrote the pipeline first as an executable Python specification (`tool/gps_reference/`).
- I tested it against 21 synthetic scenarios with ground truth, then ported it line for line to Dart (`lib/gps/domain/`).
- 9 golden fixtures make `flutter test` check that the port matches the specification.

**What the simulations changed**
- Point-to-point distance over-counted by 2–14%, and gave 551 m of phantom distance standing still. Rejected.
- Kalman-smoothed positions bent curves outward by up to 8%. They are kept only for the drawn route and the no-Doppler fallback.
- **Distance is now the integral of Doppler speed while moving**, with a median-of-5 motion detector. A missing Doppler reading is bridged for 3 s. Without Doppler, motion is judged by displacement. Clean scenarios land within ±1%.
- The stop-hold period is now removed retroactively from moving time and distance. Before, it over-counted 5 s per stop.
- Re-anchoring after 3 consistent "jumps" recovers from a stale first fix.
- Elevation settings changed from 10 s / 3 m to 20 s / 5 m, which halves flat-road over-count at a cost of about −5% on climbs.

**Next**
- Phase 1 acceptance on a Flutter machine, still required.
- Phase 2b: geolocator source, Drift schema v2, recorder UI with live map, background recording, crash recovery, outbox and upload finalize, field tests.

## 2026-12-11/12: Phase 0 and Phase 1 (session 1)

**Environment**
- Ubuntu 24.04 sandbox with PostgreSQL 16, Java, Node 22 and Python 3.13. There is no Flutter SDK.
- Installing Flutter is impossible here: `pub.dev` and `storage.googleapis.com` are blocked by the session's network policy. GitHub is reachable, so library sources were cloned at the verified versions to check APIs.

**Decisions**
- **Flutter 3.50 / Dart 3.14.** The app imports `package:material_ui` (in-SDK Material is deprecated as of 3.50) and wraps the app in `MaterialUiCompatibilityBridge` for unmigrated dependencies.
- **Supabase `publishableKey`** (the `anonKey` parameter is deprecated in 2.18). The session is stored in OS secure storage.
- **Email OTP codes** for sign-up confirmation and password reset. The same flow works on all four platforms without deep-link setup.
- **Guest (local-only) mode** as a first-class runtime mode. It supports the offline-first and privacy-first goals, and lets the app run with no backend configured.
- **Privacy-first defaults**: activities visible to followers, start and end trimmed by 200 m, server-side trimming planned for upload finalize.
- **Spatial columns in their own migration**, so the core schema and RLS are testable on plain PostgreSQL.
- **Dio deferred to Phase 4.** It has no use before the routing client, under rule 12 (no dependencies before they are needed).
- Drift DateTimes use the default integer storage, because text storage compares as strings and breaks range queries with mixed offsets. GPS timestamps will use explicit millisecond integer columns in Phase 2.

**Built**
- Phase 0 docs (docs/).
- Supabase migrations: 17 tables, RLS, triggers, storage bucket. SQL test harness with 55 assertions.
- Flutter Phase 1:
  - design system
  - adaptive shell (bottom bar / sidebar, Ctrl/Cmd+1–5)
  - router with pure redirect rules
  - onboarding
  - sign in, sign up, code verification, forgot password and reset password
  - guest mode
  - home dashboard (real local aggregates)
  - profile view and edit (with avatar upload)
  - settings (units, visibility, trim, follow approval, change password, sign out)
  - local-first settings sync
- Tools: `bootstrap.sh`, `configure_platforms.py` (tested on real templates), CI workflow.

**Not done / next**
- Run `tool/bootstrap.sh` on a Flutter machine. Fix anything `flutter analyze` or `flutter test` reports. Verify the spatial migration on a Supabase stack. Do the device checks. Then start Phase 2.

## Session 4 — 2026-12-13: first compile, then Phase 3

**First compile.** With pub.dev and Google storage allowed, Flutter 3.50.3 was installed. `flutter create` + the platform script, `pub get` (199 packages), code generation, then `flutter analyze`: 6 findings and no errors on code that had never been compiled. All 115 tests passed first time, including the 9 golden GPS rides. Platform folders and `pubspec.lock` are now committed. Android builds need Gradle/Maven hosts that remain blocked, so CI builds all four platforms instead.

**Screens without a device.** `test/screenshots` renders real screens with the real Inter and Material icon fonts to PNG. Used to review every new screen; it caught odd chart axis values and noisy "no earlier data" labels.

**Decisions**
- Analytics, records, goals and achievements are pure Dart (`lib/analytics/domain`), computed from local rides, so they work offline and in guest mode, and are unit-testable without Flutter.
- Best efforts use two two-pointer sweeps (window start on a point, then end on a point), which is exact for piecewise-linear time and O(n). Checked against an O(n²) reference. Efforts never span a pause.
- Analytics periods: 7D/30D rolling days, 3M/6M as 13/26 ISO weeks, 1Y as 12 calendar months, All monthly (yearly beyond 3 years). All calendar arithmetic uses local calendar fields, never 24-hour multiples. CI repeats the tests in New York and Dhaka.
- Achievements count only rides recorded with GOTI; imported GPX counts for records and analytics but not achievements (an imported file can't be verified).
- Decreases are grey, not red.
- Local rows are scoped to the signed-in account plus device-only rides, so a shared device doesn't mix accounts.
- Server deletes became tombstones (the design said so; the Phase 2b code hard-deleted). Points and statistics go immediately; a trigger keeps tombstones deleted; an optional pg_cron purge removes them after 90 days.
- Pulled rides keep the recording device's totals and best efforts. Their tracks download on open; per-point distance is recomputed for charts only.
- A ride deleted elsewhere while it has unsent edits here is never silently removed; the user decides.
- Account deletion: an Edge Function holding the only server-side key. The device's data changes only after the server confirms, and the user chooses keep or erase.
- Photos moved to Phase 5, where they are shown to others.
- SQLCipher deferred (key management and recording write overhead); reasons in SECURITY_PRIVACY.

**Bugs found by the new tests and self-review:** retry back-off could round to "now" (flaky test, real issue), chart thinning drift, the hard-delete/tombstone mismatch above, live sync status frozen by `asyncExpand` over never-ending watch streams, and a track download failure cached with no retry.

**Verified:** 201 Flutter tests, 75 SQL assertions, 7 Deno tests, 4 time zones, schema upgrade snapshot. **Not verified:** live Supabase, platform builds, devices.

## Session 5 — 2026-12-16: Phase 4 (routes & maps)

The five Android build hosts were reported allowed but were still refused by this session's network settings, so platform builds stay with CI. The workspace restarted once mid-session; everything on disk survived, and work is now committed at each step.

**Decisions**
- Checked the API formats against the documentation first: openrouteservice GeoJSON directions (`POST /v2/directions/{profile}/geojson`, `Authorization` header, ascent/descent at the root of the feature properties), Valhalla `/route` (bicycle costing, polyline6 shapes, per-leg elevation at `elevation_interval`), OpenFreeMap's offline terms.
- openrouteservice is called from an Edge Function, not the app, so the key stays on the server. The function checks a per-user quota with the caller's own token (no server-side database key needed) before spending the shared key.
- Each gap between waypoints is routed separately and cached: adding a point costs one request, undo is free, and a straight segment can replace one failed gap. Straight segments are dashed, labelled, and leave climb unknown.
- Unknown climb stays unknown (null, "—", "Unrated"), never 0.
- Routes are immutable lines: re-planning makes a new route, so sync never merges point lists. `point_count` written last makes partial uploads invisible to other devices.
- "Show my position" uses a separate foreground-only location stream with no recording service, asked for only after a tap and an explanation.
- Offline route downloads are built but off by default: MapLibre can't set the User-Agent or parallelism that OpenFreeMap's offline terms require.
- The shared map is described by a `MapSpec` and drawn by an injectable builder, so every map screen is widget-tested with a stand-in.

**Bugs found:** name dialogs disposing their text field mid-animation; a route pulled mid-upload would have been skipped for good; climb of straight-line routes would have been stored as 0.

**Verified:** 240 Flutter tests, 84 SQL assertions, 13 Deno tests, schema upgrades to v4. **Not verified:** live routing engines, live Supabase, platform builds, devices.

## Session 6 — 2026-12-18: Phase 5 (community)

PostGIS 3.4.2 was installed in the workspace (the PostgreSQL 16 server package had to be upgraded to 16.16 to match it), so the spatial migrations ran and were tested for the first time. CI now installs PostGIS too and fails if it's missing instead of skipping those tests.

**Decisions**
- Tested the shared-line builder before building on it, since that line is all other people will ever see of a ride. It hid too little at high latitudes; rewrote the trimming to measure along the ground.
- All community reads are `SECURITY INVOKER` functions over the existing RLS, so the visibility rules live in one place (and their tests). The few `SECURITY DEFINER` functions (block list, shared-line build and rebuild, finishing an upload) filter by `auth.uid()` themselves and say why.
- Privacy changes are safe by default: adding a zone or changing trimming hides every shared line of the user in one statement, and the app redraws them in batches it can resume. Nothing shows the old line in between.
- Feed cards draw a sketch from the server's trimmed, simplified line (≤ ~300 steps), never from recorded points; the activity page uses the full trimmed line on the map.
- Likes and comments are optimistic but not queued offline: they are put back with a message if the server refuses. Rides, routes, goals and photos stay in the outbox.
- Notifications are in-app only (no push service, so nothing extra to pay for or configure). Opening the inbox clears the badge; unread rows stay highlighted for that visit.
- Photos are decoded and re-encoded on the device (bake rotation, drop EXIF/XMP/ICC, ≤ 2048 px, JPEG 85) before they are stored, so no copy with location ever exists in GOTI. They wait in the outbox until their ride is on the server, and a second pass in the same sync run sends them as soon as it is.
- Removed the "planned feature" placeholder screen: no destination is unbuilt any more.

**Bugs found:** trimming too short away from the equator; owners able to write their shared line and upload state; the builder callable on others' rides; zones not applied to older rides until rebuilt; movable comments; account deletion missing nested photo files; blocked people's comments and likes visible; card buttons merged for screen readers; an offline message that promised queuing; an outdated iOS photo permission text.

**Verified:** 303 Flutter tests, 169 SQL assertions (PostGIS), 14 Deno tests, schema upgrades to v5, 27 screenshots reviewed. **Not verified:** live Supabase (storage, signed URLs, two accounts), platform builds, devices.

## Session 7 — 2026-12-18: Phase 6 (release candidate 0.6.0)

The Android build hosts (Google Maven, Gradle distributions, Maven Central) are still refused in this workspace, so no platform binary was built here. Everything that decides how the builds come out was written and checked as far as it can be without them, and CI builds them.

**Decisions**
- An original icon (three rising orange bars, from the wordmark's speed bar) generated by a script for every platform, so it can be regenerated rather than hand-exported, and nothing resembles another brand.
- Release signing reads a keystore from CI secrets or `key.properties` and, when neither exists, falls back to the debug key with a loud warning so testers can still install a build. `GOTI_REQUIRE_RELEASE_SIGNING=true` turns the fallback into a failure for builds meant for the stores. Files say which key signed them (`-upload-signed` / `-test-signed`).
- Apple builds come out unsigned. Signing needs the owner's Apple account and certificates, and the owner handles publishing; RELEASE.md says how.
- Android backups exclude the secure-storage file. Restoring it on another device would fail to decrypt anyway, and leaving it out removes the question of where a token could travel.
- Battery optimisation: detect it and open the system list, rather than asking with `REQUEST_IGNORE_BATTERY_OPTIMIZATIONS`, which Google Play allows only for a few app types. The user decides; the banner explains why.
- Quality as tests, not a one-off review: the accessibility, text-size and layout sweep and the performance budgets run with every `flutter test`, so a later change that breaks them fails CI.
- Re-read the brief feature by feature (FEATURE_CHECKLIST.md) before calling the phase done. That found three gaps, now built: battery handling, achievements on Home and on the ride, and previous records with improvement history.
- FIT import evaluated again and not built: no 1.0 parser with a compatible licence and no real FIT files to test against (TECH_STACK.md).
- The release config checker refuses store builds without a backend or a privacy contact, and any build with a secret key or plain HTTP.

**Bugs found:** avatars and a banner button under 48 dp; five layouts overflowing at 200 % text; desktop windows shrinkable until the layout broke; the session file included in Android backups; three missing pieces of the brief (above).

**Verified:** 463 Flutter tests incl. 130 quality checks and the performance budgets, 169 SQL assertions, 14 Deno tests, Gradle signing logic in four cases, Xcode project edits, workflow lint, configure script idempotent. **Not verified:** any platform build, devices, live Supabase.

## Session 8 — 2026-12-18/19: first CI runs on GitHub

Pushed to github.com/datta-Indranil/goti (public, so Actions minutes are free). The database, Edge Function, GPS reference and Flutter jobs passed on the first run; Windows and Apple builds too. Android needed compileSdk 37 (a plugin requirement) and JDK 21 (release lint). One run failed on a Maven Central 429, so Gradle downloads are now cached.

The emulator smoke test was the most valuable part: the first time the real app ran on Android, it found two bugs no host test had covered. With animations turned off (as on the CI emulator, and for people who use that accessibility setting) onboarding's Next threw; and "Use without an account" didn't leave Sign in, because guests may stay on auth screens and the tap's navigation raced the preferences stream. The guest fix lives in the router (on the gate change), with an end-to-end test using the real router and database that fails without it. Making the smoke test itself reliable took a few rounds: progress lines, a hard time limit, the device log on failure, scrolling to buttons and waiting for screens.

## Session 9 — 2026-12-29: planner you can steer; path to Community (0.6.1)

The owner tried the Android test build: no Community, and route planning had no way to type a place or put a point exactly where intended.

**Community** was never missing from the code; the test builds simply have no server, and the screen says so. What was missing was an easy way to get a server. A "Deploy backend" workflow now does the whole Supabase setup from GitHub (link, migrations, auth email settings, functions), so the owner only creates the project and pastes three settings.

**Planning.** Decisions:
- Place search with Photon rather than Nominatim: Nominatim's public policy forbids search-as-you-type. Photon's public server is fair use, so the client debounces, needs three letters and caches per area; operators can self-host.
- Coordinates are parsed on the device (Google Maps copies "lat, lon"; people also paste N/E and DMS), so they work with search off and send nothing.
- Exact placement with a cross-hair at the map centre rather than dragging markers: a fingertip covers the spot it is placing, while a cross-hair plus zoom shows exactly where the point lands.
- No automatic reverse geocoding of tapped points: it would send every planned point to a second service for a label. Points show coordinates unless they came from search.
- Routing: builds without a server used to fall back to straight lines. They now use the public FOSSGIS Valhalla server by default (release workflow), with GOTI's User-Agent and one request a second as its policy asks.

