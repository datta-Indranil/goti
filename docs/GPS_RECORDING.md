# GPS Recording Architecture

Phase 2 implements this design. It is written down in Phase 0 so that the Phase 1 database and navigation leave room for it. The guiding rules are:

- Store every observation before processing it.
- Process deterministically.
- Never fabricate a point.

## 1. Module layout (`lib/gps/`)

```
lib/gps/
├── domain/                      # pure Dart — no Flutter, no plugins   ✅ written (Phase 2a)
│   ├── geo.dart                 # haversine
│   ├── gps_config.dart          # every threshold, versioned
│   ├── location_sample.dart     # raw observation, pause/resume event, point status
│   ├── kalman.dart              # constant-velocity Kalman filter (local metres)
│   ├── track_processor.dart     # the whole pipeline + replay(); same code live and post-ride
│   └── recording_state.dart     # state machine
├── data/                                                               ⏳ Phase 2b
│   ├── location_source.dart          # interface
│   ├── geolocator_location_source.dart
│   └── sample_store.dart             # Drift: raw samples, events, processed points
└── application/                                                        ⏳ Phase 2b
    ├── recording_controller.dart     # Riverpod Notifier: start/pause/resume/finish/discard
    └── recovery_service.dart         # resumes or finalizes interrupted sessions at launch
```

The pipeline is one class (`TrackProcessor`) instead of the six small classes first sketched. Its stages share state (the segment, the Kalman filter, the speed buffer), and one class keeps the Dart port line-for-line comparable with the executable specification in `tool/gps_reference/reference.py`.

UI widgets only read live metrics and call controller methods. No distance, speed or filtering logic lives in a widget.

## 2. Pipeline

```
raw sample ─► valid? ─► paused? ─► stale? ─► newer than last? ─► accuracy ≤ 25 m? ─► jump?
  (stored     (NaN, ±90/±180,                (duplicates and                        (implied speed > 33 m/s
   first)      null island)                   out-of-order)                          and beyond both accuracy
                                                                                     circles; 3 consistent
                                                                                     "jumps" ⇒ re-anchor)
                                      │
                                      ▼
            Kalman smoothing ─► speed source ─► motion (median of 5, hysteresis, stop hold)
                                (Doppler; bridged       │
                                 3 s; else Kalman)      ▼
                                          distance = ∫ speed dt while moving
                                          (straight line between smoothed positions across gaps > 3 s)
                                                        │
                                          max speed (best full 5 s window) · elevation (20 s median,
                                          5 m hysteresis) · GPS quality counters
```

- **Raw first.** Each sample is written to `raw_location_samples` before it is processed. Writes are batched every 5 samples or 2 seconds, whichever comes first, in one transaction, and flushed on pause, on finish and when the app goes to the background. Raw rows are never updated or deleted while the activity exists.
- **Deterministic replay.** `replay(samples, events, config)` gives exactly what live processing gave. Pause and resume events are anchored to sample sequence numbers (`beforeSeq`), not wall-clock time, which is what makes this exact. Crash recovery and post-ride processing are both replays. `GpsConfig.version` is stored with each activity.
- **Rejected ≠ deleted.** Every processed point has a status (`accepted`, `rejected_accuracy`, `rejected_jump`, `rejected_duplicate`, `rejected_invalid`, `rejected_stale`, `paused`). The GPS quality report counts each one.

### Why speed integration instead of summing point-to-point distances

Summing distances between raw fixes was tried first and over-counted by 2–10%. Position noise adds a little sideways zig-zag to every step, and that only ever lengthens the path. Kalman smoothing reduced the over-count but bent curves outward (+5–8% on winding roads with low process noise). Integrating the phone's Doppler speed avoids both problems. It is not inflated by position jitter and it is not affected by smoothing, and it stayed within ±1% in every clean scenario. Positions still matter for jump detection, gaps and the drawn route. See [GPS_VALIDATION.md](GPS_VALIDATION.md).

## 3. Default thresholds (`GpsConfig`, all configurable)

| Setting | Default | Why |
|---|---|---|
| `maxHorizontalAccuracyM` | 25 m | Outdoors, typical phone GNSS accuracy is 3–10 m |
| `unknownAccuracyM` | 10 m | Assumed when the platform reports none |
| `maxSampleAgeMs` | 10 s | Rejects cached fixes delivered late |
| `maxPlausibleSpeedMps` | 33 m/s (≈119 km/h) | Faster than a fast descent. Higher implied speeds are teleports |
| `jumpResetCount` | 3 | Three mutually consistent fixes that all disagree with the last accepted one mean the *anchor* was wrong (a stale first fix). The segment restarts there |
| `kalmanAccelSigmaMps2` | 1.0 | Smoothing for the drawn route and the no-Doppler fallback |
| `maxIntegrationGapMs` | 3 s | Longer gaps (tunnels) use the straight line between smoothed positions |
| `deviceSpeedHoldMs` | 3 s | A missing Doppler reading is bridged with the previous one |
| `motionMedianSamples` | 5 | Isolated noisy speed readings while standing don't start the clock |
| `displacementWindowMs` | 10 s | Without Doppler: motion = smoothed displacement over 10 s minus fix accuracy |
| `movingSpeedMps` / `stoppedSpeedMps` | 0.8 / 0.5 m/s | Hysteresis |
| `stopHoldMs` | 5 s | Speed must stay low for 5 s to count as a stop. That 5 s is then removed from moving time and distance |
| `speedWindowMs` | 5 s | Max speed is the best *full* 5 s average with accuracy ≤ 15 m, so single-sample spikes can't become records |
| `elevationWindowMs` / `elevationThresholdM` | 20 s / 5 m | Median smoothing plus hysteresis (tuned; see validation) |
| `gapInterruptionMs` | 30 s | A gap longer than this counts as an interruption in the quality report |

