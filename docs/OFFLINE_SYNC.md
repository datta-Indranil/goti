# Offline-first Synchronization

Non-negotiable: a user can open GOTI with no network, record, pause, resume, finish, save and browse history. When the network returns, everything syncs. A local activity is never deleted because of sync.

## 1. Principles

1. **The device database is authoritative for its own recordings.** The server is a replica plus the social layer.
2. **Outbox pattern.** Every local change that must reach the server writes a `sync_queue` row in the same Drift transaction as the change itself. If the change is saved, its sync intent is saved.
3. **Idempotent operations only.** Uploads use client-generated UUIDv7 IDs plus upserts. Point chunks use primary key `(activity_id, seq)` with `ON CONFLICT DO NOTHING`. Replaying any step any number of times is safe.
4. **Server confirmation before state change.** An activity's local `sync_state` becomes `synced` only after the server finalize call reports `upload_state = complete` with the expected point count. Local data is kept after that too. Sync never deletes local rows. Only an explicit user delete does, and that is itself synced as a tombstone.

## 2. Activity upload sequence

```
local finish ─► sync_queue(upload_activity, id)   [same transaction as the activity row]
SyncWorker picks the job (FIFO, one at a time per entity):
  1. upsert activities row            (upload_state forced to 'incomplete' by the server)
  2. upsert activity_points in chunks of 1000 (ON CONFLICT DO NOTHING); progress = chunks done / total
  3. rpc finalize_activity_upload(id, expected_point_count, points_sha256)
       server checks the count/hash → builds the privacy-trimmed route_geometry →
       sets upload_state = 'complete' → returns the canonical row
  4. local: sync_state = synced, server_updated_at = returned updated_at; delete the queue row
```

A crash between any of these steps simply repeats the job from step 1.

## 3. Triggers, retries and errors

| Trigger | Notes |
|---|---|
| App start, app resume | Always |
| Activity finished or edited | Immediate attempt |
| Connectivity regained | `connectivity_plus` is used only as a hint. The real test is the request itself |
| Every 5 minutes while in the foreground | Bounded |
| Pull-to-refresh | Manual |

Backoff is exponential with full jitter: base 30 s, multiplier 2, cap 1 h. Errors are classified as follows.

| Error | Action |
|---|---|
| Network / timeout / 5xx | Retry with backoff |
| 401 / expired session | Refresh the session once, then retry. If the refresh is impossible, pause sync and show "Sign in to sync" |
| 409 / 23505 conflict | Treat as already applied (idempotent) and continue |
| 4xx validation (23514 etc.) | Mark the job `failed` and show it in Settings → Sync with the reason. No infinite retries. The local data is untouched |
| Rate limit (P0429 / 429) | Retry after the indicated delay |

## 4. Pull (other devices)

- Incremental pull per table, ordered by `(updated_at, id)` and stored as a cursor in `local_settings`. A composite cursor avoids missing rows that share a timestamp.
- Activity summaries are pulled eagerly. GPS points are fetched lazily when the user opens an activity on a device that did not record it.
- Tombstones (`deleted_at`) delete the local copy unless that copy has unsynced local edits. In that case, a "deleted on another device" conflict is shown and the user decides.

## 5. Conflict handling

| Data | Rule |
|---|---|
| GPS points and computed statistics | Immutable after finish, and recorded by exactly one device, so there are no conflicts |
| Title, description, visibility | Last writer wins by `client_updated_at`. The server trigger keeps the newer row, and the client adopts the returned canonical row |
| Settings | Last writer wins per row |
| Goals, routes | Last writer wins. Deletes are tombstones |

The client stamps `client_updated_at` with the device clock. Clock skew is a known weakness, so the server also rejects timestamps more than 24 h in the future (Phase 2 constraint).

## 6. Guest mode → account

Activities recorded in guest mode have `user_id = null` and `sync_state = local_only`. After the first sign-in, GOTI asks: "Add N rides recorded on this device to your account?" Yes assigns the `user_id` and enqueues uploads. No keeps them local-only. Nothing is uploaded without that answer.

## 7. Implementation status

- **Phase 1:** settings push and pull with the `needs_sync` flag.
- **Phase 2b:** the activity outbox and `ActivitySyncService` (`lib/sync/`).
  - Implemented: upload (activity row, 1,000-point chunks, statistics, finalize), metadata updates, deletes as tombstones, exponential back-off with jitter, and error classification (retry / fail / stop for auth).
  - Triggers: after finishing a ride, on app resume, and on sign-in.
- **Phase 3:**
  - Server deletes are tombstones (`public.delete_activity`; DATABASE.md §7b). Phase 2b had hard-deleted on the server, contrary to §4; fixed.
  - Pull (`lib/sync/pull_service.dart`): activity summaries and goals by `(updated_at, id)` cursor, stored per account in `key_values`. Uploads still in progress elsewhere are skipped. A row with a queued local job is never overwritten. Tombstones remove the local copy, except when it has unsent changes: then it becomes `deleted_elsewhere` and Settings › Sync asks the user to keep it on the device or delete it.
  - Tracks of pulled rides download when the ride is opened (`ensureTrack`), and wait quietly when offline. The server keeps processed points but not per-point distance, so distance along the track is recomputed for charts; totals and best efforts stay as the recording device computed them.
  - Goals sync both ways (upsert / soft delete, last writer wins).
  - Best efforts are uploaded in `activity_statistics.best_efforts`.
  - Guest rides: after sign-in, Home offers "Add to my account" or "Keep on this device" (remembered per account). Nothing is uploaded without that answer.
  - Settings › Sync shows what is waiting, "Sync now", and Sync issues: failed jobs (Try again / Keep only on this device) and deleted-elsewhere conflicts.
  - Order: push first, then pull (`SyncCoordinator`). Triggers: sign-in, app resume, Sync now; finishing or importing a ride pushes right away.
  - Tested between two simulated devices against an in-memory server that applies the SQL rules (TEST_REPORT run 5). Not yet tested against a live Supabase project.
- **Phase 4:** saved routes sync like goals (`route` jobs: upsert, delete). Upload order: route row, points in chunks of 1,000 (duplicates ignored), then the row again with `point_count`. Pull fetches a new route's points before storing it and skips routes whose points aren't all there yet; the final write of the upload brings them back past the cursor. Deleting an account route keeps a hidden tombstone locally until the server confirms.
- **Phase 5:**
  - Activity photos are `photo` jobs (`upload`, `delete`). A photo's upload waits, without counting as a failure, until its ride is on the server; when the ride uploads in the same run, a second pass sends the photo straight away. Upload: the JPEG to `activity-photos/<user>/<ride>/<id>.jpg` (upsert, so a retry replaces it), then the row (`ON CONFLICT DO NOTHING`, and the server's 10-photo check ignores a retried row). Delete: the photo is hidden at once, then the row and the file are removed on the server, then locally. Deleting a ride lists the server's photo rows (including other devices' photos) and removes their files before the tombstone. Opening a synced ride lists its server photos: other devices' appear (shown through signed links), ones deleted elsewhere go; photos still waiting are never touched.
  - Guest rides attached to an account take their photos along (`local_only` → `pending`).
  - Likes, comments, follows, blocks and reports are **not** queued: they need a connection when sent. Likes are shown at once and put back if the server refuses; the message says to try again when connected.
  - Privacy zones and the start/end setting: after the server hides the user's shared lines, `SharedRoutesRebuilder` calls `rebuild_my_shared_routes` until nothing is left. It runs after a zone change, after a trimming change, after sign-in, and when Privacy zones opens, so an interrupted redraw resumes.
