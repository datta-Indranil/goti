# Development Roadmap & Acceptance Criteria

A phase is "done" only when every acceptance item is checked and recorded in `docs/TEST_REPORT.md`. Items that need hardware are marked 📱 and must be run on physical devices.

## Phase 0: Product & technical validation ✅ (2026-12-11)

- [x] Environment inspected. Flutter is **not** installable in the authoring sandbox (pub.dev and Google storage blocked). Recorded in KNOWN_LIMITATIONS
- [x] Flutter 3.50 / Dart 3.14 and all package versions verified from pub.dev metadata and library sources
- [x] Material decoupling (`material_ui`) accounted for
- [x] GPS and background limits reviewed per platform (GPS_RECORDING.md, PLATFORMS.md)
- [x] Architecture, ER diagram, navigation map, design system, sync design, capability matrix, folder structure

## Phase 1: Working foundation (code 2026-12-11; compiled and tested 2026-12-13)

Acceptance:

- [x] `tool/bootstrap.sh` creates the Android/iOS/macOS/Windows folders and applies the platform configuration (run 4; folders now committed)
- [x] `dart run build_runner build` succeeds; `flutter analyze` reports 0 issues; `dart format --set-exit-if-changed` passes (run 4)
- [x] `flutter test`: all unit and widget tests pass (run 4: 115/115)
- [x] CI platform builds pass: `build-android`, `build-apple`, `build-windows` (2026-12-18, TEST_REPORT run 9)
- [x] Supabase migrations apply cleanly on PostgreSQL 16 (spatial migration skipped: no PostGIS); 55 SQL assertions pass (RLS, privacy, constraints, idempotency, rate limits)
- [ ] Spatial migration applies on a Supabase stack (`supabase db reset`); the SQL tests pass via `run_against.sh`
- [ ] 📱 App launches on Android, iOS, macOS and Windows; onboarding → sign up → code verification → home works against a local Supabase
- [ ] 📱 Launch with networking disabled: app opens, signed-in session is kept, settings are editable, and they sync after reconnect
- [ ] Guest mode works with no Supabase configuration at all
- [ ] Desktop window ≥ 840 px shows the sidebar layout; resizing below that switches to the bottom bar without losing state

## Phase 2: GPS MVP

**Phase 2a (done 2026-12-13, ahead of Phase 1 acceptance because the network block stopped Phase 1 verification):** the pure-Dart processing engine (`lib/gps/domain`), validated through an executable Python specification on simulated rides (docs/GPS_VALIDATION.md), with golden fixtures the Dart tests replay. **Phase 2b (code written 2026-12-13):**

- geolocator location source (Android foreground service, iOS background mode)
- Drift schema v2
- recording repository with batched raw writes
- recorder controller (start/pause/resume/finish/discard, crash recovery)
- Record screen with live stats and a MapLibre map
- ride summary (edit, visibility, delete)
- activity outbox and sync service
- server `finalize_activity_upload`, plus PostGIS route trimming
- platform permissions

The SQL is tested (63 assertions). The Dart compiles and its tests pass, including the 9 golden GPS fixtures (run 4). The 📱 field tests below are still required.

geolocator integration, the `lib/gps` pipeline with its full unit-test suite, recording UI (live map, metrics, GPS status), pause/resume, finish/save/discard, background recording (Android foreground service, iOS background mode), crash recovery, the local outbox, activity upload with server finalize (PostGIS trimming).

Acceptance highlights:

- Distance error under 2% against a measured course in 📱 field tests on at least two Android phones and one iPhone
- 📱 A 60-minute ride with the screen locked
- No data loss when the app is killed mid-ride: raw samples persist and recovery is offered
- An offline ride syncs exactly once after reconnecting

## Phase 3: Activity & analytics (built and tested 2026-12-13)

Ride summary (charts, editing, photos, visibility, GPX export, delete), history (list, calendar, filters, search, sort), dashboard with real aggregates, analytics with period filters and previous-period deltas, personal records (400 m/1 km/5 km/10 km best efforts by a sliding window over accepted points, longest ride, highest elevation, top average speed, monthly and annual distance), goals and progress, verifiable achievements, GPX import with validation, CSV/JSON export, account data export.

Acceptance:

- [x] Ride summary: elevation and speed charts, best efforts with PR markers, editing, visibility, GPX export, delete (photos moved to Phase 5, see KNOWN_LIMITATIONS)
- [x] History: list grouped by month with totals, calendar with per-day distance, search, filters (type, dates, distance), six sort orders
- [x] Dashboard: weekly totals, personal records and goals from real data
- [x] Analytics: 7D / 30D / 3M / 6M / 1Y / All, previous-period changes, bar chart per day/week/month/year, correct across DST (4 time zones tested)
- [x] Best efforts 400 m – 100 km, exact against a brute-force reference; longest ride, biggest climb, fastest average (≥ 5 km), biggest month and year
- [x] Goals: weekly/monthly/yearly/by-date for distance, rides, climb, longest ride; progress, history, edit, archive, delete; synced
- [x] Achievements: 18 milestones derived from recorded rides, each linked to the ride that earned it
- [x] GPX import with validation and duplicate warning; GPX export; CSV, JSON and full zip export
- [x] Account deletion (Edge Function, explicit confirmation, local data handled only after server confirmation)
- [x] Pull rides and goals from other devices; tracks on demand; tombstones; conflicts surfaced
- [x] Guest rides offered to the account after sign-in; failed syncs listed with retry
- [ ] Tested against a live Supabase project (`supabase start`, migrations, Edge Function, two devices)
- [ ] 📱 Exercise the share sheet / save dialog and the file picker on each platform

## Phase 4: Routes & maps (built and tested 2026-12-16)

