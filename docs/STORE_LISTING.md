# Store listing drafts

Drafts for Google Play, the App Store and the Microsoft Store, written from what this build does. Check every answer again against the store's current form and the build you submit; this is not legal advice.

## Name and texts

- **Name:** GOTI (গতি)
- **App Store subtitle** (≤ 30): `Cycling tracker, your data` (26)
- **Play short description** (≤ 80): `Record bike rides offline, track your progress and ride with friends. No ads.` (77)
- **App Store keywords** (≤ 100): `cycling,bike,ride,tracker,gps,route planner,offline,bicycle,training,stats,commute,maps` (87). Don't add other apps' names.
- **Category:** Health & Fitness (all stores).

**Full description:**

> GOTI records your bike rides and shows you how you're improving, without ads and without selling your data.
>
> RECORD
> • GPS recording that filters out bad fixes, with live speed, distance, time and climbing
> • Works offline; rides are saved on your phone first
> • Keeps recording with the screen off; if the app is closed mid-ride, what was recorded is kept and you can carry on
>
> UNDERSTAND YOUR RIDING
> • Ride summaries with speed and elevation charts
> • Weekly snapshot, analytics from 7 days to all time, with comparisons
> • Personal records (fastest 400 m, 1 km, 5 km, 10 km and more), goals and achievements
> • History with calendar, search and filters
>
> PLAN
> • Plan routes on the map using real cycling routing, with elevation and difficulty
> • Save routes, import and export GPX
>
> RIDE WITH OTHERS
> • Follow friends, see their rides, like and comment
> • Choose who sees each ride: only you, followers, or everyone
> • Your start and finish are hidden from others, and you can add privacy zones around home or work
>
> YOUR DATA
> • Use it without an account, or sign in to sync between devices
> • Export everything (GPX, CSV, JSON, photos) and delete your account in the app
>
> Map data © OpenStreetMap contributors.

## URLs the stores ask for

| What | Where it comes from |
|---|---|
| Privacy policy | host `assets/legal/privacy_policy.md` publicly (docs/PRIVACY_POLICY.md) |
| Account deletion (Google Play) | a web page that explains how to delete the account in the app and how to ask by email if the app isn't installed |
| Support | an email address or page (can be the same as `PRIVACY_CONTACT`) |

## Google Play: Data safety (draft)

Collection only happens when the user creates an account; without one, everything stays on the device. Data is encrypted in transit (HTTPS). Users can delete their data (in the app and via the deletion page).

| Data type | Collected | Purpose | Optional? |
|---|---|---|---|
| Location: precise | yes (recorded rides) | App functionality | yes (only with an account) |
| Personal info: name, email address, user IDs | yes | App functionality, account management | email required for an account |
| Photos | yes (ride photos, profile picture) | App functionality | yes |
| Health and fitness: fitness info | yes (distance, speed, elevation of rides) | App functionality | yes |
| App activity: other user-generated content | yes (comments, ride titles, bio) | App functionality | yes |

- **Shared with third parties:** none for advertising or analytics. Supabase (hosting) is a service provider. Showing rides to other users is something the user chooses per ride; check Play's current definition of "shared" when filling the form.
- **Not collected:** contacts, device or advertising IDs, app interactions/analytics, crash logs, financial or health records.

## Google Play: other declarations

- **Foreground service (location type):** used only while a ride is being recorded, started by the user's tap on Start, with a persistent notification. Needs a short video in Play Console.
- **Background location:** GOTI does **not** request `ACCESS_BACKGROUND_LOCATION`; recording continues through the foreground service.
- **Battery optimisation:** GOTI does not request `REQUEST_IGNORE_BATTERY_OPTIMIZATIONS`; it only opens the system settings list when the user taps "Settings".
- **Content rating:** users can interact (comments) and share content they create; no real-time location sharing with other users (only maps of past rides with start/finish and privacy zones removed).
- **Target audience:** 13+; not designed for children.
- **Ads:** none.

## App Store: App Privacy (draft)

Matches the privacy manifest written by `tool/configure_platforms.py` (`ios/Runner/PrivacyInfo.xcprivacy`).

| Data | Linked to the user | Used for tracking | Purpose |
|---|---|---|---|
| Precise location | yes | no | App functionality |
| Fitness | yes | no | App functionality |
| Photos or videos | yes | no | App functionality |
| Email address | yes | no | App functionality |
| Name | yes | no | App functionality |
| User ID | yes | no | App functionality |
| Other user content | yes | no | App functionality |

- **Tracking:** none (no App Tracking Transparency prompt needed).
- **Background location (App Review notes):** "GOTI records bike rides. When the user starts a recording, location updates continue with the screen locked until they stop it; the blue location indicator is shown. GOTI asks only for When-In-Use permission."
- **Account deletion:** in the app (Profile › Your data › Delete account).
- **Export compliance:** only the operating system's HTTPS (`ITSAppUsesNonExemptEncryption = false`).
- **Sign-in for review:** create a review account on the production project and give its email and password in App Review notes.

## Microsoft Store

Same texts; category Health & Fitness. Recording is hidden on computers without a precise location source, so describe the desktop app as "history, analytics, route planning and community; record on your phone".

## Screenshots

Take them from release builds on real devices (store sizes: Play phone ≥ 1080 px wide; App Store 6.9" iPhone 1320 × 2868 and 13" iPad if offered). For drafts and layout checks, `GOTI_SCREENSHOTS=1 flutter test test/screenshots` renders 27 screens with sample data to `build/screenshots/`; those use a map stand-in and sample people, so don't upload them to a store.

Suggested set: Home, live recording, ride summary, analytics, personal records, route planner, community feed, privacy zones.

## Store graphics

`docs/store/play_icon_512.png` (Play icon) and `docs/store/play_feature_graphic_1024x500.png`, generated by `tool/make_icons.py`. The App Store icon comes from the iOS asset catalog (1024 px, no transparency).
