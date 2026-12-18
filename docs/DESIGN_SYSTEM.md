# GOTI Design System & Screen Map

The supplied Strava screenshots set the level of quality: a dark canvas, huge tabular numerals, restrained orange, dense but calm statistics. GOTI borrows that *quality*, not the branding. The logo, iconography, names, copy and layouts are original. In particular there is no chevron mark, no "kudos" wording, and no reuse of Strava's screen compositions or illustrations.

## 1. Tokens (`lib/core/design/tokens.dart`)

### Colour

| Token | Hex | Use | Contrast on `bg` #101010 |
|---|---|---|---|
| `bg` | #101010 | App background | — |
| `bgRaised` | #191919 | Sidebar, bottom bar, sheets | — |
| `card` | #222222 | Cards, inputs | — |
| `divider` | #303030 | 1 px separators, card outlines | — |
| `textPrimary` | #FFFFFF | Values, titles | 19.0 : 1 |
| `textSecondary` | #A5A5A5 | Labels, captions | 7.7 : 1 ✔ AA (6.5 : 1 on `card`) |
| `accent` | #FC5A18 | Primary actions, active tab, live route | 6.0 : 1 ✔ AA |
| `onAccent` | #101010 | Text **on** orange buttons | 6.0 : 1 ✔ AA |
| `success` | #43C77A | Good GPS, goal met, improvements | 8.8 : 1 ✔ AA |
| `warning` | #F5B83D | Weak GPS, offline banner | 10.7 : 1 |
| `danger` | #FF5A5F | Destructive actions, errors | 6.2 : 1 |

The contrast decision: white on #FC5A18 is only 3.2 : 1, which fails WCAG AA for normal-size text. So button labels on orange use `onAccent` (near-black). White on orange is allowed only for icons and glyphs ≥ 24 px, such as the record button's stop square (non-text requirement 3 : 1 ✔).

Orange is used sparingly. On any screen it marks at most one primary action, the active navigation item and live data (route line, current-speed ring). Everything else is greyscale.

### Typography: Inter (bundled, SIL OFL 1.1), tabular figures on every number

| Style | Size / line | Weight | Use |
|---|---|---|---|
| `metricHero` | 96 / 96 | ExtraBold 800 | Recording screen speed |
| `metricLarge` | 56 / 60 | Bold 700 | Recording screen time and distance, PR value |
| `metric` | 22 / 28 | SemiBold 600 | Stat tiles ("58.83 km") |
| `headline` | 26 / 32 | Bold 700 | Screen titles on desktop, onboarding |
| `title` | 18 / 24 | SemiBold 600 | Card titles, activity names |
| `body` | 15 / 22 | Regular 400 | Paragraphs |
| `label` | 12 / 16 | Medium 500 | Stat labels ("Distance"), sentence case, secondary colour |
| `overline` | 11 / 14 | SemiBold 600, +0.8 letter-spacing, uppercase | Section markers ("THIS WEEK") |

Every numeric style sets `FontFeature.tabularFigures()`, so live values don't jitter as digits change.

### Spacing, shape, motion

- 4-pt grid: `xs 4 · sm 8 · md 12 · lg 16 · xl 24 · xxl 32 · xxxl 48`. Screen gutters: 16 (mobile), 24 (desktop).
- Radii: `sm 8` (chips, inputs), `md 14` (cards), `lg 20` (sheets, hero cards), `pill 999`.
- No drop shadows. Depth comes from the step from `bg` to `card` plus 1 px `divider` outlines on desktop.
- Motion: 150 ms (state), 250 ms (navigation, sheets), `Curves.easeOutCubic`. Reduced-motion settings (`MediaQuery.disableAnimations`) shorten these to 0 ms.

### Accessibility

