"""Reference implementation of GOTI's GPS processing pipeline.

This file is the executable specification for lib/gps/domain/*.dart. The Dart port must
mirror it operation for operation; test/gps/golden_test.dart replays fixtures produced
from this code (tool/gps_reference/make_fixtures.py) and requires identical point
statuses and numerically equal summaries.

Pure Python 3.10+, standard library only. Deterministic: same input -> same output.
"""
from __future__ import annotations

import math
from dataclasses import dataclass, field, asdict
from typing import Optional

# Mean Earth radius (IUGG), metres.
EARTH_RADIUS_M = 6371008.8
DEG_TO_RAD = math.pi / 180


def haversine_m(lat1: float, lon1: float, lat2: float, lon2: float) -> float:
    p1 = lat1 * DEG_TO_RAD
    p2 = lat2 * DEG_TO_RAD
    dp = p2 - p1
    dl = (lon2 - lon1) * DEG_TO_RAD
    s1 = math.sin(dp / 2)
    s2 = math.sin(dl / 2)
    a = s1 * s1 + math.cos(p1) * math.cos(p2) * s2 * s2
    return 2 * EARTH_RADIUS_M * math.asin(min(1.0, math.sqrt(a)))


@dataclass(frozen=True)
class GpsConfig:
    version: int = 1
    max_horizontal_accuracy_m: float = 25.0
    unknown_accuracy_m: float = 10.0
    max_sample_age_ms: int = 10_000
    max_plausible_speed_mps: float = 33.0
    jump_reset_count: int = 3
    # Kalman smoothing (constant-velocity model, white acceleration noise).
    kalman_accel_sigma_mps2: float = 1.0
    accuracy_to_sigma: float = 1.5  # reported accuracy is ~68 % radius = 1.5 sigma/axis
    initial_velocity_sigma_mps: float = 5.0
    # While moving, distance is the integral of speed over short intervals (trapezoid).
    # Speed is the phone's Doppler speed when valid, otherwise the Kalman speed. Doppler
    # speed is not inflated by position jitter or bent by smoothing on curves. Longer
    # gaps (tunnels, signal loss) use the straight line between smoothed positions.
    max_integration_gap_ms: int = 3_000
    # Moving/stopped decisions use the median of the last N speed values, so isolated
    # noisy speed readings while standing still don't start the clock.
    motion_median_samples: int = 5
    # A missing Doppler reading is bridged with the last one for up to this long before
    # falling back to the (much noisier at low speed) Kalman speed.
    device_speed_hold_ms: int = 3_000
    # Without Doppler speed, motion is judged from how far the smoothed position moved
    # over this window, less the fix accuracy (so wander inside the error circle while
    # standing still does not count as riding).
    displacement_window_ms: int = 10_000
    moving_speed_mps: float = 0.8
    stopped_speed_mps: float = 0.5
    stop_hold_ms: int = 5_000
    max_device_speed_accuracy_mps: float = 2.0
    speed_window_ms: int = 5_000
    max_speed_horizontal_accuracy_m: float = 15.0
    max_vertical_accuracy_m: float = 20.0
    elevation_window_ms: int = 20_000
    elevation_threshold_m: float = 5.0
    gap_interruption_ms: int = 30_000


@dataclass(frozen=True)
class Sample:
    seq: int
    t: int  # epoch milliseconds (fix time)
    lat: float
    lon: float
    alt: Optional[float] = None
    hacc: Optional[float] = None
    vacc: Optional[float] = None
    speed: Optional[float] = None
    speed_acc: Optional[float] = None
    received_at: Optional[int] = None


@dataclass(frozen=True)
class Event:
    """Pause or resume, applied before processing the sample whose seq == before_seq."""
    kind: str  # 'pause' | 'resume'
    t: int
    before_seq: int


