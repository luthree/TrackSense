# Copyright 2026 luthree
# Licensed under the Apache License, Version 2.0. See LICENSE for the full text.

"""Evaluate TrackSense CSV recordings against their ground-truth marks."""

from __future__ import annotations

import argparse
import csv
import json
import math
import statistics
import sys
from collections import deque
from dataclasses import asdict, dataclass
from pathlib import Path
from typing import Iterable, Sequence


REQUIRED_COLUMNS = {
    "elapsed_s",
    "magnitude_g",
    "variance",
    "state",
    "mark",
}
VALID_STATES = {"unknown", "moving", "stopped"}
VALID_MARKS = {"", "depart", "braking", "stop"}


class RecordingError(ValueError):
    """A recording cannot be evaluated safely."""


@dataclass(frozen=True)
class Sample:
    timestamp: float
    magnitude: float
    recorded_variance: float
    recorded_state: str
    mark: str


@dataclass(frozen=True)
class DetectorConfiguration:
    sample_rate: float = 50.0
    variance_window: float = 1.0
    moving_variance: float = 0.00030
    stopped_variance: float = 0.00018
    minimum_moving_duration: float = 5.0
    minimum_stopped_duration: float = 2.0
    maximum_sample_gap: float = 0.5

    @property
    def window_size(self) -> int:
        return max(1, round(self.sample_rate * self.variance_window))

    def validate(self) -> None:
        if self.sample_rate <= 0:
            raise RecordingError("sample rate must be positive")
        if self.variance_window <= 0:
            raise RecordingError("variance window must be positive")
        if self.stopped_variance >= self.moving_variance:
            raise RecordingError(
                "stopped variance must be lower than moving variance"
            )
        if self.minimum_moving_duration < 0 or self.minimum_stopped_duration < 0:
            raise RecordingError("minimum state durations cannot be negative")
        if self.maximum_sample_gap <= 0:
            raise RecordingError("maximum sample gap must be positive")


@dataclass(frozen=True)
class Recording:
    path: Path
    samples: tuple[Sample, ...]

    @property
    def marks(self) -> list[tuple[float, str]]:
        return [
            (sample.timestamp, sample.mark)
            for sample in self.samples
            if sample.mark
        ]


@dataclass(frozen=True)
class EventMetrics:
    expected: int
    predicted: int
    true_positives: int
    false_positives: int
    false_negatives: int
    precision: float
    recall: float
    f1: float
    median_delay_seconds: float | None
    delays_seconds: tuple[float, ...]


@dataclass(frozen=True)
class StateMetrics:
    labeled_samples: int
    moving_samples: int
    moving_correct: int
    stopped_samples: int
    stopped_correct: int
    moving_recall: float | None
    stopped_recall: float | None
    balanced_accuracy: float | None
    unknown_predictions: int


@dataclass(frozen=True)
class RecordingReport:
    filename: str
    rows: int
    duration_seconds: float
    sample_rate_hz: float | None
    maximum_gap_seconds: float
    delivery_gap_count: int
    departures: int
    brakings: int
    stops: int
    mark_sequence_issues: tuple[str, ...]
    arrivals: EventMetrics
    states: StateMetrics


@dataclass(frozen=True)
class EvaluationReport:
    classifier: str
    event_tolerance_seconds: float
    state_edge_exclusion_seconds: float
    recordings: tuple[RecordingReport, ...]
    aggregate_arrivals: EventMetrics
    aggregate_states: StateMetrics


