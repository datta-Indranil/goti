"""Writes golden fixtures for test/gps/golden_test.dart.

Each fixture holds raw samples (rounded, so Dart reads exactly the same numbers), pause
/resume events, the configuration they were processed with, and the expected output of
reference.py: one status letter per sample, cumulative distance checkpoints and the
summary. Regenerate after any intentional algorithm change:

    python3 tool/gps_reference/make_fixtures.py
"""
from __future__ import annotations

import json
import math
from dataclasses import asdict
from pathlib import Path

import simulate as sim
from reference import GpsConfig, Sample, Event, replay

OUT = Path(__file__).resolve().parents[2] / "test" / "gps" / "fixtures"
CODES = {"accepted": "A", "rejected_accuracy": "C", "rejected_jump": "J",
         "rejected_duplicate": "D", "rejected_invalid": "I", "rejected_stale": "S", "paused": "P"}


def rounded(s: Sample) -> Sample:
    r = lambda v, n: None if v is None else round(v, n)
    return Sample(seq=s.seq, t=s.t, lat=round(s.lat, 7), lon=round(s.lon, 7), alt=r(s.alt, 2),
                  hacc=r(s.hacc, 1), vacc=r(s.vacc, 1), speed=r(s.speed, 2),
                  speed_acc=r(s.speed_acc, 2), received_at=s.received_at)


def write(name: str, description: str, samples: list[Sample], events: list[Event]) -> dict:
    samples = [rounded(s) for s in samples]
    cfg = GpsConfig()
    proc = replay(samples, events, cfg)
    start, end = samples[0].t, samples[-1].t
    summary = proc.summary(start, end)
    fixture = {
        "name": name,
        "description": description,
        "config": asdict(cfg),
        "start_ms": start,
        "end_ms": end,
        "samples": [[s.seq, s.t, s.lat, s.lon, s.alt, s.hacc, s.vacc, s.speed, s.speed_acc,
                     s.received_at] for s in samples],
        "events": [[e.kind, e.t, e.before_seq] for e in events],
        "expected": {
            "statuses": "".join(CODES[p.status] for p in proc.points),
            "checkpoints": [[p.seq, p.distance_m, p.segment, p.moving]
                            for i, p in enumerate(proc.points) if i % 25 == 0 or i == len(proc.points) - 1],
            "summary": summary,
        },
    }
    OUT.mkdir(parents=True, exist_ok=True)
    (OUT / f"{name}.json").write_text(json.dumps(fixture, separators=(",", ":")) + "\n")
    return summary


def edge_cases() -> list[Sample]:
    """Hand-made samples exercising each validation rule once."""
    t0 = sim.T0
    base = dict(alt=12.0, hacc=5.0, vacc=6.0, speed=5.0, speed_acc=0.5)
    lat, lon = sim.START_LAT, sim.START_LON
    rows = []
    def add(dt_s, north=0.0, **kw):
        nonlocal lat, lon
        lat, lon = sim.offset(lat, lon, north, 0.0)
        fields = {**base, **kw}
        t = fields.pop("t", t0 + int(dt_s * 1000))
        received = fields.pop("received_at", t + 150)
        rows.append(Sample(seq=len(rows), t=t, lat=fields.pop("lat", lat), lon=fields.pop("lon", lon),
                           received_at=received, **fields))
    for i in range(6):
        add(i, north=5.0)                                 # normal riding at 5 m/s
    add(6, lat=0.0, lon=0.0)                              # null island -> invalid
    add(6, lat=95.0)                                      # latitude out of range -> invalid
    add(5)                                                # earlier timestamp -> duplicate/out of order
    add(5)                                                # same timestamp again -> duplicate
    add(6, north=5.0, hacc=40.0)                          # poor accuracy -> rejected
    add(7, north=5.0, received_at=t0 + 7000 + 15_000)     # delivered 15 s late -> stale
    add(8, north=10.0, hacc=None)                         # unknown accuracy -> accepted
    add(9, north=600.0)                                   # 600 m teleport -> jump
    add(10, north=-595.0)                                 # back on track -> accepted
    for i in range(11, 20):
        add(i, north=5.0, speed=None, speed_acc=None)     # Doppler missing: bridged, then Kalman
    for i in range(20, 40):
        add(i, north=0.0, speed=0.0)                      # stopped at a junction
    for i in range(40, 50):
        add(i, north=5.0, alt=12.0 + (i - 39) * 1.5)       # climbing away
    return rows


def paused_short() -> tuple[list[Sample], list[Event]]:
    plan = [("ride", 0, 120, 6.0, 0.0), ("ride", 90, 60, 1.25, 0.0), ("ride", 0, 120, 6.0, 0.0)]
    states = sim.build_track(plan)
    samples = sim.sample_track(states, 21)
    pause_seq = next(s.seq for s in samples if s.t >= sim.T0 + 121_000)
    resume_seq = next(s.seq for s in samples if s.t >= sim.T0 + 181_000)
    return samples, [Event("pause", sim.T0 + 120_500, pause_seq),
                     Event("resume", sim.T0 + 180_500, resume_seq)]


def main() -> None:
    made = {}
    made["edge_cases"] = write("edge_cases", "One sample per validation rule, a Doppler gap, a stop and a climb.",
                               edge_cases(), [])
    s, e, _ = sim.city(seed=3)
    made["city_stop_start"] = write("city_stop_start", "Urban ride with turns and traffic-light stops (first 600 s).",
                                    s[:600], e)
    s, e, _ = sim.spikes(seed=7)
    made["spikes"] = write("spikes", "Straight ride with isolated 400 m teleports.", s[:300], e)
    s, e, _ = sim.bad_first_fix(seed=8)
    made["bad_first_fix"] = write("bad_first_fix", "First fix is a stale cached position 2 km away.", s[:120], e)
    s, e, _ = sim.tunnel(seed=9)
    made["tunnel_gap"] = write("tunnel_gap", "60 s without samples while riding through a tunnel.", s[:420], e)
    s, e = paused_short()
    made["paused_walk"] = write("paused_walk", "Ride, pause, walk 75 m (not counted), resume, ride.", s, e)
    s, e, _ = sim.SCENARIOS["no_doppler_stationary"](seed=4)
    made["no_doppler_stationary"] = write("no_doppler_stationary", "Standing still, no Doppler speed (first 240 s).",
                                          s[:240], e)
    s, e, _ = sim.SCENARIOS["rough_doppler_winding"](seed=12)
    made["rough_doppler_winding"] = write("rough_doppler_winding", "Winding road with noisy, patchy Doppler speed.",
                                          s[:400], e)
    s, e, _ = sim.hilly(seed=6)
    made["hilly"] = write("hilly", "Climbs and descents with GPS altitude noise (first 700 s).", s[:700], e)
    for name, summ in made.items():
        size = (OUT / f"{name}.json").stat().st_size // 1024
        print(f"{name:24} {summ['distance_m']:9.1f} m  moving {summ['moving_ms']/1000:6.0f} s  "
              f"gain {summ['elevation_gain_m']:5.1f} m  counts {summ['counts']}  {size} KB")


if __name__ == "__main__":
    main()
