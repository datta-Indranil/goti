"""Runs every scenario over several seeds and reports error against ground truth."""
from __future__ import annotations

import statistics
import sys
from dataclasses import replace

from reference import GpsConfig, replay
from simulate import SCENARIOS


def run(config: GpsConfig, seeds=range(1, 9), verbose=True):
    rows = []
    for name, make in SCENARIOS.items():
        d_err, m_err, g_err, rej = [], [], [], []
        for k in seeds:
            samples, events, truth = make(seed=k * 101 + sum(map(ord, name)) % 97)
            proc = replay(samples, events, config)
            s = proc.summary(samples[0].t, samples[-1].t)
            d_err.append((s["distance_m"] - truth.distance_m) / truth.distance_m * 100
                         if truth.distance_m > 0 else s["distance_m"])
            m_err.append((s["moving_ms"] - truth.moving_ms) / 1000)
            g_err.append(s["elevation_gain_m"] - truth.gain_m)
            rej.append(s["rejected_points"])
        rows.append((name, statistics.mean(d_err), max(d_err, key=abs),
                     statistics.mean(m_err), statistics.mean(g_err), statistics.mean(rej)))
    if verbose:
        print(f"{'scenario':26} {'dist err':>10} {'worst':>9} {'moving Δs':>10} {'gain Δm':>9} {'rejected':>9}")
        for r in rows:
            unit = 'm' if r[0].endswith('stationary') else '%'
            print(f"{r[0]:26} {r[1]:9.2f}{unit} {r[2]:8.2f}{unit} {r[3]:10.1f} {r[4]:9.1f} {r[5]:9.1f}")
    return rows


if __name__ == "__main__":
    run(GpsConfig())
