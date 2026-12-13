"""Synthetic rides with known ground truth, used to validate and tune GpsConfig.

Noise model: GPS position error is temporally correlated, so each axis follows an AR(1)
process (sigma metres, correlation rho per second). Reported accuracy approximates a
68 % radius. Altitude noise is AR(1) with strong correlation, as on real phones.
"""
from __future__ import annotations

import math
import random
from dataclasses import dataclass

from reference import EARTH_RADIUS_M, Event, Sample, haversine_m

START_LAT, START_LON = 23.7808, 90.4135  # Dhaka
T0 = 1_765_000_000_000  # epoch ms


@dataclass
class Truth:
    distance_m: float
    moving_ms: int
    gain_m: float
    elapsed_ms: int


def offset(lat: float, lon: float, north_m: float, east_m: float) -> tuple[float, float]:
    dlat = north_m / EARTH_RADIUS_M * 180 / math.pi
    dlon = east_m / (EARTH_RADIUS_M * math.cos(lat * math.pi / 180)) * 180 / math.pi
    return lat + dlat, lon + dlon


class Ar1:
    def __init__(self, rng: random.Random, sigma: float, rho: float):
        self.rng, self.sigma, self.rho = rng, sigma, rho
        self.v = rng.gauss(0, sigma)

    def step(self) -> float:
        self.v = self.rho * self.v + math.sqrt(1 - self.rho ** 2) * self.rng.gauss(0, self.sigma)
        return self.v


def build_track(plan, alt0=10.0):
    """plan: list of ('ride', bearing_deg, seconds, speed_mps, grade) | ('stop', seconds)
    Returns per-second true states: (t_s, lat, lon, alt, speed, moving)."""
    lat, lon, alt = START_LAT, START_LON, alt0
    states = [(0, lat, lon, alt, 0.0, False)]
    t = 0
    for step in plan:
        if step[0] == "stop":
            for _ in range(step[1]):
                t += 1
                states.append((t, lat, lon, alt, 0.0, False))
        elif step[0] == "curve":
            # ('curve', start_bearing_deg, seconds, speed_mps, turn_deg_per_s), sub-stepped
            # so the true path really is curved.
            _, bearing, seconds, speed, rate = step
            for _ in range(seconds):
                t += 1
                for _ in range(10):
                    b = bearing * math.pi / 180
                    lat, lon = offset(lat, lon, speed * 0.1 * math.cos(b), speed * 0.1 * math.sin(b))
                    bearing += rate * 0.1
                states.append((t, lat, lon, alt, speed, True))
        else:
            _, bearing, seconds, speed, grade = step
            b = bearing * math.pi / 180
            for _ in range(seconds):
                t += 1
                lat, lon = offset(lat, lon, speed * math.cos(b), speed * math.sin(b))
                alt += speed * grade
                states.append((t, lat, lon, alt, speed, True))
    return states


def truth_of(states, path_m=None) -> Truth:
    dist = path_m if path_m is not None else sum(
        haversine_m(a[1], a[2], b[1], b[2]) for a, b in zip(states, states[1:]))
    moving = sum(1000 for s in states[1:] if s[5])
    gain = sum(max(0.0, b[3] - a[3]) for a, b in zip(states, states[1:]))
    return Truth(dist, moving, gain, (len(states) - 1) * 1000)


def sample_track(states, seed: int, sigma=3.0, rho=0.9, alt_sigma=3.0, device_speed=True,
                 every_s=1, drop=None, speed_sigma=0.25, speed_scale=1.0, speed_dropout=0.0,
                 zero_below=0.0):
    rng = random.Random(seed)
    en, ee, ea = Ar1(rng, sigma, rho), Ar1(rng, sigma, rho), Ar1(rng, alt_sigma, 0.98)
    samples = []
    seq = 0
    for (t, lat, lon, alt, speed, _) in states:
        n, e, a = en.step(), ee.step(), ea.step()
        if t % every_s or (drop and drop(t)):
            continue
        nlat, nlon = offset(lat, lon, n, e)
        hacc = round(max(3.0, sigma * 1.5 + rng.gauss(0, 0.8)), 1)
        spd = None
        if device_speed and rng.random() >= speed_dropout:
            spd = max(0.0, speed * speed_scale + rng.gauss(0, speed_sigma))
            if spd < zero_below:
                spd = 0.0
        samples.append(Sample(seq=seq, t=T0 + t * 1000, lat=nlat, lon=nlon, alt=alt + a,
                              hacc=hacc, vacc=6.0, speed=spd,
                              speed_acc=(speed_sigma * 2 if spd is not None else None),
                              received_at=T0 + t * 1000 + 200))
        seq += 1
    return samples


