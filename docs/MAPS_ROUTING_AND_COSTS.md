# Maps, Routing, Free Tiers & Cost Control

Free-tier figures were checked on 2026-12-11. They change, so re-check them before launch and keep this table current. Nothing here promises that GOTI will be free at unlimited scale.

## 1. Map tiles (configurable: `TILE_STYLE_URL`)

| Provider | Cost | Key | Notes | Use |
|---|---|---|---|---|
| **OpenFreeMap** (`https://tiles.openfreemap.org/styles/liberty`) | Free public instance with no published request caps, no key, no cookies | none | Provided as-is with no SLA. MIT-licensed and self-hostable (planet ≈ 80–90 GB) | **Default for development and beta** |
| Self-hosted OpenFreeMap / Protomaps PMTiles | Server or object storage only | none | Full control. A Bangladesh-only extract is small | **Production target** once usage grows |
| MapTiler / Stadia Maps | Free tiers with monthly caps, then paid | yes | Good styles, outdoor/cycling layers | Optional fallback |
| tile.openstreetmap.org | Volunteer-run | — | Its usage policy forbids heavy app usage | **Not used** |

Attribution: every map shows "© OpenStreetMap contributors" (ODbL), plus the provider's credit from the style JSON. Attribution is never hidden, and the attribution button stays visible on all layouts.

## 2. Routing engine (configurable: `ROUTING_PROVIDER`, `ROUTING_BASE_URL`)

| Engine | Licence | Cycling quality | Elevation-aware | Ops cost | Verdict |
|---|---|---|---|---|---|
| OSRM | BSD-2 | Good with a bike profile, but a fixed profile per prepared graph | No | Very low CPU per query. Re-processing is needed to change the profile | Fast, but too rigid for "avoid main roads" options |
| GraphHopper (open-source core) | Apache-2.0 | Very good (bike, racing bike, MTB; custom models) | Yes (SRTM) | Moderate RAM; Bangladesh fits easily | **Strong candidate** |
| Valhalla | MIT | Very good. `bicycle` costing with `bicycle_type`, `use_roads`, `use_hills` per request | Yes (elevation tiles) | Low RAM with tiled graph | **Recommended self-host target.** Per-request costing suits the "Avoid hills / avoid main roads" toggles |
| openrouteservice public API | API: free plan | Good (`cycling-regular`, `cycling-road`, `cycling-mountain`, `cycling-electric`) | Yes | Free Standard plan: 2,000 directions/day and 40/min per key | **Phase 4 development default**, before self-hosting |

The routing client is an interface (`RoutingProvider.route(points, profile) → RouteResult{geometry, distance, ascent, descent, instructions}`). Phase 4 implements openrouteservice first, then Valhalla. Routing is never faked with straight lines. If the engine is unreachable, planning says so, and the user can still draw a manual "straight segment" route that is explicitly labelled as such.

## 3. Supabase free plan (checked 2026-12-11)

| Limit | Free | Pro ($25/mo base) |
|---|---|---|
| Database size | 500 MB per project | 8 GB, then $0.125/GB |
| File storage | 1 GB | 100 GB |
| Egress | 5 GB (+5 GB cached) | 250 GB, then $0.09/GB |
| Auth MAU | 50,000 | 100,000, then $0.00325/MAU |
| Edge Function invocations | 500K/month | 2M |
| Inactivity | **Paused after 1 week of inactivity**; max 2 active projects | Not paused |
| Backups | None automatic | Daily, 7-day retention |

### Capacity estimate for GPS data

One `activity_points` row is about 100 bytes with indexes. A 1-hour ride at 1 Hz is 3,600 rows, about 0.36 MB. **The 500 MB free database therefore holds roughly 1,300 ride-hours of full-resolution GPS.** That is plenty for development and a small beta, but not for a public launch.

Mitigations, in order:

1. Upload only `accepted` points plus a compact rejected-point summary.
2. Down-sample stored server tracks to at most one point per 2 s or 5 m while keeping the full track on the device.
3. Store finished tracks as compressed blobs (encoded polyline or FlatGeobuf) in Storage rather than as rows.
4. Move to Pro.

These are decided at the Phase 3 sync review using measured data.

## 4. Expected costs by stage (estimates)

| Stage | Users | Monthly cost |
|---|---|---|
| Development / closed beta | < 100 | $0. Supabase Free plus OpenFreeMap plus the openrouteservice free key. Risk: free project pause, mitigated by beta traffic or a scheduled ping |
| Public beta | 1k–5k | About $25–35. Supabase Pro plus a small VPS ($5–10) for self-hosted tiles and routing |
| Growth | 10k+ | $100+. Pro compute upgrade, egress, a dedicated routing node. Re-plan with measured numbers |

Store fees are separate: Apple Developer Program $99/yr and Google Play $25 one-off. They are needed for distribution, not for development.

## 5. Monitoring quotas

- Supabase dashboard usage alerts at 70% and 90% for database size, egress and MAU.
- Clients send no analytics in the core recorder. Server-side counters (rows per day, storage growth) come from a weekly SQL report (Phase 3).
- No paid AI APIs or premium third-party services in the recording path, by rule.

## 6. Backups

- Free plan: no automatic backups. Run a weekly `supabase db dump` (schema plus data) to an encrypted off-site location (GitHub Actions with encrypted artifact or object storage). This must be in place before any real users.
- Pro plan: daily backups. Point-in-time recovery is an optional add-on.
- Devices hold the authoritative copy of their own recordings, which limits blast radius but is not a backup strategy for social data.
