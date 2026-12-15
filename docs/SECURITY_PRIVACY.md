# Security & Privacy

| Requirement | Implementation | Phase |
|---|---|---|
| Secure authentication | Supabase Auth: email + password, 6-digit email codes for confirmation and reset, refresh-token rotation | 1 |
| Row Level Security | On every table; tested with 75 SQL assertions (`supabase/tests`) | 1 |
| Encrypted transport | HTTPS only. `AppConfig` rejects non-HTTPS Supabase URLs except `localhost`/`127.0.0.1`/`10.0.2.2` in debug builds | 1 |
| Secure credential storage | Supabase session persisted through `SecureSessionStorage` (flutter_secure_storage: Keystore / Keychain / DPAPI) instead of plain shared preferences | 1 |
| No secrets in the client | Only the publishable key ships. `AppConfig` refuses `sb_secret_…` keys and JWTs whose role is `service_role` | 1 |
| Input validation | Client-side validators, and database CHECK constraints as the real boundary (tested) | 1 |
| Rate limiting | Supabase Auth built-in limits; database triggers for comments (10/min) and reports (20/h) | 1 |
| Privacy controls | Default visibility **followers**; per-activity visibility; follow approval; blocking | 1 (schema + settings UI) |
| Location privacy zones | Start/end trim (default on, 200 m) and privacy-zone circles applied **server-side** when building the shareable geometry; raw GPS points owner-only | Schema 1, enforcement 2 |
| Never expose private coordinates | `activity_points` is owner-only (tested); shared geometry is trimmed; `anon` has no table access (tested) | 1–2 |
| Location only with clear user action | Location permission is requested the first time the user taps **Start** on the recorder, after an explanation screen. Never at app launch or onboarding | 2 |
| Account deletion | Edge Function `delete-account`: verifies the caller's token with Supabase Auth, requires an explicit `DELETE` confirmation, removes the user's storage objects, then `auth.admin.deleteUser` (every table cascades from `auth.users`). The server-side key comes from the function environment (`SUPABASE_SECRET_KEYS`, falling back to the legacy service-role key) and never reaches the app. The device's copy is touched only after the server confirms, and the user chooses to keep rides as device-only or erase them. Tested: 7 Deno tests + client widget tests | 3 ✅ |
| User data export | Zip with activities (CSV + JSON), a GPX per ride, goals, settings and profile; also CSV or JSON alone, and GPX per ride. Works offline from local data. CSV cells that a spreadsheet would run as formulas are neutralised | 3 ✅ |
| Shared device | Each account sees only its own rides plus device-only rides; signing out never deletes rides | 3 ✅ |
| Routing key | The openrouteservice key lives only in the `route` Edge Function's secrets. The function identifies the caller through a per-user quota RPC that runs with the caller's own token, so it needs no server-side database key. Invalid requests are refused before any quota or key is used (tested) | 4 ✅ |
| Location on maps | "Show my position" asks after a tap and an explanation, uses a foreground-only stream (no recording service), and nothing from it is stored or sent (tested: no location use before the user asks) | 4 ✅ |
| Logging hygiene | No coordinates, tokens or emails in logs. `logging` records are level-filtered in release | 1 |

## Threat notes

- **Modified client publishing a full track.** This is prevented because the server computes `route_geometry` and clients cannot set `upload_state = complete` (tested).
- **Follower list scraping.** Accepted follow edges are visible to signed-in non-blocked users, which matches common social apps. Revisit if users request private follower lists.
- **Lost device.** The session lives in OS secure storage. The local SQLite database is not encrypted; on phones it sits in the app's private storage, protected by the OS sandbox and device encryption. SQLCipher via drift (`sqlite3` with `sqlcipher` build hooks) remains an option; it would add a key-management problem (the key must live in secure storage and survive OS backups) and measurable write overhead during recording, so it is deferred until there is a concrete need. See KNOWN_LIMITATIONS.
- **GPX exports contain the full route,** including start and end. The export screen says so; privacy zones apply only to what others see.
- **Imported GPX files** are parsed with a size cap (25 MB), a point cap (200,000), coordinate and time validation, and no entity expansion (package:xml does not resolve external entities).