def resequence(samples):
    return [Sample(**{**s.__dict__, "seq": i}) for i, s in enumerate(samples)]


# --------------------------------------------------------------------------- scenarios
def straight(seed=1):
    states = build_track([("ride", 35, 1800, 6.0, 0.0)])
    return sample_track(states, seed), [], truth_of(states)


def straight_no_device_speed(seed=2):
    states = build_track([("ride", 35, 1800, 6.0, 0.0)])
    return sample_track(states, seed, device_speed=False), [], truth_of(states)


def city(seed=3):
    plan = []
    rng = random.Random(seed)
    bearing = 0.0
    for _ in range(14):
        plan.append(("ride", bearing, rng.randint(60, 240), rng.uniform(3.5, 7.0), 0.0))
        plan.append(("stop", rng.randint(20, 90)))
        bearing = (bearing + rng.choice([90, -90, 45, -45])) % 360
    states = build_track(plan)
    return sample_track(states, seed, sigma=4.0), [], truth_of(states)


def stationary(seed=4):
    states = build_track([("stop", 600)])
    return sample_track(states, seed, sigma=5.0), [], truth_of(states)


def slow_climb(seed=5):
    states = build_track([("ride", 120, 1200, 1.3, 0.06)])  # 1.56 km at 6 % grade
    return sample_track(states, seed), [], truth_of(states)


def hilly(seed=6):
    plan = [("ride", 10, 600, 4.0, 0.05), ("ride", 60, 400, 9.0, -0.04),
            ("ride", 100, 500, 5.0, 0.03), ("ride", 200, 400, 10.0, -0.05)]
    states = build_track(plan, alt0=20.0)
    return sample_track(states, seed), [], truth_of(states)


def spikes(seed=7):
    states = build_track([("ride", 300, 900, 6.0, 0.0)])
    samples = sample_track(states, seed)
    rng = random.Random(seed)
    out = []
    for s in samples:
        if s.seq % 97 == 50:  # an isolated 400 m teleport with a good claimed accuracy
            la, lo = offset(s.lat, s.lon, 400 * rng.choice([-1, 1]), 300)
            s = Sample(**{**s.__dict__, "lat": la, "lon": lo, "hacc": 5.0})
        out.append(s)
    return out, [], truth_of(states)


def bad_first_fix(seed=8):
    states = build_track([("ride", 45, 600, 6.0, 0.0)])
    samples = sample_track(states, seed)
    la, lo = offset(samples[0].lat, samples[0].lon, 2000, 0)  # cached fix 2 km away
    first = Sample(**{**samples[0].__dict__, "lat": la, "lon": lo, "hacc": 8.0})
    return [first] + samples[1:], [], truth_of(states)


def tunnel(seed=9):
    states = build_track([("ride", 80, 900, 7.0, 0.0)])
    samples = sample_track(states, seed, drop=lambda t: 300 <= t < 360)
    return resequence(samples), [], truth_of(states)


def poor_signal(seed=10):
    states = build_track([("ride", 200, 900, 6.0, 0.0)])
    samples = sample_track(states, seed, sigma=9.0)  # urban canyon: ~13 m reported
    return samples, [], truth_of(states)