def load_recording(path: Path) -> Recording:
    try:
        source = path.open(newline="", encoding="utf-8-sig")
    except OSError as error:
        raise RecordingError(f"{path}: {error}") from error

    with source:
        reader = csv.DictReader(source)
        if reader.fieldnames is None:
            raise RecordingError(f"{path}: missing CSV header")

        missing = REQUIRED_COLUMNS.difference(reader.fieldnames)
        if missing:
            names = ", ".join(sorted(missing))
            raise RecordingError(f"{path}: missing required columns: {names}")

        samples: list[Sample] = []
        previous_timestamp: float | None = None
        for line_number, row in enumerate(reader, start=2):
            try:
                timestamp = float(row["elapsed_s"])
                magnitude = float(row["magnitude_g"])
                variance = float(row["variance"])
            except (TypeError, ValueError) as error:
                raise RecordingError(
                    f"{path}:{line_number}: invalid numeric value"
                ) from error

            if not all(math.isfinite(value) for value in (timestamp, magnitude, variance)):
                raise RecordingError(
                    f"{path}:{line_number}: numeric values must be finite"
                )
            if timestamp < 0 or magnitude < 0 or variance < 0:
                raise RecordingError(
                    f"{path}:{line_number}: negative timestamp, magnitude, or variance"
                )
            if previous_timestamp is not None and timestamp <= previous_timestamp:
                raise RecordingError(
                    f"{path}:{line_number}: elapsed_s must increase strictly"
                )

            state = row["state"].strip()
            mark = row["mark"].strip()
            if state not in VALID_STATES:
                raise RecordingError(
                    f"{path}:{line_number}: unsupported state {state!r}"
                )
            if mark not in VALID_MARKS:
                raise RecordingError(
                    f"{path}:{line_number}: unsupported mark {mark!r}"
                )

            samples.append(
                Sample(
                    timestamp=timestamp,
                    magnitude=magnitude,
                    recorded_variance=variance,
                    recorded_state=state,
                    mark=mark,
                )
            )
            previous_timestamp = timestamp

    if not samples:
        raise RecordingError(f"{path}: recording contains no samples")
    return Recording(path=path, samples=tuple(samples))


def replay_states(
    samples: Sequence[Sample],
    configuration: DetectorConfiguration,
) -> tuple[str, ...]:
    """Replay StateDetector using raw magnitudes and configurable thresholds."""

    configuration.validate()
    feature_values = rolling_feature_values(
        samples,
        feature="variance",
        window_size=configuration.window_size,
        maximum_sample_gap=configuration.maximum_sample_gap,
    )
    return replay_feature_states(
        samples,
        feature_values,
        moving_threshold=configuration.moving_variance,
        stopped_threshold=configuration.stopped_variance,
        minimum_moving_duration=configuration.minimum_moving_duration,
        minimum_stopped_duration=configuration.minimum_stopped_duration,
        maximum_sample_gap=configuration.maximum_sample_gap,
    )


def rolling_feature_values(
    samples: Sequence[Sample],
    feature: str,
    window_size: int,
    maximum_sample_gap: float,
) -> tuple[float | None, ...]:
    """Calculate a causal rolling feature without crossing delivery gaps."""

    if feature not in {"variance", "mean_magnitude"}:
        raise ValueError(f"unsupported feature: {feature}")
    if window_size <= 0:
        raise ValueError("window size must be positive")
    if maximum_sample_gap <= 0:
        raise ValueError("maximum sample gap must be positive")

    window: deque[float] = deque()
    window_sum = 0.0
    window_sum_of_squares = 0.0
    push_count = 0
    previous_timestamp: float | None = None
    values: list[float | None] = []

    for sample in samples:
        if (
            previous_timestamp is not None
            and sample.timestamp - previous_timestamp
            > maximum_sample_gap
        ):
            window.clear()
            window_sum = 0.0
            window_sum_of_squares = 0.0
            push_count = 0
        previous_timestamp = sample.timestamp

        window.append(sample.magnitude)
        push_count += 1
        window_sum += sample.magnitude
        window_sum_of_squares += sample.magnitude * sample.magnitude
        if len(window) > window_size:
            evicted = window.popleft()
            window_sum -= evicted
            window_sum_of_squares -= evicted * evicted
        if (
            len(window) == window_size
            and push_count % window_size == 0
        ):
            # StateDetector rebuilds its running sums once per ring-buffer wrap.
            window_sum = sum(window)
            window_sum_of_squares = sum(value * value for value in window)

        if len(window) < window_size:
            values.append(None)
            continue

        count = len(window)
        mean = window_sum / count
        if feature == "mean_magnitude":
            values.append(mean)
        else:
            values.append(
                max(0.0, window_sum_of_squares / count - mean * mean)
            )

    return tuple(values)