## 4. Metric definitions

- **Distance.** While moving, the trapezoid integral of speed between consecutive accepted fixes in the same segment. Across gaps longer than 3 s it is the straight line between smoothed positions. A pause starts a new segment, and nothing is counted across it.
- **Elapsed time.** `end_time − start_time` (wall clock), including pauses.
- **Moving time.** The sum of intervals ending at a fix classified as moving, minus confirmed stop-hold periods.
- **Average speed** = distance ÷ moving time. **Max speed** = the best full 5 s window, as above.
- **Elevation gain and loss.** Altitudes with vertical accuracy ≤ 20 m, smoothed by a trailing 20 s median, counted with 5 m hysteresis. They are labelled "estimate": GPS altitude only, with no barometer. A digital elevation model correction is a Phase 4 candidate.
- **Calories.** Shown only as an estimate, with the formula documented. Hidden if body weight is unknown.

## 5. Recording state machine

```
idle ──start()──► acquiring ──first fix within readyAccuracy──► recording
                     │ (user may start anyway; quality flagged)      │  ▲
                     ▼                                         pause()  resume()
                 recording                                           ▼  │
                                                                    paused
recording/paused ──finish()──► finishing ──► finished (summary)
recording/paused ──discard() + confirm──► discarded (rows deleted in one transaction)
any ──process killed──► (on next launch) RecoveryService offers Resume / Finish / Discard
```

START runs these checks in order: permission → location service enabled → (Android 13+) notification permission → create the activity row with a UUIDv7 ID and status `recording` → open the stream → live metrics → map polyline.

## 6. Background recording

| Platform | Mechanism | Known limits (documented to users) |
|---|---|---|
| Android | geolocator `ForegroundNotificationConfig` → foreground service of type `location`, started while the app is visible (Android 12+ forbids starting it from the background). Permissions: `ACCESS_FINE_LOCATION`, `FOREGROUND_SERVICE`, `FOREGROUND_SERVICE_LOCATION`, `POST_NOTIFICATIONS`. No `ACCESS_BACKGROUND_LOCATION` is needed, because recording always starts in the foreground | Aggressive OEM battery managers (some Xiaomi, Oppo, Vivo, Samsung builds) may still kill the process. GOTI links to the system battery settings and explains why, rather than requesting the restricted exemption directly. Swiping the app away from Recents can end the Dart isolate and so the recording. Samples written so far survive, and recovery offers resume |
| iOS | `UIBackgroundModes: location`; `AppleSettings(activityType: fitness, allowBackgroundLocationUpdates: true, pauseLocationUpdatesAutomatically: false, showBackgroundLocationIndicator: true)`. "While Using" authorization is enough because recording starts in the foreground | If the user force-quits the app, iOS stops location delivery and does not relaunch it. Low Power Mode can lower the update rate |
| macOS / Windows | Foreground only. Recording is enabled only when a fix with accuracy ≤ 25 m is observed | Most desktops locate by Wi-Fi (50–1000 m). Recording stays disabled and the reason is shown |

**Decision gate after Phase 2 field tests:** if the Android swipe-away or Doze results are not good enough, add a native Kotlin `LocationRecorderService` (Fused Location Provider) that writes samples to its own SQLite journal independently of the Dart isolate. Dart imports the journal on resume. The interface (`LocationSource`) already allows this.

## 7. GPS quality reporting

Each activity stores the following in `activity_statistics`:

- accepted and rejected counts, plus a per-reason breakdown
- accuracy p50 and p95
- interruptions and the longest gap

During recording the status pill shows **Searching**, **Weak** (accuracy > 15 m or no fix for 10 s), or **Good**.

## 8. Tests (Phase 2 acceptance)

Written now (Phase 2a), run with `flutter test test/gps`:

- `geo_test`: haversine.
- `track_processor_test`: validation, jumps and re-anchoring, pause, stop hold, stationary drift, elevation, live = replay.
- `recording_state_test`: the state machine.
- `golden_test`: 9 fixtures replayed point by point against the reference implementation.


Unit tests:

- haversine against known geodesic distances
- speed windowing
- moving time with stops
- pause and resume segments
- accuracy filter
- invalid coordinates, (0,0) and NaN
- duplicate timestamps and out-of-order samples
- teleport jumps
- elevation hysteresis on noisy flat and real climb fixtures
- deterministic replay, where live and post-ride results must be identical

Device tests: screen locked, backgrounded, GPS toggled off mid-ride, airplane mode, permission revoked mid-ride.
