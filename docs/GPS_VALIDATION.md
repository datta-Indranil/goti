# GPS Algorithm Validation (simulation)

Run on 2026-12-13 with `python3 tool/gps_reference/evaluate.py`. These results come from synthetic rides with known ground truth, not field data. They show the algorithm behaves sensibly under controlled noise. They do **not** replace the Phase 2 field tests on real phones.

## Method

- **Rides.** Generated at 1 Hz near Dhaka. They include straight roads, city stop-and-go with 45° and 90° turns, winding roads (bends of ~40–60 m radius), hairpin switchbacks, slow 6% climbs at 1.3 m/s, hills, a 60 s tunnel, a pause with walking, isolated 400 m teleports, a stale first fix 2 km away, poor signal (σ = 9 m) and standing still.
- **Position noise.** AR(1) per axis (σ = 3 m by default, correlation 0.9 per second), because real GPS error is correlated in time. Reported accuracy is about 1.5 σ.
- **Doppler speed.** Normally the true speed plus noise (σ 0.25 m/s). The **rough Doppler** variants make it noisier (σ 0.6), biased (+2%), missing on 25% of samples, and zeroed below 0.6 m/s. The **no Doppler** variants remove it entirely, as on desktops.
- **Altitude noise.** AR(1), σ = 3 m, correlation 0.98.
- **Seeds.** Each scenario runs with 8 seeds. The table shows the mean and the worst seed.

## Results (defaults in `GpsConfig` v1)

| Scenario | Distance error (mean) | Worst | Moving time Δ | Gain Δ |
|---|---|---|---|---|
| straight | −0.05% | −0.23% | 0 s | +18.7 m (10.8 km flat) |
| city stop-and-go | −0.92% | −1.01% | +2.9 s | +37 m (flat) |
| standing still (10 min) | 0.00 m | 0.00 m | 0 s | +7.6 m |
| slow climb 1.3 m/s | −0.07% | −1.03% | −0.8 s | −2.5 m of 94 m |
| hilly | −0.03% | −0.20% | 0 s | −10.5 m of 195 m |
| winding road | −0.07% | −0.36% | 0 s | — |
| hairpins | −0.15% | −0.35% | 0 s | −1.2 m of 144 m |
| teleport spikes | +0.02% | +0.17% | 0 s | — |
| stale first fix | −0.39% | −0.75% | −3 s | — |
| 60 s tunnel | −0.09% | −0.24% | 0 s | — |
| poor signal (σ 9 m) | −0.20% | −0.35% | 0 s | — |
| pause + walk | −0.03% | −0.27% | −1 s | — |
| **rough Doppler**: city | +1.35% | +2.02% | +44 s | — |
| rough Doppler: slow climb | −0.95% | −6.76% | −11 s | — |
| rough Doppler: winding | +1.98% | +2.63% | 0 s | — |
| rough Doppler: standing still | 16.6 m | 26.4 m | +28 s | — |
| **no Doppler**: city | +0.73% | +1.28% | +99 s | — |
| no Doppler: slow climb | +0.82% | +4.53% | −115 s | — |
| no Doppler: winding | +0.13% | −1.15% | −2 s | — |
| no Doppler: standing still | 29.7 m | 72.3 m | +24 s | — |

## Approaches rejected along the way

| Approach | Problem found |
|---|---|
| Sum of raw point-to-point distances, accuracy-scaled minimum step | +2.2% straight, +8% city, +14% slow climb, **551 m** of phantom distance in 10 min standing still |
| Kalman-smoothed positions | Phantom distance gone, but +1–6% overall. Low process noise **bends curves outward** (+7.7% on a noise-free winding road), and high process noise lets jitter through |
| Kalman + minimum step | Best balance among position-only methods (≈ +0.8% straight, +1.6% winding, +4–6% slow/poor signal), still a consistent over-count |
| **Doppler speed integration + median motion detection** (chosen) | Within ±1% in every clean scenario. Graceful under rough or missing Doppler |

## Known weaknesses

- **Without Doppler speed** (mainly desktops), stops are detected late (≈ +7 s moving per stop) and slow riding can be under-detected. Desktop recording is gated anyway (PLATFORMS.md).
- **Elevation is GPS-only.** On flat rides it over-counts by roughly 2–4 m per km at the simulated noise level. Real phones are often noisier vertically. A DEM correction is the planned remedy (Phase 4).
- **Motion detection lag.** Starting again after a stop needs about 2 s to confirm (median of 5), which costs roughly 10 m per restart.
- **Simulation bias.** The rides are synthetic. Real multipath, Doppler quirks and OEM location filtering will differ, so the Phase 2 acceptance requires field tests against measured courses.