def replay_feature_states(
    samples: Sequence[Sample],
    feature_values: Sequence[float | None],
    moving_threshold: float,
    stopped_threshold: float,
    minimum_moving_duration: float,
    minimum_stopped_duration: float,
    maximum_sample_gap: float,
) -> tuple[str, ...]:
    """Apply StateDetector hysteresis and hold durations to a feature series."""

    if len(samples) != len(feature_values):
        raise ValueError("samples and feature values must have the same length")
    if stopped_threshold >= moving_threshold:
        raise ValueError("stopped threshold must be lower than moving threshold")
    if minimum_moving_duration < 0 or minimum_stopped_duration < 0:
        raise ValueError("minimum state durations cannot be negative")
    if maximum_sample_gap <= 0:
        raise ValueError("maximum sample gap must be positive")

    state = "unknown"
    candidate = "unknown"
    candidate_since = 0.0
    previous_timestamp: float | None = None
    states: list[str] = []

    for sample, value in zip(samples, feature_values):
        if (
            previous_timestamp is not None
            and sample.timestamp - previous_timestamp > maximum_sample_gap
        ):
            state = "unknown"
            candidate = "unknown"
            candidate_since = 0.0
        previous_timestamp = sample.timestamp

        if value is None:
            states.append(state)
            continue

        if value >= moving_threshold:
            observed = "moving"
        elif value <= stopped_threshold:
            observed = "stopped"
        else:
            observed = state

        if observed != candidate:
            candidate = observed
            candidate_since = sample.timestamp

        if candidate == "moving":
            required_hold = minimum_moving_duration
        elif candidate == "stopped":
            required_hold = minimum_stopped_duration
        else:
            required_hold = math.inf

        if candidate != state and sample.timestamp - candidate_since >= required_hold:
            state = candidate
        states.append(state)

    return tuple(states)


def arrival_times(samples: Sequence[Sample], states: Sequence[str]) -> list[float]:
    arrivals: list[float] = []
    previous = "unknown"
    for sample, state in zip(samples, states):
        if previous == "moving" and state == "stopped":
            arrivals.append(sample.timestamp)
        previous = state
    return arrivals


def match_events(
    expected: Sequence[float],
    predicted: Sequence[float],
    tolerance: float,
) -> EventMetrics:
    if tolerance < 0:
        raise ValueError("event tolerance cannot be negative")

    unmatched = set(range(len(predicted)))
    delays: list[float] = []
    for expected_time in expected:
        candidates = [
            (
                abs(predicted[index] - expected_time),
                index,
                predicted[index] - expected_time,
            )
            for index in unmatched
            if abs(predicted[index] - expected_time) <= tolerance
        ]
        if not candidates:
            continue
        _, index, delay = min(candidates)
        unmatched.remove(index)
        delays.append(delay)

    true_positives = len(delays)
    false_positives = len(predicted) - true_positives
    false_negatives = len(expected) - true_positives
    precision = (
        true_positives / len(predicted)
        if predicted
        else (1.0 if not expected else 0.0)
    )
    recall = (
        true_positives / len(expected)
        if expected
        else (1.0 if not predicted else 0.0)
    )
    denominator = precision + recall
    f1 = 2 * precision * recall / denominator if denominator else 0.0

    return EventMetrics(
        expected=len(expected),
        predicted=len(predicted),
        true_positives=true_positives,
        false_positives=false_positives,
        false_negatives=false_negatives,
        precision=precision,
        recall=recall,
        f1=f1,
        median_delay_seconds=statistics.median(delays) if delays else None,
        delays_seconds=tuple(delays),
    )


def mark_sequence_issues(marks: Sequence[tuple[float, str]]) -> tuple[str, ...]:
    issues: list[str] = []
    for (_, previous), (timestamp, current) in zip(marks, marks[1:]):
        if previous == current:
            issues.append(
                f"{current!r} at {timestamp:.3f} s follows the same mark"
            )
    if marks and marks[-1][1] == "depart":
        issues.append(
            f"final 'depart' at {marks[-1][0]:.3f} s has no following 'stop'"
        )
    return tuple(issues)


