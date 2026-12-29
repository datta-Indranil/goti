# Feature Completion Checklist

_Updated 2026-12-29 for 0.6.1 (test build)._

Checked against PART 5 of the master prompt, item by item. Statuses:

- **Built**: implemented and covered by automated tests on Linux (unit, widget or SQL).
- **Built, device check pending**: as above, but the behaviour depends on a phone, desktop OS or live service that has not been tried yet (RELEASE_CHECKLIST.md lists the device runs).
- **Partial**: some of it works; the note says what is missing.
- **Not built**: absent, with the reason. Nothing marked Built is a placeholder button.

"Device check pending" applies to every platform-specific item below, because no build has run on a device yet (KNOWN_LIMITATIONS §1, §5).

## Feature 1: Authentication and profile

| Item | Status | Where / note |
|---|---|---|
| Register, sign in, sign out | Built, live check pending | Email and password through Supabase Auth; sign-up confirmed by an emailed code. Live project untested. |
| Reset password | Built, live check pending | Emailed reset code, then a new password |
| Edit profile | Built | Name, @username, city, bio |
| Upload profile picture | Built, device check pending | Picker resizes to ≤ 512 px; no in-app crop |
| Distance units | Built | km / mi in Settings; every screen formats through one formatter |
| Default activity visibility | Built | Public / Followers / Private, per ride and as default |
| Privacy configuration | Built | Start/end trimming distance, privacy zones on a map, private profile with follow approval |
| Onboarding | Built | Three pages (what GOTI does, privacy, units) and guest mode; location is asked for only when you start a ride or show your position, with an explanation first |
| Empty dashboard, no fake rides | Built | EmptyState on Home, History, Progress; no sample data anywhere in `lib/` |

## Feature 2: Live cycling tracker

| Item | Status | Where / note |
|---|---|---|
| Live map, current/avg/max speed, distance, moving and elapsed time, elevation gain, GPS accuracy, recording status | Built, device check pending | Record screen; GPS indicator Searching / Weak / Good |
| Start, Pause, Resume, Finish, Discard (with confirmation) | Built | Orange start/stop control, 72 dp |
| Lifecycle: permissions, location services, session, unique id, local points, live metrics, route drawing | Built, device check pending | `lib/gps/` recorder; UUID per ride; points written in batches of 5 |
| Pause stops moving time, keeps route and state | Built | Tested in the recorder and engine |
| Finish: stop updates, process, final stats, save, summary, sync queue | Built | Outbox entry created in the same transaction as the ride |
| GPS engineering: accuracy filter, duplicates, invalid coordinates, timestamp checks, jumps, impossible speed, smoothing, moving/stopped, elevation noise; Haversine; raw kept apart from processed; thresholds configurable | Built | Dart engine matches the Python reference on 9 golden rides (GPS_VALIDATION.md); thresholds in `GpsConfig` |
| Android: foreground service, persistent notification, runtime permissions, process recovery | Built, device check pending | No background-location permission requested (foreground service with location type) |
| Android: battery restriction handling | Built, device check pending | Record screen shows a banner when GOTI is battery-optimised, with a shortcut to the system setting (0.6.0). No restricted permission used. |
| iOS: background location config, permission handling, lifecycle recovery | Built, device check pending | `UIBackgroundModes location`, recovery of an unfinished ride on next launch |
| iOS background execution testing | Not done | Needs a real iPhone; in the device checklist |
| No claim of surviving force-quit | Done | GPS_RECORDING.md §6 and the in-app recording explanation |
| GPS quality: accepted / rejected points, accuracy distribution, interruptions, distance quality | Built | Stored per ride, shown under "GPS quality" on the activity page |

## Feature 3: Ride summary

| Item | Status | Where / note |
|---|---|---|
| Distance, moving/elapsed time, avg/max speed, elevation gain, speed and elevation charts, route, date and time | Built | Activity summary screen |
| Edit title and description, visibility | Built | |
| Photos | Built, device check pending | Up to 10, metadata removed on the device |
| GPX export, delete | Built, device check pending | Share sheet / save dialog depends on platform |
| Calories labelled as estimates | Not shown | GOTI has no body-weight or power model, so it shows no calorie figure rather than an unlabelled guess. The `calories_estimate` column exists for later. |
| Achievements earned on this ride | Built (0.6.0) | "New on this ride" chips |

## Feature 4: Home dashboard

| Item | Status | Note |
|---|---|---|
| Weekly snapshot, total distance, rides, moving time, elevation | Built | From stored rides only |
| Recent activities, weekly progress | Built | |
| Personal records, goals | Built | Cards open Records and Goals |
| Achievements | Built (0.6.0) | Latest three, opens Records |

## Feature 5: Performance analytics

| Item | Status | Note |
|---|---|---|
| Filters 7 d, 30 d, 3 m, 6 m, 1 y, all time | Built | Every figure and chart recomputes on change (widget-tested) |
| Total and average distance, moving time, average speed, elevation, ride frequency, longest ride, monthly trends | Built | |
| Charts and previous-period comparison | Built | fl_chart; comparison shown as change against the previous period of equal length |
| Correct across DST | Built | Tested in four time zones |

## Feature 6: Map and route explorer

