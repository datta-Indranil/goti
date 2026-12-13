# Security & Privacy

| Requirement | Implementation | Phase |
|---|---|---|
| Secure authentication | Supabase Auth: email + password, 6-digit email codes for confirmation and reset, refresh-token rotation | 1 |
| Row Level Security | On every table; tested with 55 SQL assertions (`supabase/tests`) | 1 |
| Encrypted transport | HTTPS only. `AppConfig` rejects non-HTTPS Supabase URLs except `localhost`/`127.0.0.1`/`10.0.2.2` in debug builds | 1 |
| Secure credential storage | Supabase session persisted through `SecureSessionStorage` (flutter_secure_storage: Keystore / Keychain / DPAPI) instead of plain shared preferences | 1 |
| No secrets in the client | Only the publishable key ships. `AppConfig` refuses `sb_secret_…` keys and JWTs whose role is `service_role` | 1 |
| Input validation | Client-side validators, and database CHECK constraints as the real boundary (tested) | 1 |
| Rate limiting | Supabase Auth built-in limits; database triggers for comments (10/min) and reports (20/h) | 1 |
| Privacy controls | Default visibility **followers**; per-activity visibility; follow approval; blocking | 1 (schema + settings UI) |
| Location privacy zones | Start/end trim (default on, 200 m) and privacy-zone circles applied **server-side** when building the shareable geometry; raw GPS points owner-only | Schema 1, enforcement 2 |
| Never expose private coordinates | `activity_points` is owner-only (tested); shared geometry is trimmed; `anon` has no table access (tested) | 1–2 |
| Location only with clear user action | Location permission is requested the first time the user taps **Start** on the recorder, after an explanation screen. Never at app launch or onboarding | 2 |
| Account deletion | Edge Function `delete-account` (service role, server-side only) → `auth.admin.deleteUser`; every table cascades from `auth.users` | 3 |
| User data export | GPX per activity, CSV/JSON of all activities and settings | 3 |
| Logging hygiene | No coordinates, tokens or emails in logs. `logging` records are level-filtered in release | 1 |

## Threat notes

- **Modified client publishing a full track.** This is prevented because the server computes `route_geometry` and clients cannot set `upload_state = complete` (tested).
- **Follower list scraping.** Accepted follow edges are visible to signed-in non-blocked users, which matches common social apps. Revisit if users request private follower lists.
- **Lost device.** The session lives in OS secure storage. Local SQLite is not encrypted in Phase 1. SQLCipher (`sqlcipher_flutter_libs` via drift) is evaluated in Phase 3; see KNOWN_LIMITATIONS.
