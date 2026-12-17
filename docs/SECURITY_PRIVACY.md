# Security & Privacy

| Requirement | Implementation | Phase |
|---|---|---|
| Secure authentication | Supabase Auth: email + password, 6-digit email codes for confirmation and reset, refresh-token rotation | 1 |
| Row Level Security | On every table; tested with 169 SQL assertions (`supabase/tests`), including PostGIS | 1, 5 |
| Encrypted transport | HTTPS only. `AppConfig` rejects non-HTTPS Supabase URLs except `localhost`/`127.0.0.1`/`10.0.2.2` in debug builds | 1 |
| Secure credential storage | Supabase session persisted through `SecureSessionStorage` (flutter_secure_storage: Keystore / Keychain / DPAPI) instead of plain shared preferences | 1 |
| No secrets in the client | Only the publishable key ships. `AppConfig` refuses `sb_secret_…` keys and JWTs whose role is `service_role` | 1 |
| Input validation | Client-side validators, and database CHECK constraints as the real boundary (tested) | 1 |
| Rate limiting | Supabase Auth built-in limits; database triggers for comments (10/min), reports (20/h), follows (60/h), likes (300/h); routing (20/min, 300/day) | 1, 4, 5 |
| Privacy controls | Default visibility **followers**; per-activity visibility; follow approval; blocking | 1 (schema + settings UI) |
| Location privacy zones | Start/end trim (default on, 200 m, measured along the ground) and privacy-zone circles (+5 m margin) applied **server-side** when building the shareable line; raw GPS points owner-only. Adding a zone or changing trimming hides all the user's shared lines in one statement until they are rebuilt. Zones are set on a map in Settings. Tested with PostGIS in Dhaka and at 60°N | Schema 1, enforcement 2, fixed and UI 5 ✅ |
| Never expose private coordinates | `activity_points` is owner-only (tested); others get lines only through `shared_routes()` (trimmed, zone-cut, simplified) and only for rides they may see; clients cannot write `route_geometry`, `upload_state` or `shared_route_stale` (column privileges, tested); `anon` has no table access (tested) | 1–2, 5 ✅ |
| Activity photos | Decoded and re-encoded on the device before storing: rotation applied, EXIF (GPS, time, camera), XMP, ICC and text chunks dropped, ≤ 2048 px (tested on a GPS-tagged JPEG). Private bucket `activity-photos`, path `<user>/<ride>/<id>.jpg`; owners write only their own folder and rides; others read a file only while they may see its ride (signed links, 1 h). Deleted with the ride and with the account | 5 ✅ |
| Community visibility | Feed, profiles, comments, likes, search and notifications are `SECURITY INVOKER` functions over RLS; blocking hides both directions everywhere and removes follows and notifications between the two (tested) | 5 ✅ |
| Location only with clear user action | Location permission is requested the first time the user taps **Start** on the recorder, after an explanation screen. Never at app launch or onboarding | 2 |
| Account deletion | Edge Function `delete-account`: verifies the caller's token with Supabase Auth, requires an explicit `DELETE` confirmation, removes the user's storage objects, then `auth.admin.deleteUser` (every table cascades from `auth.users`). The server-side key comes from the function environment (`SUPABASE_SECRET_KEYS`, falling back to the legacy service-role key) and never reaches the app. The device's copy is touched only after the server confirms, and the user chooses to keep rides as device-only or erase them. Tested: 7 Deno tests + client widget tests | 3 ✅ |
| User data export | Zip with activities (CSV + JSON), a GPX per ride, goals, settings and profile; also CSV or JSON alone, and GPX per ride. Works offline from local data. CSV cells that a spreadsheet would run as formulas are neutralised | 3 ✅ |
| Shared device | Each account sees only its own rides plus device-only rides; signing out never deletes rides | 3 ✅ |
| Routing key | The openrouteservice key lives only in the `route` Edge Function's secrets. The function identifies the caller through a per-user quota RPC that runs with the caller's own token, so it needs no server-side database key. Invalid requests are refused before any quota or key is used (tested) | 4 ✅ |
| Location on maps | "Show my position" asks after a tap and an explanation, uses a foreground-only stream (no recording service), and nothing from it is stored or sent (tested: no location use before the user asks) | 4 ✅ |
| Logging hygiene | No coordinates, tokens or emails in logs. `logging` records are level-filtered in release | 1 |

## Threat notes

- **Modified client publishing a full track.** Prevented: the server computes `route_geometry`, and clients have no write privilege on it or on `upload_state` (tested). *Correction (run 7):* before Phase 5 an owner could write their own `route_geometry` through the table API, so a buggy or modified client could have published its own untrimmed track; this document said otherwise. Fixed with column privileges.
- **Photos of a ride after it is made private.** Photo files are readable only while the reader may see the ride, and signed links last one hour, so a link copied before the change can work for up to an hour.
- **Search and follower lists.** Any signed-in user can find a profile by name and see accepted follows, as in common social apps. Revisit with a "hide from search" setting if users ask.
- **Lost device.** The session lives in OS secure storage. The local SQLite database is not encrypted; on phones it sits in the app's private storage, protected by the OS sandbox and device encryption. SQLCipher via drift (`sqlite3` with `sqlcipher` build hooks) remains an option; it would add a key-management problem (the key must live in secure storage and survive OS backups) and measurable write overhead during recording, so it is deferred until there is a concrete need. See KNOWN_LIMITATIONS.
- **GPX exports contain the full route,** including start and end. The export screen says so; privacy zones apply only to what others see.
- **Imported GPX files** are parsed with a size cap (25 MB), a point cap (200,000), coordinate and time validation, and no entity expansion (package:xml does not resolve external entities).