ACCEPTED = "accepted"
REJECTED_ACCURACY = "rejected_accuracy"
REJECTED_JUMP = "rejected_jump"
REJECTED_DUPLICATE = "rejected_duplicate"
REJECTED_INVALID = "rejected_invalid"
REJECTED_STALE = "rejected_stale"
PAUSED = "paused"
STATUSES = [ACCEPTED, REJECTED_ACCURACY, REJECTED_JUMP, REJECTED_DUPLICATE,
            REJECTED_INVALID, REJECTED_STALE, PAUSED]


@dataclass
class Point:
    seq: int
    t: int
    lat: float
    lon: float
    status: str
    segment: int
    distance_m: float  # cumulative distance after this point
    speed_mps: Optional[float]  # current speed estimate (accepted points only)
    moving: bool


@dataclass
class _Fix:
    t: int
    lat: float
    lon: float
    acc: float


def _median(values: list[float]) -> float:
    s = sorted(values)
    n = len(s)
    mid = n // 2
    if n % 2 == 1:
        return s[mid]
    return (s[mid - 1] + s[mid]) / 2


def _percentile(sorted_values: list[float], p: float) -> Optional[float]:
    n = len(sorted_values)
    if n == 0:
        return None
    k = math.ceil(p * n / 100) - 1
    k = min(max(k, 0), n - 1)
    return sorted_values[k]


def _clamp(v: float, lo: float, hi: float) -> float:
    return lo if v < lo else hi if v > hi else v


class Kalman2D:
    """Constant-velocity Kalman filter on a local east/north plane (metres).

    Both axes share the same covariance because they see the same dt and measurement
    variance, so one 2x2 covariance (p00, p01, p11) serves both state vectors."""

    def __init__(self, lat: float, lon: float, sigma: float, v_sigma: float):
        self.lat0 = lat
        self.lon0 = lon
        self.cos0 = math.cos(lat * DEG_TO_RAD)
        self.n = 0.0
        self.e = 0.0
        self.vn = 0.0
        self.ve = 0.0
        self.p00 = sigma * sigma
        self.p01 = 0.0
        self.p11 = v_sigma * v_sigma

    def _to_local(self, lat: float, lon: float) -> tuple[float, float]:
        n = (lat - self.lat0) * DEG_TO_RAD * EARTH_RADIUS_M
        e = (lon - self.lon0) * DEG_TO_RAD * EARTH_RADIUS_M * self.cos0
        return n, e

    def position(self) -> tuple[float, float]:
        lat = self.lat0 + self.n / (EARTH_RADIUS_M * DEG_TO_RAD)
        lon = self.lon0 + self.e / (EARTH_RADIUS_M * DEG_TO_RAD * self.cos0)
        return lat, lon

    def speed(self) -> float:
        return math.sqrt(self.vn * self.vn + self.ve * self.ve)

    def update(self, dt_s: float, lat: float, lon: float, sigma: float, q: float) -> None:
        # Predict.
        dt2 = dt_s * dt_s
        self.n += self.vn * dt_s
        self.e += self.ve * dt_s
        p00 = self.p00 + 2 * dt_s * self.p01 + dt2 * self.p11 + q * dt2 * dt2 / 4
        p01 = self.p01 + dt_s * self.p11 + q * dt2 * dt_s / 2
        p11 = self.p11 + q * dt2
        # Update with the position measurement (H = [1, 0]).
        r = sigma * sigma
        s = p00 + r
        k0 = p00 / s
        k1 = p01 / s
        zn, ze = self._to_local(lat, lon)
        yn = zn - self.n
        ye = ze - self.e
        self.n += k0 * yn
        self.e += k0 * ye
        self.vn += k1 * yn
        self.ve += k1 * ye
        self.p00 = (1 - k0) * p00
        self.p01 = (1 - k0) * p01
        self.p11 = p11 - k1 * p01