def paused_walk(seed=11):
    # Ride 10 min, pause, walk the bike 200 m (must not count), resume, ride 10 min.
    plan = [("ride", 0, 600, 6.0, 0.0), ("ride", 90, 160, 1.25, 0.0), ("ride", 0, 600, 6.0, 0.0)]
    states = build_track(plan)
    samples = sample_track(states, seed)
    pause_seq = next(s.seq for s in samples if s.t >= T0 + 601_000)
    resume_seq = next(s.seq for s in samples if s.t >= T0 + 761_000)
    events = [Event("pause", T0 + 600_500, pause_seq), Event("resume", T0 + 760_500, resume_seq)]
    ridden = states[:601] + states[761:]
    true_dist = (sum(haversine_m(a[1], a[2], b[1], b[2]) for a, b in zip(states[:601], states[1:601])) +
                 sum(haversine_m(a[1], a[2], b[1], b[2]) for a, b in zip(states[761:], states[762:])))
    return samples, events, Truth(true_dist, 1_200_000, 0.0, (len(states) - 1) * 1000)


def winding(seed=12):
    # Riverside road: alternating bends of ~40-60 m radius at 6 m/s.
    plan = []
    rng = random.Random(seed)
    bearing = 0.0
    path = 0.0
    for _ in range(16):
        secs, rate = rng.randint(15, 40), rng.choice([-1, 1]) * rng.uniform(6, 9)
        plan.append(("curve", bearing, secs, 6.0, rate))
        bearing += secs * rate
        path += secs * 6.0
    states = build_track(plan)
    return sample_track(states, seed), [], truth_of(states, path)


def switchbacks(seed=13):
    # Hill road hairpins: 180-degree turns of ~15 m radius at 4 m/s, climbing.
    plan = []
    bearing = 0.0
    path = 0.0
    for i in range(10):
        plan.append(("ride", bearing, 60, 4.0, 0.06))
        path += 240
        rate = 15.0 if i % 2 == 0 else -15.0
        plan.append(("curve", bearing, 12, 4.0, rate))
        bearing += 12 * rate
        path += 48
    states = build_track(plan)
    return sample_track(states, seed), [], truth_of(states, path)


def with_rough_doppler(make):
    """Same ride, but Doppler speed is noisier (0.6 m/s), biased (+2 %), missing on 25 %
    of samples, and reported as 0 below 0.6 m/s, as some phones do."""
    def wrapped(seed=1):
        orig = globals()["sample_track"]
        def rough(states, seed, **kw):
            kw.update(speed_sigma=0.6, speed_scale=1.02, speed_dropout=0.25, zero_below=0.6)
            return orig(states, seed, **kw)
        globals()["sample_track"] = rough
        try:
            return make(seed)
        finally:
            globals()["sample_track"] = orig
    return wrapped


def without_doppler(make):
    """Same ride from a device that reports no Doppler speed (Kalman speed is used)."""
    def wrapped(seed=1):
        orig = globals()["sample_track"]
        def plain(states, seed, **kw):
            kw.update(device_speed=False)
            return orig(states, seed, **kw)
        globals()["sample_track"] = plain
        try:
            return make(seed)
        finally:
            globals()["sample_track"] = orig
    return wrapped


SCENARIOS = {
    "straight": straight,
    "straight_no_device_speed": straight_no_device_speed,
    "city_stop_start": city,
    "stationary": stationary,
    "slow_climb": slow_climb,
    "hilly": hilly,
    "spikes": spikes,
    "bad_first_fix": bad_first_fix,
    "tunnel_gap": tunnel,
    "poor_signal": poor_signal,
    "paused_walk": paused_walk,
    "winding": winding,
    "switchbacks": switchbacks,
    "rough_doppler_city": with_rough_doppler(city),
    "rough_doppler_slow_climb": with_rough_doppler(slow_climb),
    "rough_doppler_winding": with_rough_doppler(winding),
    "rough_doppler_stationary": with_rough_doppler(stationary),
    "no_doppler_city": without_doppler(city),
    "no_doppler_slow_climb": without_doppler(slow_climb),
    "no_doppler_winding": without_doppler(winding),
    "no_doppler_stationary": without_doppler(stationary),
}
