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

## Feature gaps (temporary, by phase)

- Pulling rides recorded on other devices, the guest → account migration prompt, and a list of failed uploads in Settings: **Phase 3**.
- Speed and elevation charts, GPX export and photos on the ride summary: **Phase 3**.
- History, analytics, charts, records, goals, achievements, GPX/CSV/JSON import and export, account deletion (Edge Function): **Phase 3**.
- Maps and routing: **Phase 4**. Social features: **Phase 5**.
- Bengali UI strings: the app is English-only for now. Bengali system strings (Material localizations) are supported, and app strings will move to ARB files before release.
- The local SQLite database is not encrypted. SQLCipher via drift is to be evaluated in Phase 3.
- Profile pictures are uploaded as picked (resized to ≤ 512 px by the picker). There is no in-app crop yet.

## Platform limits (permanent, documented to users)

- **Android:** OEM battery managers can kill background recording. Swiping the app away can end the recording, though data saved up to that point is kept. See GPS_RECORDING.md §6.
- **iOS:** force-quitting stops location updates. iOS will not relaunch the app to continue a ride.
- **macOS/Windows:** most machines only have Wi-Fi-based location (50–1000 m). Recording is offered only when a precise fix is detected, and never in the background.
- **Free infrastructure:** free Supabase projects pause after 7 days of inactivity and hold about 1,300 ride-hours of full-resolution GPS (MAPS_ROUTING_AND_COSTS.md §3). Public tile and routing services have no SLA. Nothing is promised to stay free at unlimited scale.
