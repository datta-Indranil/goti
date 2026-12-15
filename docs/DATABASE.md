# Database Design

There are two databases.

1. **Supabase PostgreSQL + PostGIS.** The account's cross-device copy and the social graph. Migrations are in `supabase/migrations/`.
2. **On-device SQLite (Drift).** Each device's source of truth. Schema is in `lib/core/database/`.

The device never depends on the server to record, store or show a ride.

## 1. Server ER diagram

```mermaid
erDiagram
    AUTH_USERS ||--|| PROFILES : "1:1 (trigger)"
    PROFILES ||--|| USER_SETTINGS : has
    PROFILES ||--o{ PRIVACY_ZONES : defines
    PROFILES ||--o{ ACTIVITIES : records
    ACTIVITIES ||--o{ ACTIVITY_POINTS : "GPS (owner-only)"
    ACTIVITIES ||--o| ACTIVITY_STATISTICS : "quality + best efforts"
    ACTIVITIES ||--o{ ACTIVITY_PHOTOS : has
    ACTIVITIES ||--o{ ACTIVITY_LIKES : receives
    ACTIVITIES ||--o{ ACTIVITY_COMMENTS : receives
    PROFILES ||--o{ ROUTES : plans
    ROUTES ||--o{ ROUTE_POINTS : has
    PROFILES ||--o{ GOALS : sets
    PROFILES ||--o{ ACHIEVEMENTS : earns
    ACTIVITIES |o--o{ ACHIEVEMENTS : "earned on"
    PROFILES ||--o{ FOLLOWERS : "follower / followee"
    PROFILES ||--o{ BLOCKED_USERS : "blocker / blocked"
    PROFILES ||--o{ NOTIFICATIONS : receives
    PROFILES ||--o{ CONTENT_REPORTS : files

    ACTIVITIES {
        uuid id PK "client-generated (UUIDv7)"
        uuid user_id FK
        text title
        text description
        activity_type activity_type
        timestamptz start_time
        timestamptz end_time
        int elapsed_time_s
        int moving_time_s
        float distance_m
        float average_speed_mps
        float max_speed_mps
        float elevation_gain_m
        int calories_estimate "estimate"
        visibility visibility
        upload_state upload_state
        geography route_geometry "privacy-trimmed"
        timestamptz client_updated_at "LWW"
        timestamptz updated_at "server clock"
        timestamptz deleted_at "tombstone"
    }
    ACTIVITY_POINTS {
        uuid activity_id PK
        int seq PK
        uuid user_id
        timestamptz recorded_at
        float latitude
        float longitude
        float altitude
        real horizontal_accuracy
        real speed
        point_status processing_status
        int segment
    }
```

## 2. Table summary

| Table | Who can read | Who can write | Notes |
|---|---|---|---|
| profiles | any signed-in user unless blocked (either direction) | owner (update) | created by the `on_auth_user_created` trigger |
| user_settings | owner | owner (update) | units, default visibility, start/end trim, follow approval |
| privacy_zones | owner | owner | circles hidden from shared routes |
| activities | owner; others if `upload_state = complete`, not deleted, and the visibility rule passes | owner | `upload_state` can only become `complete` in the server finalize function |
| activity_points | **owner only** | owner | full-resolution GPS, including rejected samples with their status |
| activity_statistics | owner | owner | GPS quality metrics and best efforts for records |
| activity_photos | follows the activity's visibility | owner | storage bucket policies come in Phase 3 |
| routes / route_points | owner; others per visibility | owner | routes default to private |
| goals, achievements | owner | owner | achievements must reference verifiable activity data |
| followers | both parties; accepted edges are visible to non-blocked users | follower inserts; followee approves; either deletes | status is set by a trigger, so a client cannot self-approve |
| blocked_users | blocker | blocker | blocking deletes follows in both directions |
| activity_likes | whoever can see the activity | the liker, but not on their own activities | |
| activity_comments | whoever can see the activity | the author; the activity owner can delete | rate limited (10 per minute) |
| notifications | recipient | triggers only; the recipient may set `read_at` | column-level grant |
| content_reports | reporter | reporter | moderation reads with the service role; 20 per hour |

