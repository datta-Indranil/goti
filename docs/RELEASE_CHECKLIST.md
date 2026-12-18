# Release checklist

Work through this for each release candidate. Record results (device, OS version, build, date, who) in `docs/TEST_REPORT.md`. Items marked 📱 need real hardware; they can't be checked in CI.

## A. Automated (must be green before tagging)

- [ ] CI on the release commit: database with PostGIS, Edge Functions, GPS reference, `flutter analyze`, `dart format`, `flutter test` (incl. time zones, quality sweep, performance budgets), three platform builds.
- [ ] Release workflow: configuration check passes with `--store`; Android APK and AAB signed with the **upload** key (the log shows the certificate); Windows, macOS and iOS builds produced.
- [ ] Optional: Android emulator smoke test (`device_smoke`).

## B. Device matrix 📱

Suggested minimum: a mid-range Android phone (Android 10–12, 4 GB RAM), a recent Android phone (14+), an iPhone (iOS 17+), a Mac, a Windows laptop. Use builds from the release workflow, not debug builds.

| Check | Android mid | Android new | iPhone | Mac | Windows |
|---|---|---|---|---|---|
| Installs; icon, name and dark launch screen look right | | | | | |
| `integration_test/app_smoke_test.dart` passes (`flutter test integration_test/app_smoke_test.dart -d <device>`) | | | | | |
| Onboarding → sign up with the email code → Home, against the production project | | | | | |
| Offline start: signed-in session kept, settings editable, sync after reconnecting | | | | | |
| Record 60 min with the screen locked; distance within 2 % of a measured course | | | | n/a | n/a |
| Pause / resume; kill the app mid-ride → recovery on relaunch | | | | n/a | n/a |
| Battery banner appears when GOTI is optimised; "Settings" opens the right list | | n/a | n/a | n/a | n/a |
| Ride summary: charts, map, best efforts, achievements, photos (add, delete) | | | | | |
| GPX import and export through the share sheet / save dialog | | | | | |
| Explore: map, location dot after the explanation, plan a route, save it | | | | | |
| Community with two accounts: follow (with approval), feed, like, comment, block, report | | | | | |
| Privacy zone added → the other account's view of old rides changes | | | | | |
| Export all data; delete the account; the other account no longer sees it | | | | | |
| TalkBack / VoiceOver: Home, Record, ride summary, feed are usable | | | | | |
| Largest font size: no cut-off text on Home, Record, summary, feed | | | | | |
| Desktop: window can't be made smaller than 360 × 560; sidebar ≥ 840 px | n/a | n/a | n/a | | |

## C. Performance 📱 (mid-range Android phone, profile build)

- [ ] **Cold start under 2 s:** `flutter run --profile --trace-startup -d <device>` writes `build/start_up_info.json`; `timeToFirstFrameMicros` < 2,000,000. Repeat three times after a reboot, record the median.
- [ ] **60 fps:** `flutter drive --profile -d <device> --driver=test_driver/perf_driver.dart --target=integration_test/perf_test.dart` writes `build/perf_timeline.timeline_summary.json`; `90th_percentile_frame_build_time_millis` and `90th_percentile_frame_rasterizer_time_millis` both under 16 ms (history scrolling, analytics, ride summary, live recording).
- [ ] Battery: a 60-minute recording uses a reasonable share of battery (note the percentage; compare with the previous release).

Host-side budgets (`test/performance/budgets_test.dart`) run in CI on every commit.

## D. Store readiness

- [ ] `PRIVACY_CONTACT` set; privacy policy hosted at a public URL that matches `assets/legal/privacy_policy.md`.
- [ ] A web page where people can ask for their account to be deleted without the app (Google Play requires one).
- [ ] Store texts, data-safety and privacy answers from [STORE_LISTING.md](STORE_LISTING.md) entered and still true for this build.
- [ ] Google Play foreground-service declaration (location type) with a short video of recording.
- [ ] Screenshots taken from release builds on real devices.
- [ ] Supabase production project: migrations applied, Edge Functions deployed with `ORS_API_KEY`, custom SMTP, backups, tombstone purge.
- [ ] Draft GitHub release reviewed; checksums match the files you upload.