def ground_truth_states(
    samples: Sequence[Sample],
    edge_exclusion: float,
) -> tuple[str | None, ...]:
    if edge_exclusion < 0:
        raise ValueError("state edge exclusion cannot be negative")

    marks = [
        (index, sample.timestamp, sample.mark)
        for index, sample in enumerate(samples)
        if sample.mark
    ]
    truth: list[str | None] = [None] * len(samples)
    for (_, start_time, mark), (_, end_time, _) in zip(marks, marks[1:]):
        included_start = start_time + edge_exclusion
        included_end = end_time - edge_exclusion
        if included_start > included_end:
            continue
        # Braking is still a moving-state event for the baseline evaluator, while its
        # own edge remains excluded to account for a human pressing the label button.
        expected_state = "stopped" if mark == "stop" else "moving"
        for index, sample in enumerate(samples):
            if sample.timestamp < included_start:
                continue
            if sample.timestamp > included_end:
                break
            truth[index] = expected_state
    return tuple(truth)


def state_metrics(
    truth: Sequence[str | None],
    predicted: Sequence[str],
) -> StateMetrics:
    moving_total = 0
    moving_correct = 0
    stopped_total = 0
    stopped_correct = 0
    unknown_predictions = 0

    for expected, actual in zip(truth, predicted):
        if expected is None:
            continue
        if actual == "unknown":
            unknown_predictions += 1
        if expected == "moving":
            moving_total += 1
            moving_correct += actual == "moving"
        elif expected == "stopped":
            stopped_total += 1
            stopped_correct += actual == "stopped"

    moving_recall = moving_correct / moving_total if moving_total else None
    stopped_recall = stopped_correct / stopped_total if stopped_total else None
    available = [
        value for value in (moving_recall, stopped_recall) if value is not None
    ]
    return StateMetrics(
        labeled_samples=moving_total + stopped_total,
        moving_samples=moving_total,
        moving_correct=moving_correct,
        stopped_samples=stopped_total,
        stopped_correct=stopped_correct,
        moving_recall=moving_recall,
        stopped_recall=stopped_recall,
        balanced_accuracy=statistics.mean(available) if available else None,
        unknown_predictions=unknown_predictions,
    )


def sample_quality(
    samples: Sequence[Sample],
    maximum_sample_gap: float,
) -> tuple[float | None, float, int]:
    intervals = [
        current.timestamp - previous.timestamp
        for previous, current in zip(samples, samples[1:])
    ]
    if not intervals:
        return None, 0.0, 0
    median_interval = statistics.median(intervals)
    sample_rate = 1 / median_interval if median_interval > 0 else None
    return (
        sample_rate,
        max(intervals),
        sum(interval > maximum_sample_gap for interval in intervals),
    )


def aggregate_event_metrics(metrics: Iterable[EventMetrics]) -> EventMetrics:
    items = tuple(metrics)
    expected = sum(item.expected for item in items)
    predicted = sum(item.predicted for item in items)
    true_positives = sum(item.true_positives for item in items)
    false_positives = sum(item.false_positives for item in items)
    false_negatives = sum(item.false_negatives for item in items)
    delays = tuple(
        delay for item in items for delay in item.delays_seconds
    )
    precision = true_positives / predicted if predicted else (1.0 if not expected else 0.0)
    recall = true_positives / expected if expected else (1.0 if not predicted else 0.0)
    denominator = precision + recall
    return EventMetrics(
        expected=expected,
        predicted=predicted,
        true_positives=true_positives,
        false_positives=false_positives,
        false_negatives=false_negatives,
        precision=precision,
        recall=recall,
        f1=2 * precision * recall / denominator if denominator else 0.0,
        median_delay_seconds=statistics.median(delays) if delays else None,
        delays_seconds=delays,
    )


def aggregate_state_metrics(metrics: Iterable[StateMetrics]) -> StateMetrics:
    items = tuple(metrics)
    moving_samples = sum(item.moving_samples for item in items)
    moving_correct = sum(item.moving_correct for item in items)
    stopped_samples = sum(item.stopped_samples for item in items)
    stopped_correct = sum(item.stopped_correct for item in items)
    unknown = sum(item.unknown_predictions for item in items)
    moving_recall = moving_correct / moving_samples if moving_samples else None
    stopped_recall = stopped_correct / stopped_samples if stopped_samples else None
    available = [
        value for value in (moving_recall, stopped_recall) if value is not None
    ]
    return StateMetrics(
        labeled_samples=moving_samples + stopped_samples,
        moving_samples=moving_samples,
        moving_correct=moving_correct,
        stopped_samples=stopped_samples,
        stopped_correct=stopped_correct,
        moving_recall=moving_recall,
        stopped_recall=stopped_recall,
        balanced_accuracy=statistics.mean(available) if available else None,
        unknown_predictions=unknown,
    )