Explore map with current location, provider-configurable tiles, openrouteservice → Valhalla routing client, tap-to-plan routes with real road/cycle routing, elevation profile, difficulty estimate (distance + climbing per km), saved routes, GPX route import/export, offline map caching where the MapLibre platform supports it.

Acceptance:

- [x] Explore map; your position only after a tap and an explanation, foreground-only, never stored
- [x] Tiles configurable (`TILE_STYLE_URL`); attribution always visible
- [x] Routing engines behind one interface: GOTI's `route` Edge Function (openrouteservice, server-side key, per-user quota) and self-hosted Valhalla; "none" gives labelled straight lines
- [x] Tap-to-plan with per-gap routing, undo, start over, reverse, back to start, bike type, avoid hills, prefer quiet roads, straight-line segments (dashed, labelled)
- [x] Elevation profile, distance, climb, descent, time estimate, difficulty (documented heuristic; "Unrated" without climbing data)
- [x] Saved routes (local first, synced, tombstones), route page with map, chart, rename, delete
- [x] GPX route import (`<rte>` or untimed `<trk>`) and export; save a recorded ride as a route
- [x] Offline: viewed areas cached by MapLibre, "Clear map cache"; whole-route downloads where the platform supports them and the tile provider allows (off for public OpenFreeMap, see MAPS_ROUTING_AND_COSTS §1a), capped at 3,000 tiles
- [ ] Routing tested against live openrouteservice and Valhalla servers
- [ ] 📱 Map, location dot, tap-to-plan and offline download on each platform

## Phase 5: Community (built and tested 2026-12-18)

Profiles, follow/approve/remove, feed (server-side visibility via the existing RLS), likes, comments, notifications (in-app first), block/report, privacy zones UI, activity photos. Server-side trimming is enforced from Phase 2; this phase measured it and fixed it.

Acceptance:

- [x] Feed: your rides and the shared rides of people you follow (accepted), newest first, paged; route sketches drawn only from the server's trimmed line
- [x] Activity page for others: figures, trimmed map, photos, likes, comments; "not available" when hidden
- [x] Profiles: counts, follow / requested / following, follows you; followers and following lists; your own pending requests approved or declined there or from the inbox; remove a follower
- [x] Likes (optimistic, put back if refused; never on your own ride) and comments (add, delete your own or any on your ride, report)
- [x] In-app notifications: follow, request, request approved, like, comment; badge; approve/decline in place; no repeats from follow/unfollow or like/unlike loops
- [x] Block (both directions hidden: profile, rides, likes, comments, search, notifications; follows removed) and unblock; report a person, ride or comment
- [x] Search by @username prefix or name; `%` and `_` are literal; blocked people never appear
- [x] Privacy zones: place on the map (with your position on request), radius 100 m – 2 km, list, remove. Any change hides every shared line of the user at once; the app redraws them in batches and says how many are left
- [x] Start/end trimming measured on the ground (was short at high latitudes) and tested with PostGIS
- [x] Activity photos: re-encoded without EXIF/GPS, upright, ≤ 2048 px, ≤ 10 per ride; stored on the device, uploaded after the ride, deleted everywhere, in the data export
- [x] Server write paths tightened: clients can't write `route_geometry` or `upload_state`, can't move comments, follows and likes are rate-limited
- [ ] Tested against a live Supabase project (storage uploads and signed URLs, two accounts on two devices)
- [ ] 📱 Feed, photo picking (gallery and desktop file dialog), privacy-zone map on each platform
- Not in this phase: push notifications, sharing planned routes with others, photo captions (KNOWN_LIMITATIONS).

## Phase 6: Cross-platform release (release candidate 0.6.0, 2026-12-18)

Signed Android App Bundle, iOS/macOS archives (SPM), Windows MSIX, store metadata, privacy policy, release checklist, full 📱 device matrix, performance budget (cold start under 2 s on a mid-range Android phone, 60 fps recording screen). Publishing is left to the owner.

Acceptance:

- [x] App identity: original icon on all four platforms, dark launch screens, product names, version 0.6.0 shown in About
- [x] Android release signing from CI secrets or `key.properties`, with a required-signing switch for store builds (logic checked with Gradle)
- [x] Release workflow (`release.yml`): checks first, config validated, Android APK + AAB (obfuscated, symbols kept), Windows zip, macOS and iOS builds, Android emulator smoke test, draft GitHub release with checksums and notes from CHANGELOG.md
- [x] Privacy: policy in the app and in `docs/`, Apple privacy manifests, Play data-safety and App Store privacy drafts that match them, backups without the session, local HTTP in debug builds only
- [x] Store material drafted: texts, keywords, declarations, 512 px icon, feature graphic (STORE_LISTING.md); screenshots come from the device runs
- [x] Release guide and checklist with a device matrix (RELEASE.md, RELEASE_CHECKLIST.md)
- [x] Accessibility and responsive sweep on 26 screens (tap targets, labels, contrast, 200 % text, phone, tablet, smallest window, desktop), in CI
- [x] Performance budgets on a 6-hour ride and 3,000 rides, in CI; on-device startup and frame-timing tests written
- [x] Feature checklist against the brief; gaps found and built: battery handling, achievements on Home and rides, previous records and improvement history
- [x] One green run of `release.yml` (Android, Windows, macOS, iOS builds) and the Android emulator smoke test (2026-12-19)
- [ ] 📱 Device matrix in RELEASE_CHECKLIST.md, including cold start < 2 s and frame times on a mid-range Android phone
- [ ] Apple signing and notarisation, Windows MSIX: documented, not automated
- Not in this phase: push notifications, route discovery, FIT import, Bengali interface (FEATURE_CHECKLIST.md)
