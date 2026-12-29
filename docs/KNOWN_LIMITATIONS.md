# Known Limitations

Updated 2026-12-18 (0.6.0). Each entry says whether it is **temporary** (will be fixed in a named phase) or a **platform limit** (documented, not fixable by GOTI).

## Verification gaps (temporary)

1. **Built in CI, not yet tried on real devices.** Since 2026-12-18 GitHub Actions builds Android (APK and App Bundle), Windows, macOS and iOS (unsigned) and runs an Android emulator smoke test, all green (TEST_REPORT run 9). Nothing has run on a real phone or computer yet, so GPS, background recording, battery behaviour and desktop windows are unverified there. This workspace still can't build Android itself (its Gradle/Maven hosts are blocked).
2. *(Resolved in run 4: `pubspec.lock` and the configured platform folders are committed.)*
3. *(Resolved in run 4.)*
4. *(Resolved in run 7: all spatial migrations apply and are tested on PostgreSQL 16 + PostGIS 3.4; CI installs PostGIS and fails without it. Still to do once: `supabase db reset` on Supabase's own image.)*
5. **No device testing yet.** Nothing has run on a phone or desktop.

6. **The GPS engine is validated in simulation only.** The Dart port now matches the reference on all 9 golden fixtures (run 4), but no real ride has been recorded. The golden fixtures were produced on Linux. Another OS's maths library could differ in the last bits, which the tests tolerate for numbers (1e-9 relative), but in theory it could flip a borderline moving/stopped decision.

7. **Recorder simplifications (Phase 2b).**
   - The recorder goes straight from Start to recording. There is no separate "wait for a good fix" step, but the GPS indicator shows Searching/Weak until accuracy is ≤ 15 m.
   - The location stream keeps running while paused, so resuming is instant. This uses more battery while paused.
   - Desktop recording is hidden entirely. The "Try desktop location" probe is not built.
   - Maps need a network connection for tiles. Offline map caching is Phase 4. Recording itself never needs the network.

8. **Phase 3 sync is tested against a simulated server only.** The in-memory server applies the same rules as the SQL (which is tested separately), but the PostgREST filters for cursors (`or=(updated_at.gt."…",and(…))`) and the Edge Function have not met a live Supabase project yet.

9. **Phase 3 details.**
   - Rides pulled from another device: distance along the track (charts) is recomputed from positions and can differ slightly from the recorded total; totals and best efforts keep the recording device's figures.
   - GPX imports have no accuracy or Doppler data, so the engine's fallbacks apply: re-imported GOTI rides were within 0.4–3.3 % on realistic tracks, more on very short or adversarial ones.
   - Goal progress and analytics compute "now" when the screen builds; a screen left open across midnight updates on the next data change or revisit.
   - Achievements are computed on the device and not stored on the server. Since 0.6.0 they are shown on the ride that earned them and on Home; there are no push notifications for them.

10. **Routing has not met a live engine.** Both clients are tested against responses shaped from the official API documentation (openrouteservice GeoJSON directions; Valhalla `/route`), and the Edge Function against a fake openrouteservice. Untested live: the exact casing Valhalla expects for `bicycle_type` (the docs show lowercase), real openrouteservice error bodies, and timing.

11. **Phase 4 details.**
    - Planning along roads with the default engine needs an account (the server holds the key and the per-user quota). Guests can plan with straight lines, or a build can use a self-hosted Valhalla.
    - Waypoints can be added, undone and reversed, but not dragged.
    - There is no turn-by-turn navigation or "follow this route" while recording.
    - Planned routes stay private: sharing them with others is not built (a route saved from a ride would need the same start/end trimming as rides first).
    - Whole-route offline downloads are off with the default tile provider (MAPS_ROUTING_AND_COSTS §1a). Which platforms MapLibre's offline manager supports is decided at runtime; the screen says when it isn't available.
    - The difficulty rating is a heuristic from distance and climbing, not a measured grade.

12. **Phase 5 is tested against a fake server and a local PostgreSQL**, not a live Supabase project. Untested live: Storage uploads with `upsert`, signed photo links, PostgREST calling the new functions, the `follow_accepted` notification type added in a migration.

13. **Phase 5 details.**
    - Notifications are in-app only. There are no push notifications, so nothing arrives while GOTI is closed; the list and badge refresh when Community or the inbox is opened or pulled down.
    - Likes and comments need a connection at the moment you send them (they aren't queued like rides). The app says so and puts the like back.
    - Photos: JPEG, PNG, WebP, GIF, BMP, TIFF. HEIC and RAW can't be decoded on the device yet; on iPhones the picker normally hands over a JPEG. No captions, no reordering, up to 10 per ride.
    - Photos are kept in the local database (about 0.3–1 MB each) for as long as the ride exists, so they show offline.
    - Search finds every profile by name or @username (except people you blocked or who blocked you). There is no "hide me from search" setting yet.
    - After adding a privacy zone or changing trimming, others see no map for your rides until the redraw finishes (it runs in batches of 25 and resumes on the next start or from Settings).
    - The feed shows only people you follow and yourself; there is no discovery feed, clubs, segments or leaderboards.
    - Reports are stored for moderation, but there is no moderation tool in the app; the operator reads them in the Supabase dashboard.

14. **Phase 6 (release candidates).**
    - **Apple builds are unsigned.** The workflow produces `GOTI.app` (macOS) and `Runner.app` (iOS) without code signing; installing on an iPhone, TestFlight and notarisation need the owner's Apple Developer account (RELEASE.md, "Apple").
    - **Windows is a zip, not an MSIX.** It runs after unzipping; an MSIX for the Microsoft Store needs a signing certificate or Partner Center identity (RELEASE.md, "Windows").
    - **Android builds are signed with the debug key unless the upload-key secrets are set.** Those files are named `-test-signed` and are for testing only; Play needs `-upload-signed`.
    - **Startup time and frame rate have not been measured on a device.** The tests that measure them are written (`integration_test/perf_test.dart`, `--trace-startup`); the budgets checked so far run in the test VM.
    - Store screenshots are not made yet: they should come from the device runs, not from test renders.
    - iOS background recording has not been tested on an iPhone (Feature 2 asks for it); it is in the device matrix.

15. **0.6.1: public routing and place search.** Builds without their own servers use the public FOSSGIS Valhalla server for routing and komoot's public Photon server for place search. Both are free for fair use with no guarantee of availability or speed; heavy use gets throttled or blocked. GOTI identifies itself, spaces routing requests a second apart and waits for a pause in typing, but a larger user base needs its own servers (MAPS_ROUTING_AND_COSTS.md §2, §2a). Search results depend on OpenStreetMap: small shops or new roads in Bangladesh may be missing. Neither service has been tried from a phone yet.
16. **Community needs a Supabase project.** The code is complete and tested against a local PostgreSQL, but the test builds have no server, so Community shows "No server in this build". Setting one up takes a Supabase account and the "Deploy backend" workflow (RELEASE.md, Server). That workflow has not run against a real project yet.

## Feature gaps (temporary)

- **Route discovery** (finding other people's routes, Feature 6) is not built. Planned routes are private, and sharing them would need the same start/end trimming as rides.
- **Push notifications** are not built (Features 8 and 10); notifications are in-app only.
- **FIT import** is not built: no reliable parser with a compatible licence yet (TECH_STACK.md). GPX import and export work.
- **No public web link to a ride.** Rides are shared inside GOTI by visibility, and as GPX files through the system share sheet.
- **Calories are not shown.** GOTI has no weight or power model, so it shows no estimate rather than a doubtful one.

- Bengali UI strings: the 0.6.0 release candidates are English-only. Bengali system strings (Material localizations) are supported; moving the app's own strings to ARB files and translating them is still to do.
- The local SQLite database is not encrypted (it relies on the OS sandbox and device encryption). SQLCipher was evaluated in Phase 3 and deferred; reasons in SECURITY_PRIVACY.md.
- Profile pictures are uploaded as picked (resized to ≤ 512 px by the picker). There is no in-app crop yet.

## Platform limits (permanent, documented to users)

- **Android:** OEM battery managers can kill background recording. Swiping the app away can end the recording, though data saved up to that point is kept. See GPS_RECORDING.md §6.
- **iOS:** force-quitting stops location updates. iOS will not relaunch the app to continue a ride.
- **macOS/Windows:** most machines only have Wi-Fi-based location (50–1000 m). Recording is offered only when a precise fix is detected, and never in the background.
- **Free infrastructure:** free Supabase projects pause after 7 days of inactivity and hold about 1,300 ride-hours of full-resolution GPS (MAPS_ROUTING_AND_COSTS.md §3). Public tile and routing services have no SLA. Nothing is promised to stay free at unlimited scale.