def evaluate_recording(
    recording: Recording,
    classifier: str,
    configuration: DetectorConfiguration,
    event_tolerance: float,
    state_edge_exclusion: float,
) -> RecordingReport:
    if classifier == "recorded":
        states = tuple(sample.recorded_state for sample in recording.samples)
    elif classifier == "replay":
        states = replay_states(recording.samples, configuration)
    else:
        raise ValueError(f"unsupported classifier: {classifier}")

    marks = recording.marks
    expected_arrivals = [timestamp for timestamp, mark in marks if mark == "stop"]
    predicted_arrivals = arrival_times(recording.samples, states)
    sample_rate, maximum_gap, gap_count = sample_quality(
        recording.samples,
        configuration.maximum_sample_gap,
    )
    truth = ground_truth_states(recording.samples, state_edge_exclusion)

    return RecordingReport(
        filename=recording.path.name,
        rows=len(recording.samples),
        duration_seconds=recording.samples[-1].timestamp,
        sample_rate_hz=sample_rate,
        maximum_gap_seconds=maximum_gap,
        delivery_gap_count=gap_count,
        departures=sum(mark == "depart" for _, mark in marks),
        brakings=sum(mark == "braking" for _, mark in marks),
        stops=len(expected_arrivals),
        mark_sequence_issues=mark_sequence_issues(marks),
        arrivals=match_events(
            expected_arrivals,
            predicted_arrivals,
            event_tolerance,
        ),
        states=state_metrics(truth, states),
    )


def evaluate(
    recordings: Sequence[Recording],
    classifier: str,
    configuration: DetectorConfiguration,
    event_tolerance: float,
    state_edge_exclusion: float,
) -> EvaluationReport:
    reports = tuple(
        evaluate_recording(
            recording,
            classifier,
            configuration,
            event_tolerance,
            state_edge_exclusion,
        )
        for recording in recordings
    )
    return EvaluationReport(
        classifier=classifier,
        event_tolerance_seconds=event_tolerance,
        state_edge_exclusion_seconds=state_edge_exclusion,
        recordings=reports,
        aggregate_arrivals=aggregate_event_metrics(
            report.arrivals for report in reports
        ),
        aggregate_states=aggregate_state_metrics(
            report.states for report in reports
        ),
    )


def format_optional(value: float | None, digits: int = 3) -> str:
    return "n/a" if value is None else f"{value:.{digits}f}"


def format_percent(value: float | None) -> str:
    return "n/a" if value is None else f"{value:.1%}"


def markdown_report(report: EvaluationReport) -> str:
    lines = [
        "# TrackSense calibration report",
        "",
        f"- Classifier: `{report.classifier}`",
        f"- Arrival matching tolerance: ±{report.event_tolerance_seconds:g} s",
        (
            "- State-label edge exclusion: "
            f"{report.state_edge_exclusion_seconds:g} s"
        ),
        "",
        "## Recordings",
        "",
        (
            "| Recording | Duration | Samples | Rate | Marks | "
            "Arrival TP/FP/FN | Arrival F1 | State balanced accuracy |"
        ),
        "| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |",
    ]
    for item in report.recordings:
        lines.append(
            "| "
            f"{item.filename} | "
            f"{item.duration_seconds / 60:.1f} min | "
            f"{item.rows:,} | "
            f"{format_optional(item.sample_rate_hz, 2)} Hz | "
            f"{item.departures} depart / {item.brakings} braking / {item.stops} stop | "
            f"{item.arrivals.true_positives}/"
            f"{item.arrivals.false_positives}/"
            f"{item.arrivals.false_negatives} | "
            f"{item.arrivals.f1:.1%} | "
            f"{format_percent(item.states.balanced_accuracy)} |"
        )

    arrivals = report.aggregate_arrivals
    states = report.aggregate_states
    lines.extend(
        [
            "",
            "## Aggregate",
            "",
            f"- Expected arrivals: {arrivals.expected}",
            f"- Predicted arrivals: {arrivals.predicted}",
            (
                "- Arrival precision / recall / F1: "
                f"{arrivals.precision:.1%} / "
                f"{arrivals.recall:.1%} / "
                f"{arrivals.f1:.1%}"
            ),
            (
                "- Median matched-event delay: "
                f"{format_optional(arrivals.median_delay_seconds)} s"
            ),
            f"- Labeled state samples: {states.labeled_samples:,}",
            f"- Moving recall: {format_percent(states.moving_recall)}",
            f"- Stopped recall: {format_percent(states.stopped_recall)}",
            (
                "- State balanced accuracy: "
                f"{format_percent(states.balanced_accuracy)}"
            ),
            "",
            "## Data-quality notes",
            "",
        ]
    )
    notes_added = False
    for item in report.recordings:
        if item.delivery_gap_count:
            notes_added = True
            lines.append(
                f"- `{item.filename}` contains {item.delivery_gap_count} "
                "delivery gap(s)."
            )
        for issue in item.mark_sequence_issues:
            notes_added = True
            lines.append(f"- `{item.filename}`: {issue}.")
    if not notes_added:
        lines.append("- No delivery gaps or repeated adjacent marks were found.")

    return "\n".join(lines) + "\n"


