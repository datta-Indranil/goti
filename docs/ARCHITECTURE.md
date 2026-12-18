# GOTI — Technical Architecture

Status: Phase 0 deliverable, written 2026-12-11. Treat this as the contract the code follows. When code and this document disagree, fix one of them in the same change.

## 1. Product architecture

GOTI is a single Flutter codebase shipped to Android, iOS, Windows and macOS. Each device has its own SQLite database, which the app reads and writes directly. Supabase is a sync and social backend. It is never required to record or review a ride.

```
GOTI application (one Flutter codebase)
 |
 |-- Presentation ............ screens, widgets, design system (lib/features/*/presentation, lib/core/design)
 |-- Application ............. Riverpod controllers / use cases (lib/features/*/application)
 |-- Domain .................. pure Dart models + rules, no Flutter imports (lib/features/*/domain, lib/gps/*)
 |-- Data .................... repositories: Drift (local) and Supabase (remote) (lib/features/*/data)
 |-- Platform services ....... location, secure storage, connectivity, file pickers (lib/core/platform)
 |
 |-- GPS Recording Engine .... lib/gps/ — pure Dart pipeline + platform location adapter   (Phase 2)
 |-- Local SQLite (Drift) .... lib/core/database/ — the device's source of truth
 |-- Map & Routing layer ..... lib/features/explore/ — MapLibre + configurable tile/routing providers (Phase 4)
 |-- Analytics engine ........ lib/features/analytics/ — pure Dart aggregations over local data (Phase 3)
 |
 '-- Synchronization service . lib/sync/ — outbox queue, retries, idempotent upserts         (Phase 2–3)
            |
            v
     Supabase backend
       PostgreSQL 15+ ── PostGIS (spatial columns, privacy-zone trimming)
       Auth (email + password, OTP codes)  ── Storage (avatars, activity photos)
       Row Level Security on every table   ── Edge Functions only where a service key is unavoidable
```

### Dependency rule

Dependencies point inward: `presentation → application → domain ← data`. Domain code (`lib/gps`, `*/domain`) imports nothing from Flutter, Drift or Supabase, so it can run in plain `dart test` and in a background isolate. Repositories implement interfaces declared next to the domain models. Platform specifics hide behind small interfaces (`LocationSource`, `SessionStore`), so tests can swap in fakes.

### Why not more layers

There are no separate "use case" classes for one-line repository calls. A Riverpod `Notifier` is the application layer. A dedicated use case class is warranted only when logic spans several repositories, for example finishing a ride: process the samples, save the activity, then enqueue the sync job.

## 2. Runtime modes

| Mode | When | What works |
|---|---|---|
| Signed in, online | Normal | Everything; sync runs in the background |
| Signed in, offline | No network | Record, review, history, analytics, settings. Changes queue for sync. The session is kept even if a token refresh fails because of the network |
| Guest (local only) | User picks "Use without an account" | Everything that is local. Nothing leaves the device. Signing in later offers to attach local activities to the account |
| Not configured | Build has no Supabase URL/key | Guest mode only, with a banner explaining why. This lets contributors run the app without a backend |

## 3. State management and navigation

- **Riverpod 3.** Plain `Provider`, `NotifierProvider`, `AsyncNotifierProvider` and `StreamProvider`, with no code generation for providers. This keeps `build_runner` limited to Drift and Freezed.
- **GoRouter.** One router owned by a provider. `redirect` implements the onboarding and auth gates. `refreshListenable` listens to auth and settings changes. A `StatefulShellRoute.indexedStack` holds the five primary destinations, so each tab keeps its own stack.
- **Adaptive shell.** Below 840 logical px wide the shell is a bottom `NavigationBar`. At 840 px and above it is a left sidebar, a main area and an optional right-hand context panel at 1200 px and above. The mobile layout is never stretched across a desktop window.

## 4. Error handling

- Repositories throw typed `AppFailure`s (`NetworkFailure`, `AuthFailure(code)`, `ValidationFailure`, `StorageFailure`, `NotConfiguredFailure`).
- `AsyncValue` carries failures to the UI. Screens map them to short human messages through `failureMessage()`, never raw exception text.
- Nothing swallows errors silently. Errors that are unexpected and not user-facing are logged via `package:logging`. A crash reporter is a later decision (see KNOWN_LIMITATIONS).

## 5. Configuration and secrets

- Build-time configuration uses `--dart-define-from-file=env/<flavor>.json`. The template is `env/env.example.json`. Real env files are git-ignored.
- Only the Supabase **publishable** (anon) key ever ships in the client. `AppConfig` refuses to start with a key that looks like a secret or service-role key, and supabase_flutter 2.18 performs the same check. Service-role keys live only in Supabase Edge Function secrets.
- Tile and routing provider URLs are configuration values, not constants (see MAPS_ROUTING_AND_COSTS.md).

