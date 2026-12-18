# GOTI server API

GOTI has no custom REST server. The app talks to Supabase:

- **PostgREST** for tables and database functions (`/rest/v1/…`). Every request carries the signed-in user's token; Row Level Security decides what each user may read and write (DATABASE.md §2, SECURITY_PRIVACY.md).
- **Storage** for profile pictures and ride photos.
- **Edge Functions** for the two things the database can't do alone: routing with a server-side key, and deleting an account.
- **Auth** for sign-up and sign-in with email codes.

The anonymous role has no table access. All examples are what `lib/` sends; the SQL tests in `supabase/tests/` and the Deno tests in `supabase/functions/*/handler_test.ts` check the behaviour described here.

## Tables used directly

| Table | Read | Write (by the owner unless noted) | Client code |
|---|---|---|---|
| `profiles` | signed-in users, unless blocked either way | update own | `lib/features/profile/data/` |
| `user_settings` | own | update own | `lib/features/settings/data/` |
| `activities` | own; others' when finished, not deleted and visible | insert/update **only** the sync columns (see below) | `lib/sync/` |
| `activity_points`, `activity_statistics` | own only | own | `lib/sync/` |
| `activity_photos` | follows the ride's visibility | insert, delete (no update) | `lib/sync/`, `lib/photos/` |
| `routes`, `route_points` | own (routes are private) | own | `lib/sync/` |
| `goals` | own | own | `lib/sync/` |
| `followers` | both people; accepted follows to non-blocked users | follower inserts, followee approves, either deletes | `lib/community/data/` |
| `blocked_users` | blocker | blocker | same |
| `activity_likes` | whoever sees the ride (minus blocked) | liker, not on own rides | same |
| `activity_comments` | whoever sees the ride (minus blocked) | author inserts and edits the body; author or ride owner deletes | same |
| `content_reports` | reporter | reporter | same |
| `privacy_zones` | own | own | same |

Activity columns clients may write: `id, user_id, title, description, activity_type, source, start_time, end_time, elapsed_time_s, moving_time_s, distance_m, average_speed_mps, max_speed_mps, elevation_gain_m, calories_estimate, visibility, point_count, client_updated_at` (and `deleted_at` through `delete_activity`). `upload_state`, `route_geometry` and `shared_route_stale` belong to the server.

Uploads are idempotent: ids are made on the device, rows use `ON CONFLICT … DO UPDATE` (last writer wins by `client_updated_at`), points `ON CONFLICT DO NOTHING`.

## Database functions (`POST /rest/v1/rpc/<name>`)

All require a signed-in user. "Invoker" functions run under the caller's RLS; "definer" functions say why they need more.

### Sync and rides

| Function | Arguments | Returns | Notes |
|---|---|---|---|
| `finalize_activity_upload` | `p_activity_id uuid, p_expected_points int` | the activity row | definer (writes `upload_state`); only the caller's ride. `P0409` if points are missing, `P0002` if not found. Builds the shared line |
| `delete_activity` | `p_activity_id uuid` | void | tombstone; removes points, statistics and photo rows. Photo **files** are removed by the app first |
| `take_routing_quota` | — | void | used by the `route` function: 20/min, 300/day, else `P0429` |

### Community

