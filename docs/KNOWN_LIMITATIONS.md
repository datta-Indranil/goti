# Known Limitations

Updated 2026-12-13. Each entry says whether it is **temporary** (will be fixed in a named phase) or a **platform limit** (documented, not fixable by GOTI).

## Verification gaps (temporary)

1. **Compiled and unit-tested on Linux only.** `flutter analyze` is clean and all tests pass (TEST_REPORT run 4), but no platform binary has been built here: Android needs Gradle/Maven hosts this sandbox can't reach, and Apple/Windows builds need those operating systems. CI builds all four.
2. *(Resolved in run 4: `pubspec.lock` and the configured platform folders are committed.)*
3. *(Resolved in run 4.)*
4. **PostGIS migration untested.** `20261211000300_spatial.sql` was skipped locally (no PostGIS in the sandbox). It must be verified with `supabase db reset`.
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
   - Achievements are computed on the device and not stored on the server yet (no achievement notifications until Phase 5).

10. **Routing has not met a live engine.** Both clients are tested against responses shaped from the official API documentation (openrouteservice GeoJSON directions; Valhalla `/route`), and the Edge Function against a fake openrouteservice. Untested live: the exact casing Valhalla expects for `bicycle_type` (the docs show lowercase), real openrouteservice error bodies, and timing.

11. **Phase 4 details.**
    - Planning along roads with the default engine needs an account (the server holds the key and the per-user quota). Guests can plan with straight lines, or a build can use a self-hosted Valhalla.
    - Waypoints can be added, undone and reversed, but not dragged.
    - There is no turn-by-turn navigation or "follow this route" while recording.
    - Route sharing with others (visibility other than private, shared geometry) arrives with Phase 5.
    - Whole-route offline downloads are off with the default tile provider (MAPS_ROUTING_AND_COSTS §1a). Which platforms MapLibre's offline manager supports is decided at runtime; the screen says when it isn't available.
    - The difficulty rating is a heuristic from distance and climbing, not a measured grade.

## Feature gaps (temporary, by phase)

- Photos on activities: moved to **Phase 5**, where they are shown to others (storage bucket with visibility tied to the activity).
- Social features: **Phase 5**.
- Bengali UI strings: the app is English-only for now. Bengali system strings (Material localizations) are supported, and app strings will move to ARB files before release.
- The local SQLite database is not encrypted (it relies on the OS sandbox and device encryption). SQLCipher was evaluated in Phase 3 and deferred; reasons in SECURITY_PRIVACY.md.
- Profile pictures are uploaded as picked (resized to ≤ 512 px by the picker). There is no in-app crop yet.

## Platform limits (permanent, documented to users)

- **Android:** OEM battery managers can kill background recording. Swiping the app away can end the recording, though data saved up to that point is kept. See GPS_RECORDING.md §6.
- **iOS:** force-quitting stops location updates. iOS will not relaunch the app to continue a ride.
- **macOS/Windows:** most machines only have Wi-Fi-based location (50–1000 m). Recording is offered only when a precise fix is detected, and never in the background.
- **Free infrastructure:** free Supabase projects pause after 7 days of inactivity and hold about 1,300 ride-hours of full-resolution GPS (MAPS_ROUTING_AND_COSTS.md §3). Public tile and routing services have no SLA. Nothing is promised to stay free at unlimited scale.
