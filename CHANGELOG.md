# Changelog

Newest first. Each version heading starts with `## <version>` because the release workflow copies that section into the draft GitHub release.

## 0.6.0 — 2026-12-18

Release candidate (Phase 6). Not yet built on a device or published.

**New**
- GOTI's own icon on every platform, with dark launch screens and the Android 12+ splash.
- About screen: version, open-source licences, map data attribution, the privacy policy inside the app.
- Personal records now show the previous record and the full improvement history.
- Achievements appear on Home and on the ride that earned them.
- Android: Record warns when battery optimisation may stop a ride in the background and opens the system setting.
- Windows and macOS windows can't be shrunk below 360 × 560.

**Fixed**
- Tap targets under 48 dp: feed and comment avatars, banner buttons.
- Layouts that overflowed at 200 % text size: empty states, follow buttons on profiles, follow-request buttons.

**Release work**
- Android release signing from a keystore in CI secrets or `key.properties`; builds say clearly when they fall back to the debug key.
- Android backups leave out the sign-in token; plain HTTP to local servers is allowed in debug builds only.
- Apple privacy manifests and the export-compliance flag; Windows file properties name GOTI.
- Release workflow: checks, config validation, Android APK and AAB, Windows zip, unsigned macOS and iOS builds, emulator smoke test, draft GitHub release with checksums.
- Quality checks on 26 screens (accessibility, small phone at 200 % text, tablet, smallest window, desktop) and performance budgets for a 6-hour ride and 3,000 rides.
- Release guide, release checklist, store listing drafts, API reference, feature checklist.

## 0.5.0 — 2026-12-18

Community (Phase 5).

- Feed of your rides and those of people you follow, with route sketches drawn from the server's trimmed line.
- Activity pages for other people's rides, likes, comments, profiles, follow requests and approvals, followers and following.
- In-app notifications, search, block and report.
- Privacy zones placed on a map; shared maps are redrawn after every change.
- Ride photos: metadata removed on the device, synced, included in the data export.
- Start/end trimming is now measured on the ground and was corrected at high latitudes.

## 0.4.0 — 2026-12-16

Routes and maps (Phase 4).

- Explore map with your position on request.
- Route planning by tapping the map, through openrouteservice (via GOTI's server) or a self-hosted Valhalla.
- Elevation profile, distance and difficulty estimate; saved routes with sync; GPX route import and export; save a ride as a route.
- Map cache and offline route maps where the tile provider allows them.

## 0.3.0 — 2026-12-13

History and analytics (Phase 3).

- Activity history with search, filters, sorting and a calendar.
- Analytics with six periods and previous-period comparison; personal records, achievements and goals.
- Ride charts, GPX import and export, CSV/JSON/zip data export, account deletion.
- Sync across devices, guest rides kept when you sign in, a list of sync issues.

## 0.2.0 — 2026-12-13

GPS recorder (Phase 2).

- GPS processing engine checked against a reference implementation on 9 test rides.
- Live recording with map and statistics, pause and resume, background recording, recovery of an unfinished ride, ride summary.
- Upload queue with server-side checks and start/end trimming.

## 0.1.0 — 2026-12-11

Foundation (Phases 0 and 1).

- Architecture, database design and design system.
- Onboarding, sign-up and sign-in, password reset, guest mode, profile, settings, adaptive layout for phones, tablets and desktops.