| Function | Arguments | Returns |
|---|---|---|
| `activity_feed` | `p_user uuid?, p_before_start timestamptz?, p_before_id uuid?, p_limit int = 20` (≤ 50) | `activity_card[]`, newest first. Without `p_user`: yours and accepted followees'. Page with the last card's `(start_time, id)` |
| `activity_cards` | `p_ids uuid[]` (≤ 100) | `activity_card[]` for finished rides you may see |
| `shared_routes` | `p_ids uuid[]` (≤ 50), `p_thumbnail bool = true` | `(id, geojson)`: the trimmed, zone-cut line as GeoJSON `LineString`/`MultiLineString`; thumbnails ~300 steps |
| `profile_card` | `p_user uuid` | one row (none if blocked): profile, counts, `i_follow`, `follows_me`, `pending_request_count` (yours), `is_me` |
| `search_profiles` | `p_query text` (2–60 chars), `p_limit int = 20` | `(id, username, display_name, avatar_path, city, i_follow)` |
| `follow_list` | `p_user uuid, p_kind 'followers'\|'following', p_limit, p_offset` | people with `status`, `since`, `i_follow`; `22023` for another kind |
| `activity_comment_list` | `p_activity uuid, p_limit int = 200` | comments oldest first, with author and `can_delete` |
| `activity_likers` | `p_activity uuid, p_limit int = 200` | people who liked it |
| `my_notifications` | `p_before timestamptz?, p_before_id uuid?, p_limit int = 30` | inbox with actor, ride title, comment excerpt, `request_pending` |
| `unread_notification_count` | — | int |
| `mark_notifications_read` | `p_up_to timestamptz?` | how many changed |
| `my_blocked_users` | — | definer: your block list (blocked profiles are hidden from you otherwise) |
| `rebuild_my_shared_routes` | `p_limit int = 25` (≤ 100) | definer: redraws your hidden shared lines; returns how many still wait |

`activity_card` = `id, user_id, username, display_name, avatar_path, title, description, activity_type, start_time, elapsed_time_s, moving_time_s, distance_m, average_speed_mps, max_speed_mps, elevation_gain_m, visibility, like_count, comment_count, liked_by_me, photo_paths text[]`.

### Error codes the app handles

| Code | Meaning | App behaviour |
|---|---|---|
| `42501` | not allowed (RLS or privilege) | "You don't have permission to do that." |
| `23505` | duplicate | treated as already done (likes, follows, blocks, uploads) |
| `23514` / `22023` | invalid value | validation message; sync jobs marked failed with the reason |
| `P0409` | upload incomplete | sync retries the points |
| `P0413` | more than 10 photos on a ride | message |
| `P0429` | rate limit (comments 10/min, reports 20/h, follows 60/h, likes 300/h, routing) | "You're doing that too often" |

## Storage

| Bucket | Path | Rules |
|---|---|---|
| `avatars` (public read) | `<user_id>/<file>` | owner writes; JPEG/PNG/WebP ≤ 2 MB |
| `activity-photos` (private) | `<user_id>/<activity_id>/<photo_id>.jpg` | owner writes into own rides; others read while they may see the ride, through signed links (1 h); JPEG ≤ 5 MB |

## Edge Functions (`POST /functions/v1/<name>`)

Both take the user's token in `Authorization: Bearer …` and check it themselves rather than relying on the gateway check (`verify_jwt = false` in `config.toml`): `delete-account` with `auth.getUser`, which works with both legacy and new asymmetric JWT signing keys, and `route` through the quota function, which runs with the caller's token.

### `route`

Request:

```json
{ "waypoints": [[90.41, 23.78], [90.43, 23.80]], "profile": "cycling-regular",
  "avoid_hills": false, "prefer_quiet": false }
```

`waypoints`: 2–25 `[lon, lat]` pairs, at most 300 km across. `profile`: `cycling-regular`, `cycling-road`, `cycling-mountain` or `cycling-electric`.

Response `200`:

```json
{ "provider": "openrouteservice", "distance_m": 4120.5, "ascent_m": 12, "descent_m": 9,
  "duration_s": 960, "coordinates": [[90.41, 23.78, 8.0], …] }
```

Errors: `401 sign_in_required`, `400 invalid_json` / `invalid_request` (with `detail`), `429 rate_limited` (GOTI quota or openrouteservice), `422 no_route`, `502 routing_failed`, `503 routing_unavailable`. The openrouteservice key (`ORS_API_KEY`) never leaves the server.

### `delete-account`

Request: `{ "confirm": "DELETE" }`. Removes the user's files in `avatars` and `activity-photos` (all folders), then the auth user, which cascades to every row. Response `200 { "deleted": true }`; errors `401 missing_token` / `invalid_token`, `400 confirmation_required`, `500 deletion_failed` (account left intact).

## Auth

Email sign-up and password reset use 6-digit codes (`supabase/config.toml`, `supabase/templates/`). Sessions are stored in the platform's secure storage.