def report_as_json(report: EvaluationReport) -> str:
    return json.dumps(asdict(report), indent=2, sort_keys=True) + "\n"


def input_paths(arguments: Sequence[str]) -> list[Path]:
    paths: list[Path] = []
    for argument in arguments:
        path = Path(argument)
        if path.is_dir():
            paths.extend(sorted(path.glob("*.csv")))
        elif path.is_file():
            paths.append(path)
        else:
            raise RecordingError(f"{path}: path does not exist")
    unique = list(dict.fromkeys(path.resolve() for path in paths))
    if not unique:
        raise RecordingError("no CSV recordings found")
    return unique


def parse_arguments(arguments: Sequence[str]) -> argparse.Namespace:
    parser = argparse.ArgumentParser(
        description=(
            "Score recorded or replayed TrackSense states against CSV ground truth."
        )
    )
    parser.add_argument(
        "paths",
        nargs="+",
        help="CSV recording files or directories containing CSV files",
    )
    parser.add_argument(
        "--classifier",
        choices=("recorded", "replay"),
        default="recorded",
        help="score exported states or replay StateDetector from magnitude samples",
    )
    parser.add_argument(
        "--format",
        choices=("markdown", "json"),
        default="markdown",
        dest="output_format",
    )
    parser.add_argument("--event-tolerance", type=float, default=10.0)
    parser.add_argument("--state-edge-exclusion", type=float, default=5.0)
    parser.add_argument("--sample-rate", type=float, default=50.0)
    parser.add_argument("--variance-window", type=float, default=1.0)
    parser.add_argument("--moving-variance", type=float, default=0.00030)
    parser.add_argument("--stopped-variance", type=float, default=0.00018)
    parser.add_argument("--minimum-moving-duration", type=float, default=5.0)
    parser.add_argument("--minimum-stopped-duration", type=float, default=2.0)
    parser.add_argument("--maximum-sample-gap", type=float, default=0.5)
    return parser.parse_args(arguments)


def main(arguments: Sequence[str] | None = None) -> int:
    options = parse_arguments(arguments if arguments is not None else sys.argv[1:])
    configuration = DetectorConfiguration(
        sample_rate=options.sample_rate,
        variance_window=options.variance_window,
        moving_variance=options.moving_variance,
        stopped_variance=options.stopped_variance,
        minimum_moving_duration=options.minimum_moving_duration,
        minimum_stopped_duration=options.minimum_stopped_duration,
        maximum_sample_gap=options.maximum_sample_gap,
    )

    try:
        paths = input_paths(options.paths)
        recordings = [load_recording(path) for path in paths]
        report = evaluate(
            recordings=recordings,
            classifier=options.classifier,
            configuration=configuration,
            event_tolerance=options.event_tolerance,
            state_edge_exclusion=options.state_edge_exclusion,
        )
    except (OSError, RecordingError, ValueError) as error:
        print(f"error: {error}", file=sys.stderr)
        return 2

    if options.output_format == "json":
        print(report_as_json(report), end="")
    else:
        print(markdown_report(report), end="")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