- Minimum touch target 48 × 48 dp. The record button is 72 dp.
- Every icon-only control has a tooltip and semantics label.
- Text scales to 200% without clipping. Stat tiles wrap instead of truncating values.
- Colour is never the only signal. GPS status has a text label ("Good", "Weak", "Searching") as well as a colour.
- Desktop: full keyboard traversal, a visible focus ring (2 px accent outline), and shortcuts `Ctrl/Cmd+1…5` for the sidebar destinations.
- Checked automatically since Phase 6 (`test/quality/quality_sweep_test.dart`) on 26 screens: Android and iOS tap-target guidelines, labelled tap targets and text contrast; a 320 × 568 phone at 200 % text; tablet portrait 820 × 1180; the smallest desktop window 360 × 560; desktop 1280 × 800. Any overflow fails the test. The first run found avatars and banner buttons under 48 dp and five layouts that overflowed at 200 % text; all are fixed.

## 2. Components (`lib/core/design/widgets/`)

| Component | Purpose |
|---|---|
| `GotiCard` | Rounded `card` surface, optionally tappable. Does not merge its children into one screen-reader node (Phase 5), so buttons inside stay reachable |
| `StatTile` | Label + value + unit + optional delta (▲ / ▼, coloured) |
| `StatRow` | 2–4 `StatTile`s with equal widths, wrapping on narrow screens |
| `SectionHeader` | Overline title + optional trailing action |
| `PrimaryButton` / `SecondaryButton` | Filled orange / outlined, loading state, full-width option |
| `GotiTextField` | Labelled input with error text and password visibility toggle |
| `EmptyState` | Icon, title, explanation. No fake data, no dead buttons. Scrolls when the space is too short for it (large text, small windows) |
| `InlineBanner` | Offline / not-configured / guest-mode notices; optional action button (Phase 5: "Review", "Update now"; Phase 6: battery "Settings"), at least 48 dp tall |
| `GotiLogo` | Original wordmark: "GOTI" plus a forward-leaning speed bar (CustomPainter, no image assets) |

### App icon (Phase 6)

