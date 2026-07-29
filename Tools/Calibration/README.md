# Calibration evaluator

The calibration evaluator scores TrackSense CSV recordings against the `depart` and
`stop` marks placed during a real ride. It uses only the Python standard library and
never modifies a recording.

Run it from the repository root:

```bash
python3 Tools/Calibration/evaluate.py CalibrationData
```

The default `recorded` classifier evaluates the `state` column exactly as exported by
the app. Use `replay` to run the recorded magnitudes through a local reproduction of
`StateDetector`:

```bash
python3 Tools/Calibration/evaluate.py CalibrationData \
  --classifier replay \
  --moving-variance 0.0020 \
  --stopped-variance 0.0008
```

The replay defaults mirror `Thresholds.swift`. Override them to compare candidate
thresholds without changing the app:

```bash
python3 Tools/Calibration/evaluate.py CalibrationData \
  --classifier replay \
  --moving-variance 0.00015 \
  --stopped-variance 0.00010 \
  --minimum-moving-duration 2 \
  --minimum-stopped-duration 3
```

Use `--format json` for machine-readable output. Event matching defaults to ±10 seconds,
and state scoring excludes five seconds on each side of a ground-truth mark. Both values
are configurable:

```bash
python3 Tools/Calibration/evaluate.py CalibrationData \
  --event-tolerance 10 \
  --state-edge-exclusion 5 \
  --format json
```

Run the unit tests with:

```bash
python3 -m unittest discover -s Tools/Calibration/tests -v
```

## Metrics

- Arrival precision, recall, and F1 score are event-level metrics. A predicted
  `moving → stopped` transition is matched one-to-one with the nearest `stop` mark
  inside the configured tolerance.
- Delay is the predicted arrival time minus the ground-truth mark time. Negative values
  mean TrackSense fired before the button press.
- State recall and balanced accuracy use the intervals between marks. Samples near each
  boundary are excluded because a button press has human timing error and can move the
  phone.
- Repeated adjacent marks and an unpaired final departure are reported as data-quality
  notes and remain untouched.