## 6. Project folder structure

```
goti/
├── lib/
│   ├── main.dart                  # entry point → bootstrap()
│   ├── bootstrap.dart             # config, Supabase init, DB open, licences, ProviderScope
│   ├── app.dart                   # MaterialApp.router + theme + localization
│   ├── core/
│   │   ├── app_info.dart          # name and version shown in About (kept equal to pubspec by a test)
│   │   ├── licenses.dart          # Inter OFL and OpenStreetMap ODbL in the licence page
│   │   ├── config/                # AppConfig (dart-define), provider config
│   │   ├── database/              # Drift database, tables, DAOs
│   │   ├── design/                # tokens, theme, reusable widgets
│   │   ├── errors/                # AppFailure + messages
│   │   ├── platform/              # secure session storage, platform capability checks
│   │   ├── router/                # GoRouter, routes, adaptive shell
│   │   └── units/                 # metric/imperial conversion + formatting
│   ├── analytics/                 # Phase 3 — pure Dart: periods, totals, best efforts,
│   │                              #   records, goals, achievements, chart series; repositories
│   ├── files/                     # Phase 3 — GPX read/write, CSV/JSON/zip export, save/share
│   ├── routing/                   # Phase 4 — engines, planner, saved routes (pure Dart + data)
│   ├── community/                 # Phase 5 — models, CommunityRemote (Supabase), controllers:
│   │                              #   feed, likes, comments, people, inbox, privacy zones + redraw
│   ├── photos/                    # Phase 5 — metadata-free re-encode, local store, picker
│   ├── features/
│   │   ├── onboarding/            # presentation + application
│   │   ├── auth/                  # data / application / presentation
│   │   ├── profile/               # domain / data / application / presentation
│   │   ├── settings/              # + sync status and sync issues (Phase 3), About and privacy policy (Phase 6)
│   │   ├── home/                  # dashboard: week, records, goals, recent rides
│   │   ├── record/                # Phase 2 — recording UI
│   │   ├── activities/            # ride summary, charts, best efforts, GPX export
│   │   ├── progress/              # Phase 3 — history, analytics, records, goals
│   │   ├── data/                  # Phase 3 — export, GPX import, account deletion
│   │   ├── explore/               # Phase 4 — map, planner, saved routes, offline maps
│   │   └── community/             # Phase 5 — feed, activity page, profiles, follow lists,
│   │                              #   notifications, search, report, privacy zones, blocked
│   ├── gps/                       # Phase 2 — pure Dart recording engine; Android battery check (Phase 6)
│   └── sync/                      # outbox push, pull from other devices, guest rides
├── test/                          # unit + widget tests (mirrors lib/), screenshot renders,
│                                  #   quality sweep (a11y, text size, layouts), performance budgets
├── drift_schemas/                 # on-device schema snapshots for upgrade tests
├── integration_test/              # on-device smoke test and frame-timing test (Phase 6)
├── test_driver/                   # driver that writes the frame-timing summary
├── supabase/
│   ├── migrations/                # ordered SQL migrations
│   ├── functions/                 # Edge Functions (Deno) + tests: delete-account, route
│   ├── tests/                     # SQL assertion tests (RLS, constraints) + local runner
│   └── config.toml                # Supabase CLI config (auth OTP settings)
├── env/env.example.json           # configuration template
├── tool/                          # platform configuration, icon generator, release config check,
│                                  #   GPS reference implementation
├── assets/fonts/                  # Inter (SIL OFL 1.1) and its licence text
├── assets/legal/                  # privacy policy shown in the app
├── .github/workflows/             # ci.yml (every push), release.yml (tags v*: release candidates)
├── CHANGELOG.md                   # release notes, copied into the draft GitHub release
└── docs/                          # architecture, specs, logs
```

## 7. Related documents

| Topic | Document |
|---|---|
| Versions, licences, rejected options | TECH_STACK.md |
| Database schema, ER diagram, RLS | DATABASE.md |
| Screen map, design system | DESIGN_SYSTEM.md |
| GPS engine | GPS_RECORDING.md |
| Offline-first sync | OFFLINE_SYNC.md |
| Platform capability matrix and setup | PLATFORMS.md |
| Maps, routing, free tiers, costs | MAPS_ROUTING_AND_COSTS.md |
| Security and privacy | SECURITY_PRIVACY.md |
| Phases and acceptance criteria | ROADMAP.md |
| What doesn't work yet / platform limits | KNOWN_LIMITATIONS.md |
| Feature-by-feature status against the brief | FEATURE_CHECKLIST.md |
| Server API (tables, functions, storage, Edge Functions) | API.md |
| Building and cutting a release; device checks | RELEASE.md, RELEASE_CHECKLIST.md |
| Store texts and data-safety answers | STORE_LISTING.md |