The visibility rule (`private.can_view_content`):

```
owner                          → yes
blocked (either direction)     → no
public                         → yes (signed-in users)
followers                      → only if an accepted follow exists
private                        → no
```

The `anon` role has no table privileges at all. Shared web links, if added later, will go through an Edge Function that returns a deliberately limited payload.

## 3. Idempotency and conflict rules

- IDs for activities, routes and goals are generated on the device, so a retried upload is `INSERT … ON CONFLICT (id) DO UPDATE` and cannot create duplicates. The test `re-uploading the same activity id is idempotent` covers this.
- `activity_points` uses the primary key `(activity_id, seq)`. Re-sending a chunk is `ON CONFLICT DO NOTHING`.
- Editable metadata uses last-writer-wins on `client_updated_at`. A trigger silently keeps the newer row, which is tested.
- `id` and `user_id` are immutable, enforced by trigger.
- Composite foreign keys `(activity_id, user_id) → activities(id, user_id)` guarantee that child rows belong to the activity owner without extra triggers.

## 4. Indexes

- `activities (user_id, start_time desc)`: history and dashboards.
- `activities (user_id, updated_at, id)`: incremental sync pull with a stable cursor.
- `activities (start_time desc) WHERE complete AND NOT deleted AND visibility <> private`: feed.
- GIST on `activities.route_geometry` and `routes.route_geometry`: spatial queries such as routes near me.
- `followers (followee_id, status)`, `notifications (recipient_id, created_at desc)`, `activity_comments (activity_id, created_at)`.

## 5. Spatial design (PostGIS)

- `route_geometry` is `geography(LineString, 4326)`. `geography` gives metres-correct distances without choosing a projection, which matters for a product used both in Bangladesh and abroad.
- The **shareable** geometry is computed on the server at finalize time (Phase 2) from `activity_points`. The steps are: drop rejected points, trim the first and last `start_end_trim_m` metres, remove any part inside the owner's privacy zones, then simplify. Because the server does this, a modified client cannot publish an untrimmed track.
- Point-in-time GPS stays as plain `latitude`/`longitude` columns. Points are never queried spatially one by one, and keeping them plain makes export simple.

## 6. Storage

| Bucket | Public | Path rule | Limit |
|---|---|---|---|
| `avatars` | read: yes | `avatars/<user_id>/…`, writable by that user only (tested) | 2 MB; JPEG/PNG/WebP |
| `activity-photos` | no | Planned for Phase 5 (with the feed), visibility tied to the activity | — |

## 7. On-device schema (Drift, schema version 3)

| Table | Purpose |
|---|---|
| `local_settings` | Single row: onboarding done, guest mode, units, default visibility, privacy trim, `needs_sync` flag |
| `cached_profiles` | Last known profile, so the Profile tab works offline |
| `activities` | Local activity records. Phase 1 reads them for the dashboard, and the dashboard shows an informative empty state |

Schema version 2 (Phase 2b, with a Drift `onUpgrade` step from v1):

- `raw_location_samples`: append-only, every observation as received. The primary key `(activity_id, seq)` makes re-writes idempotent.
- `recording_events`: pause and resume, anchored to the sample sequence (`before_seq`) so replay is exact.
- `processed_points`: the pipeline output per sample, with status, segment, cumulative distance and smoothed position.
- `sync_queue`: the outbox (`upload` / `update` / `delete`, attempts, back-off, `failed` state).
- New `activities` columns: elevation loss, GPS quality (accepted/rejected points, accuracy p50/p95, interruptions, longest gap), GPS config version, `synced_at`.

Crash recovery needs no extra table. An activity whose status is still `recording` or `paused` *is* the interrupted session.