Three forward-leaning orange (#FC5A18) bars of rising length on #101010, echoing the wordmark's speed bar: movement without a bicycle cliché and nothing borrowed from other brands. Generated for every platform by `tool/make_icons.py` (drawn at 4× and downsampled), including an Android adaptive foreground with safe-zone padding and a monochrome layer for themed icons. Launch screens use the same mark centred on #101010, so there is no white flash on start.

## 3. Navigation map

### Mobile (< 840 px): bottom navigation with five destinations

```
Launch ─► [not onboarded] /onboarding  (Welcome → Privacy & offline → Units)
       ─► [no session & not guest] /auth/sign-in
                ├─ /auth/sign-up ─► /auth/verify (6-digit code)
                ├─ /auth/forgot-password ─► /auth/reset-password (code + new password)
                └─ "Use without an account" ─► guest mode
       ─► Shell
            ├─ Home        /home                 weekly snapshot, recent rides, records, goals
            │    └─ /activity/:id               activity summary (top level, opened from anywhere)
            ├─ Explore     /explore              (P4) map, route discovery, saved routes
            │    ├─ /explore/plan               (P4) route planner
            │    └─ /explore/route/:id          (P4)
            ├─ Record      /record               (P2) live recorder → /record/summary/:id
            ├─ Community   /community            (P5) feed of followed riders and yours
            │    ├─ /community/search           find riders, follow
            │    ├─ /community/notifications    inbox, approve/decline requests
            │    ├─ /post/:id                   activity page for others (top level)
            │    └─ /athlete/:id                profile (top level)
            │         └─ /athlete/:id/followers, /following
            └─ Profile     /profile              profile header, stats, shortcuts
                 ├─ /profile/edit               name, username, bio, city, photo
                 ├─ /profile/settings           units, default visibility, privacy, sync, account
                 │    ├─ /profile/settings/sync  sync issues
                 │    ├─ /profile/settings/privacy-zones   (P5) zones on a map
                 │    └─ /profile/settings/blocked         (P5) blocked people
                 ├─ /profile/activities         history: list + calendar + search, filters, sort
                 ├─ /profile/analytics          7D/30D/3M/6M/1Y/All with previous-period changes
                 ├─ /profile/records            best efforts, personal bests, achievements
                 ├─ /profile/goals              goals with progress and history
                 └─ /profile/data               export (zip/CSV/JSON), GPX import, delete account
```

### Desktop (≥ 840 px): left sidebar, main content, optional right panel (≥ 1200 px)

Sidebar entries are Dashboard · Explore · Record¹ · Community · Profile, followed by Settings at the bottom. They use the same routes as mobile, so deep links are identical across platforms. The right panel shows contextual stats, for example the weekly snapshot next to the activity list.

¹ On desktop, Record appears only when `PlatformCapabilities.canRecord` is true (see PLATFORMS.md).

### Phase 1 honesty rule

Destinations whose features belonged to later phases rendered a clearly labelled "Not built yet — arrives in Phase N" panel with no buttons that pretend to work. Since Phase 5 every destination is built and the panel has been removed. Community without an account (or in a build without a server) says so plainly and offers sign-in instead.

Phase 5 design notes:

- Feed cards show a route **sketch** drawn from the server's trimmed line (never recorded points), so cards stay cheap: no map tiles in a scrolling list. The activity page uses the real map.
- Visibility is always visible: a globe, group or lock icon on each card with "Visible to: …".
- Likes and comments are muted until used; a liked ride's thumb turns orange. Your own rides show the count but no like button.
- Follow buttons say what will happen: Follow (filled), Requested / Following (outlined, confirm before undoing).
- Unread notifications are tinted with the muted accent; follow requests show Approve and Decline under the text.
- Privacy zones are drawn as orange circles on the map; the redraw banner says how many rides still show no map.
- Ride photos show their upload state (on this device / waiting / uploaded) and a privacy note.

Phase 4 screens: `/explore` (map, your position, plan, saved routes; side panel on desktop), `/explore/plan` (tap-to-plan; panel below the map on phones, beside it on desktop), `/explore/routes`, `/route/:id` (top level, like `/activity/:id`). Straight segments are dashed so they can't pass for roads; start markers are green, end markers orange.

Phase 3 design notes:

- Decreases against the previous period are shown in grey, not red: riding less isn't a failure.
- Chart axes use round steps (1-2-2.5-5 × 10ⁿ). Every chart has a text alternative for screen readers.
- Calendar days show a dot whose size follows the day's distance, so busy days stand out without numbers.
- Imported rides carry a small "GPX" badge in lists.

## 4. Screen specifications (Phase 1)

**Onboarding (3 pages).**

1. Wordmark and tagline "Track your movement. Discover your limits."
2. "Your rides stay on your device first": offline-first and privacy explanation. No location permission is requested here. Location is only asked for when the user first taps Start.
3. Units (km or mi), preselected from the device's region (US, GB, LR, MM → miles; everywhere else → kilometres).

**Sign in.** Email, password, "Forgot password?", "Create account", "Use without an account" (explains local-only). Errors appear inline, mapped from Supabase error codes.

**Home (empty).** The "This week" card shows 0 km, 0 rides, 0h 0m and 0 m. These are real values, computed by querying the local activities table. Below it an `EmptyState` reads "No rides yet. Your weekly snapshot, personal records and goals appear here after your first ride." In guest mode a banner explains that data stays on this device.

**Profile.** Avatar (initials fallback), display name, @username, city, bio. Shortcuts to Edit profile and Settings. A sync status line shows "Synced", "Offline — changes saved on this device", or "Guest mode".

**Settings.** Units; default activity visibility (Public / Followers / Only me); hide start and end of shared routes, with a distance slider of 0–1000 m; follow requests need approval; account actions (Sign out, Change password); About (Phase 6: version, licences, map attribution, privacy policy).
