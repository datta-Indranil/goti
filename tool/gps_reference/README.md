# GPS reference implementation

`reference.py` is the executable specification of GOTI's GPS pipeline. `lib/gps/domain/track_processor.dart` is a line-for-line port of it.

| File | Purpose |
|---|---|
| `reference.py` | The algorithm (standard library only, deterministic) |
| `simulate.py` | Synthetic rides with ground truth and a realistic noise model |
| `evaluate.py` | Runs every scenario over 8 seeds and prints the error table in `docs/GPS_VALIDATION.md` |
| `make_fixtures.py` | Writes `test/gps/fixtures/*.json`, which `test/gps/golden_test.dart` replays against the Dart port |

```bash
python3 tool/gps_reference/evaluate.py        # accuracy report
python3 tool/gps_reference/make_fixtures.py   # regenerate golden fixtures
flutter test test/gps                         # check the Dart port against them
```

## Changing the algorithm

1. Change `reference.py` and the defaults in `GpsConfig`.
2. Run `evaluate.py` and confirm nothing regressed. Update `docs/GPS_VALIDATION.md`.
3. Bump `GpsConfig.version` in both implementations.
4. Port the change to `lib/gps/domain/` and keep operation order identical, since floating point is order-sensitive.
5. Run `make_fixtures.py`, then `flutter test test/gps`.