class TrackProcessor:
    def __init__(self, config: GpsConfig = GpsConfig()):
        self.c = config
        self.paused = False
        self.segment = 0
        self.last_t: Optional[int] = None
        self.seg_last: Optional[_Fix] = None  # last accepted fix in this segment
        self.kf: Optional[Kalman2D] = None
        self.counted_pos: Optional[tuple[float, float]] = None  # last smoothed position
        self.jump_candidates: list[_Fix] = []
        self.history: list[tuple[int, float]] = []  # (t, cumulative distance) this segment
        self.alt_window: list[tuple[int, float]] = []
        self.elev_ref: Optional[float] = None
        self.distance_m = 0.0
        self.moving_ms = 0
        self.moving = False
        self.below_since: Optional[int] = None
        # Moving time and distance credited while waiting out stop_hold_ms; removed
        # again if the rider really stopped.
        self.hold_ms = 0
        self.hold_m = 0.0
        self.prev_speed: Optional[float] = None
        self.speed_buf: list[float] = []
        self.last_device_speed: Optional[float] = None
        self.last_device_t = 0
        self.pos_hist: list[tuple[int, float, float]] = []  # smoothed (t, lat, lon)
        self.max_speed_mps = 0.0
        self.gain_m = 0.0
        self.loss_m = 0.0
        self.counts = {s: 0 for s in STATUSES}
        self.accuracies: list[float] = []
        self.interruptions = 0
        self.longest_gap_ms = 0
        self.points: list[Point] = []

    # -- events -----------------------------------------------------------------
    def pause(self) -> None:
        self.paused = True

    def resume(self) -> None:
        if not self.paused:
            return
        self.paused = False
        self._new_segment()

    def _new_segment(self) -> None:
        if self.seg_last is not None:
            self.segment += 1
        self.seg_last = None
        self.kf = None
        self.counted_pos = None
        self.jump_candidates = []
        self.history = []
        self.alt_window = []
        self.elev_ref = None
        self.moving = False
        self.below_since = None
        self.hold_ms = 0
        self.hold_m = 0.0
        self.prev_speed = None
        self.speed_buf = []
        self.last_device_speed = None
        self.last_device_t = 0
        self.pos_hist = []

    # -- samples ----------------------------------------------------------------
    def _reject(self, s: Sample, status: str) -> Point:
        self.counts[status] += 1
        p = Point(s.seq, s.t, s.lat, s.lon, status, self.segment, self.distance_m, None, False)
        self.points.append(p)
        return p

    def add(self, s: Sample) -> Point:
        c = self.c
        if not _valid(s):
            return self._reject(s, REJECTED_INVALID)
        if self.paused:
            return self._reject(s, PAUSED)
        if s.received_at is not None and s.received_at - s.t > c.max_sample_age_ms:
            return self._reject(s, REJECTED_STALE)
        if self.last_t is not None and s.t <= self.last_t:
            return self._reject(s, REJECTED_DUPLICATE)
        self.last_t = s.t

        acc = s.hacc if (s.hacc is not None and s.hacc > 0) else None
        if acc is not None and acc > c.max_horizontal_accuracy_m:
            return self._reject(s, REJECTED_ACCURACY)
        acc_eff = acc if acc is not None else c.unknown_accuracy_m
        fix = _Fix(s.t, s.lat, s.lon, acc_eff)

        prev = self.seg_last
        if prev is not None:
            dt_s = (s.t - prev.t) / 1000
            d = haversine_m(prev.lat, prev.lon, s.lat, s.lon)
            if d / dt_s > c.max_plausible_speed_mps and d > prev.acc + acc_eff:
                if self._jump_candidate_consistent(fix):
                    self.jump_candidates.append(fix)
                else:
                    self.jump_candidates = [fix]
                if len(self.jump_candidates) < c.jump_reset_count:
                    return self._reject(s, REJECTED_JUMP)
                # Several mutually consistent fixes disagree with the anchor: the
                # anchor was wrong. Restart the segment at this fix.
                self._new_segment()
                prev = None
        self.jump_candidates = []
        return self._accept(s, fix, prev)

    def _jump_candidate_consistent(self, fix: _Fix) -> bool:
        if not self.jump_candidates:
            return True
        last = self.jump_candidates[-1]
        dt_s = (fix.t - last.t) / 1000
        d = haversine_m(last.lat, last.lon, fix.lat, fix.lon)
        return d / dt_s <= self.c.max_plausible_speed_mps or d <= last.acc + fix.acc

    def _accept(self, s: Sample, fix: _Fix, prev: Optional[_Fix]) -> Point:
        c = self.c
        sigma = fix.acc / c.accuracy_to_sigma
        if prev is None:
            self.kf = Kalman2D(fix.lat, fix.lon, sigma, c.initial_velocity_sigma_mps)
            self.history = [(s.t, self.distance_m)]
        else:
            dt_ms = s.t - prev.t
            if dt_ms > c.gap_interruption_ms:
                self.interruptions += 1
            if dt_ms > self.longest_gap_ms:
                self.longest_gap_ms = dt_ms
            q = c.kalman_accel_sigma_mps2 * c.kalman_accel_sigma_mps2
            self.kf.update(dt_ms / 1000, fix.lat, fix.lon, sigma, q)
        position = self.kf.position()
        device_ok = (s.speed is not None and s.speed >= 0 and
                     (s.speed_acc is None or s.speed_acc <= c.max_device_speed_accuracy_mps))
        self.pos_hist.append((s.t, position[0], position[1]))
        cutoff = s.t - c.displacement_window_ms
        while len(self.pos_hist) >= 2 and self.pos_hist[1][0] <= cutoff:
            self.pos_hist.pop(0)

        if device_ok:
            current = s.speed
            self.last_device_speed = s.speed
            self.last_device_t = s.t
            motion_input = current
        elif (self.last_device_speed is not None and
              s.t - self.last_device_t <= c.device_speed_hold_ms):
            current = self.last_device_speed
            motion_input = current
        elif prev is not None:
            current = self.kf.speed()
            ref_t, ref_lat, ref_lon = self.pos_hist[0]
            span_s = (s.t - ref_t) / 1000
            moved = haversine_m(ref_lat, ref_lon, position[0], position[1]) - fix.acc
            motion_input = moved / span_s if moved > 0 and span_s > 0 else 0.0
        else:
            current = 0.0
            motion_input = 0.0
        self.speed_buf.append(motion_input)
        if len(self.speed_buf) > c.motion_median_samples:
            self.speed_buf.pop(0)
        motion_speed = _median(self.speed_buf)

        was_moving = self.moving
        if motion_speed >= c.moving_speed_mps:
            self.moving = True
            self.below_since = None
        elif motion_speed < c.stopped_speed_mps:
            if self.below_since is None:
                self.below_since = s.t
            if s.t - self.below_since >= c.stop_hold_ms:
                self.moving = False
        else:
            self.below_since = None
        if self.below_since is None:
            self.hold_ms = 0
            self.hold_m = 0.0

        if prev is not None and self.moving:
            dt_ms = s.t - prev.t
            if dt_ms <= c.max_integration_gap_ms:
                step_m = (self.prev_speed + current) / 2 * (dt_ms / 1000)
            else:
                step_m = haversine_m(self.counted_pos[0], self.counted_pos[1],
                                     position[0], position[1])
            self.moving_ms += dt_ms
            self.distance_m += step_m
            if self.below_since is not None:
                self.hold_ms += dt_ms
                self.hold_m += step_m
        elif was_moving and not self.moving:
            # Confirmed stop: take back what the hold period credited.
            self.moving_ms -= self.hold_ms
            self.distance_m -= self.hold_m
            self.hold_ms = 0
            self.hold_m = 0.0
        self.counted_pos = position
        self.prev_speed = current

        if prev is not None:
            self.history.append((s.t, self.distance_m))
            cutoff = s.t - c.speed_window_ms
            while len(self.history) >= 2 and self.history[1][0] <= cutoff:
                self.history.pop(0)
            ref_t, ref_d = self.history[0]
            if ref_t <= cutoff and fix.acc <= c.max_speed_horizontal_accuracy_m:
                windowed = (self.distance_m - ref_d) / ((s.t - ref_t) / 1000)
                if windowed > self.max_speed_mps:
                    self.max_speed_mps = windowed

        if s.alt is not None and math.isfinite(s.alt) and (
                s.vacc is None or s.vacc <= 0 or s.vacc <= c.max_vertical_accuracy_m):
            self.alt_window.append((s.t, s.alt))
            cutoff = s.t - c.elevation_window_ms
            while self.alt_window and self.alt_window[0][0] <= cutoff:
                self.alt_window.pop(0)
            smoothed = _median([alt for _, alt in self.alt_window])
            if self.elev_ref is None:
                self.elev_ref = smoothed
            elif smoothed - self.elev_ref >= c.elevation_threshold_m:
                self.gain_m += smoothed - self.elev_ref
                self.elev_ref = smoothed
            elif self.elev_ref - smoothed >= c.elevation_threshold_m:
                self.loss_m += self.elev_ref - smoothed
                self.elev_ref = smoothed

        if s.hacc is not None and s.hacc > 0:
            self.accuracies.append(s.hacc)
        self.counts[ACCEPTED] += 1
        self.seg_last = fix
        p = Point(s.seq, s.t, s.lat, s.lon, ACCEPTED, self.segment, self.distance_m,
                  current, self.moving)
        self.points.append(p)
        return p

    # -- results ----------------------------------------------------------------
    def summary(self, start_ms: int, end_ms: int) -> dict:
        acc_sorted = sorted(self.accuracies)
        rejected = sum(v for k, v in self.counts.items() if k.startswith("rejected_"))
        return {
            "distance_m": self.distance_m,
            "moving_ms": self.moving_ms,
            "elapsed_ms": max(0, end_ms - start_ms),
            "average_speed_mps": self.distance_m / (self.moving_ms / 1000) if self.moving_ms > 0 else 0.0,
            "max_speed_mps": self.max_speed_mps,
            "elevation_gain_m": self.gain_m,
            "elevation_loss_m": self.loss_m,
            "accepted_points": self.counts[ACCEPTED],
            "rejected_points": rejected,
            "counts": dict(self.counts),
            "accuracy_p50_m": _percentile(acc_sorted, 50),
            "accuracy_p95_m": _percentile(acc_sorted, 95),
            "interruptions": self.interruptions,
            "longest_gap_ms": self.longest_gap_ms,
            "segments": self.segment + 1 if self.counts[ACCEPTED] else 0,
        }


def _valid(s: Sample) -> bool:
    if s.t <= 0:
        return False
    if not (math.isfinite(s.lat) and math.isfinite(s.lon)):
        return False
    if abs(s.lat) > 90 or abs(s.lon) > 180:
        return False
    if abs(s.lat) < 1e-7 and abs(s.lon) < 1e-7:  # "null island": an unset fix
        return False
    if s.hacc is not None and not math.isfinite(s.hacc):
        return False
    return True


def replay(samples: list[Sample], events: list[Event], config: GpsConfig = GpsConfig()) -> TrackProcessor:
    """Deterministic post-ride processing: identical to feeding the same samples and
    events live, because events are anchored to sample sequence numbers."""
    proc = TrackProcessor(config)
    ev = sorted(events, key=lambda e: (e.before_seq, e.t))
    i = 0
    for s in samples:
        while i < len(ev) and ev[i].before_seq <= s.seq:
            proc.pause() if ev[i].kind == "pause" else proc.resume()
            i += 1
        proc.add(s)
    while i < len(ev):
        proc.pause() if ev[i].kind == "pause" else proc.resume()
        i += 1
    return proc
