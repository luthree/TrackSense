# Calibration evaluator

The calibration evaluator scores TrackSense CSV recordings against the `depart`,
`braking`, and `stop` marks placed during a real ride. It uses only the Python standard
library and never modifies a recording.

The current variance detector is the comparison baseline, not the intended final
classifier. Its four-ride leave-one-out result showed that continuing to search for one
universal variance pair is not a sufficient production strategy. The recording schema
retains user acceleration, gravity, rotation rate, attitude quaternion, calibrated
magnetic field, and calibration accuracy alongside derived vertical/horizontal
acceleration and rotation magnitude. Later tooling will use these signals to identify
phone handling while training a temporal deep-learning departure/braking/full-stop event
model. The baseline evaluator continues to use only magnitude variance; a `braking`
mark is treated as moving for state scoring and retained for future event training.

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
  --moving-variance 0.00030 \
  --stopped-variance 0.00018 \
  --minimum-moving-duration 5 \
  --minimum-stopped-duration 2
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

## Threshold tuning

`tune.py` compares the current one-second magnitude variance with a one-second mean
magnitude feature. It selects thresholds on complete rides and evaluates them with
leave-one-ride-out validation:

```bash
python3 Tools/Calibration/tune.py CalibrationData
```

Candidate ranking uses F0.5 so precision matters more than recall, then considers the
worst ride, false positives per hour, recall, timing, and state balanced accuracy. The
fit-all candidate in the report is suitable for another shadow recording run; it is not
an unbiased production estimate.

Every grid can be overridden with comma-separated values:

```bash
python3 Tools/Calibration/tune.py CalibrationData \
  --variance-moving-thresholds 0.0001,0.00015,0.0002 \
  --variance-stopped-thresholds 0.00005,0.00008,0.0001 \
  --moving-durations 2,4 \
  --stopped-durations 3,5,8
```

Use `--format json` for machine-readable tuning results.

Future model inference must initially run in shadow mode beside this evaluator: it may
record event confidence and proposed state transitions, but it must not change passenger
stop counts or alerts. Promotion is based on untouched cross-ride event precision,
recall, false arrivals per hour and detection delay, including per-ride and
phone-placement breakdowns.

## Metrics

- Arrival precision, recall, and F1 score are event-level metrics. A predicted
  `moving → stopped` transition is matched one-to-one with the nearest `stop` mark
  inside the configured tolerance.
- Delay is the predicted arrival time minus the ground-truth mark time. Negative values
  mean TrackSense fired before the button press.
- State recall and balanced accuracy use the intervals between marks. `depart` and
  `braking` label moving; `stop` labels stopped. Samples near each boundary are excluded
  because a button press has human timing error and can move the phone.
- Repeated adjacent marks and an unpaired final departure are reported as data-quality
  notes and remain untouched.