| Item | Status | Note |
|---|---|---|
| Interactive map, current location (on request) | Built, device check pending | MapLibre, OpenFreeMap tiles by default; configurable |
| Route planning by tapping points, real routing engine | Built, live check pending | Default since 0.6.1: the public FOSSGIS Valhalla server (fair use, no key). Or openrouteservice through GOTI's server (key never in the app), or your own Valhalla |
| Find a place by name or coordinates (0.6.1) | Built, live check pending | Photon search (public komoot server by default), ranked near the map; coordinates in decimal, N/E and DMS forms read on the device |
| Start from my location (0.6.1) | Built, device check pending | One fix after a tap, with the reason shown when it can't |
| Exact points; move or remove any point (0.6.1) | Built, device check pending | Cross-hair at the map centre; points listed with names; only neighbouring legs are re-planned |
| Saved routes, import, export (GPX) | Built | Synced between devices |
| Distance, elevation profile, difficulty estimate | Built | Difficulty is a heuristic, labelled as such |
| Bangladesh and international OSM data | Built | Any OSM-based provider; no region lock |
| Configurable tile and routing providers | Built | `env/*.json` |
| Route discovery | **Not built** | Finding other people's routes needs shared routes, which need the same start/end trimming as rides. Rides from people you follow show their trimmed route in the feed. |
| No promise of unlimited free maps | Done | MAPS_ROUTING_AND_COSTS.md, About screen attribution |

## Feature 7: Personal records

| Item | Status | Note |
|---|---|---|
| Fastest 400 m, 1 km, 5 km, 10 km (and 20, 40, 100 km) | Built | Best efforts from the processed track only |
| Longest ride, highest elevation gain, highest average speed (rides ≥ 5 km), monthly and annual distance | Built | |
| Current record, date achieved | Built | |
| Previous record and improvement history | Built (0.6.0) | "Previous: …" under each record; history sheet lists every time it was beaten with the improvement |
| Documented method | Done | GPS_RECORDING.md and `lib/analytics/domain/records.dart` doc comments |

## Feature 8: Goals and achievements

| Item | Status | Note |
|---|---|---|
| Weekly, monthly, annual distance; weekly rides; longest distance; elevation | Built | Goals screen |
| Progress indicators | Built | |
| Achievement notifications | Partial | Shown in the app (ride summary, Home, Records). No push notifications (not built at all, see Feature 10). |
| Only verifiable achievements | Done | Every achievement is a rule over stored rides |

## Feature 9: Activity history

| Item | Status | Note |
|---|---|---|
| Chronological list, calendar view | Built | Grouped by month |
| Date and distance filters, search, sorting | Built | |
| Activity details | Built | |

## Feature 10: Social community

| Item | Status | Note |
|---|---|---|
| Follow, followers/following, approve requests | Built, live check pending | |
| Feed, likes, comments, public profiles | Built, live check pending | |
| Activity sharing | Partial | Rides are shared with followers or everyone through visibility, and GPX files through the system share sheet. No public web link to a ride. |
| Notifications | Partial | In-app list and badge. **Push notifications not built** (would need FCM/APNs and a sender; GOTI has no paid services). |
| Block and report | Built | Reports go to a table; no moderation tool in the app |
| Public / followers / private enforced on the server | Built | RLS and SQL functions, 169 SQL assertions incl. spatial privacy |

## Feature 11: Import and export

| Item | Status | Note |
|---|---|---|
| GPX import (validated before saving), GPX export | Built | Refuses files over 25 MB, invalid XML, routes offered as rides, tracks without times, fewer than two points, overlapping segments, over 200,000 points or over 7 days |
| CSV activity export, JSON data export | Built | Also "Everything (.zip)" with GPX files and photos |
| FIT | **Evaluated, not built** | No Dart FIT parser with a 1.0 release and a compatible licence, and no corpus of real FIT files to validate against. Details in TECH_STACK.md. |

## Other parts of the prompt

| Part | Status | Note |
|---|---|---|
| 7: Offline-first sync (queue, retries, progress, conflicts, duplicates, recovery) | Built, live check pending | OFFLINE_SYNC.md; tested against a simulated server and the real SQL |
| 8: Desktop (analytics, activities, routes, GPX, profile, community; adaptive layout, keyboard, mouse, resizable) | Built, device check pending | Sidebar from 840 px; Ctrl/⌘ + 1–5 switch sections; minimum window 360 × 560 |
| 8: Desktop recording | Not offered | Desktop location is usually Wi-Fi based; the "try desktop location" probe is not built |
| 9: Security (RLS, TLS, secure storage, validation, rate limits, account deletion, data export, privacy zones) | Built | SECURITY_PRIVACY.md |
| 10: Cost control | Done | MAPS_ROUTING_AND_COSTS.md |
| 11: GPS unit tests | Built | `test/gps/` |
| 11: Integration tests | Partial | Registration/login against a fake server; recording, sync, history and privacy in widget and SQL tests; on-device smoke and frame-timing tests written (`integration_test/`), not yet run on a device |
| 11: Device tests (locked screen, background, GPS off, offline, permission revoked; desktop launch and resize) | Not done | RELEASE_CHECKLIST.md device matrix |
| Bengali interface | Not built | English only; Bengali system strings are supported |