Schema version 3 (Phase 3). Upgrades are tested against snapshots in `drift_schemas/` (`dart run drift_dev schema dump …`), so the upgraded schema must equal the fresh one exactly:

- `best_efforts`: fastest time per standard distance per activity, with where it starts and ends. Rows pulled from the server carry no position.
- `goals`: mirrors `public.goals`; dates are `YYYY-MM-DD` text because a goal's dates are calendar days, not instants.
- `key_values`: pull cursors (`pull.activities.<user>`, `pull.goals.<user>`) and the "keep guest rides on this device" answer.
- New `activities` columns: `best_efforts_version` (null = not computed yet), `points_state` (`local` / `remote` = pulled summary only / `downloaded`), `remote_updated_at`.
- `sync_queue` now also carries `goal` jobs (`upsert` / `delete`).

Which local rows the person in front of the app may see: their own plus rides saved on this device without an account (`lib/core/database/activity_scope.dart`). Another account's rides on a shared device stay hidden.

## 7a. Upload completion (server)

`public.finalize_activity_upload(activity_id, expected_points)` is SECURITY INVOKER, so RLS applies. It counts the caller's uploaded points, refuses with `P0409` if any are missing, marks the activity `complete`, then calls `private.build_shared_geometry()`. On plain PostgreSQL that is a no-op stub. With PostGIS it builds the line from accepted points, trims the start and end, cuts out privacy zones and simplifies. Tested in `upload.test.sql`, except for the PostGIS part.

Schema version 4 (Phase 4): `routes` (Drift class `SavedRoutes`, table name `routes`) and `route_points` mirror the server tables. A route's line is fixed once saved; re-planning saves a new route, so sync never reconciles point lists. Local-only columns: `routed_by` (who computed the line) and `offline_region_id` (MapLibre region holding its map).

## 7a-bis. Routes and routing (Phase 4, server)

- `routes.point_count`: written as the last step of an upload, which also moves `updated_at`. Other devices take a route only when all its points are there, so a pull in the middle of an upload can't leave half a route.
- `routes.elevation_gain_m` / `elevation_loss_m` are nullable: unknown climb (straight lines, files without elevation) isn't stored as 0.
- Route tombstones stay deleted (same trigger as activities and goals).
- `private.routing_requests` + `public.take_routing_quota()`: 20 routing requests a minute and 300 a day per user, `P0429` beyond that. Rows older than two days are removed as the user makes new requests. Clients can't read the table.

## 7b. Deletes are tombstones (Phase 3)

`public.delete_activity(id)` (SECURITY INVOKER, idempotent) sets `deleted_at`, and removes the points, statistics and photo rows straight away, so a tombstone costs almost no storage. With PostGIS, a trigger also clears the shared route. A trigger keeps tombstones deleted, so a late edit from another device can't bring a ride back. Goals got a `deleted_at` column with the same protection.

The owner's devices pull tombstones through the normal cursor (the select policy shows owners their own deleted rows; nobody else sees them). `private.purge_tombstones(older_than default '90 days')` hard-deletes old tombstones. Clients can't call it. To run it nightly with pg_cron (available on the free plan):

```sql
select cron.schedule('goti-purge-tombstones', '17 3 * * *',
  $$select private.purge_tombstones(interval '90 days')$$);
```

A device that stays offline longer than the purge age won't learn about deletes made meanwhile.

## 8. Testing

- `supabase/tests/local/run_local.sh` creates a throw-away PostgreSQL cluster. It applies a small Supabase shim (roles, `auth.uid()`, storage tables), then the migrations, then every `*.test.sql`.
- Each test file runs in `BEGIN … ROLLBACK` and checks itself (`tests.eq`, `tests.throws`). To run the same files against a real local Supabase stack, use `supabase/tests/run_against.sh`.
- Current result: see `docs/TEST_REPORT.md`. The PostGIS migration is skipped in the sandbox and must be verified on a Supabase stack.
