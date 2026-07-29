# Copyright 2026 luthree
# Licensed under the Apache License, Version 2.0. See LICENSE for the full text.

"""Tune TrackSense signal thresholds with leave-one-ride-out validation."""

from __future__ import annotations

import argparse
import json
import math
import sys
from dataclasses import asdict, dataclass
from typing import Iterable, Sequence

from evaluate import (
    DetectorConfiguration,
    EventMetrics,
    Recording,
    RecordingError,
    StateMetrics,
    aggregate_event_metrics,
    aggregate_state_metrics,
    arrival_times,
    evaluate,
    format_optional,
    format_percent,
    ground_truth_states,
    input_paths,
    load_recording,
    match_events,
    replay_feature_states,
    rolling_feature_values,
    state_metrics,
)


DEFAULT_VARIANCE_MOVING = (
    0.00012,
    0.00015,
    0.00018,
    0.00020,
    0.00022,
    0.00025,
    0.00030,
)
DEFAULT_VARIANCE_STOPPED = (
    0.00006,
    0.00008,
    0.00010,
    0.00012,
    0.00015,
    0.00018,
)
DEFAULT_MEAN_MOVING = (0.035, 0.040, 0.045, 0.050, 0.055, 0.060)
DEFAULT_MEAN_STOPPED = (0.020, 0.025, 0.030, 0.035, 0.040, 0.045)
DEFAULT_MOVING_DURATIONS = (2.0, 3.0, 4.0, 5.0)
DEFAULT_STOPPED_DURATIONS = (2.0, 3.0, 4.0, 5.0, 6.0)


@dataclass(frozen=True, order=True)
class Candidate:
    feature: str
    moving_threshold: float
    stopped_threshold: float
    minimum_moving_duration: float
    minimum_stopped_duration: float


@dataclass(frozen=True)
class RideResult:
    filename: str
    duration_hours: float
    arrivals: EventMetrics
    states: StateMetrics


@dataclass(frozen=True)
class CandidateResult:
    candidate: Candidate
    rides: tuple[RideResult, ...]


@dataclass(frozen=True)
class AggregateResult:
    rides: int
    duration_hours: float
    arrivals: EventMetrics
    states: StateMetrics
    f_beta: float
    false_positives_per_hour: float
    worst_ride_f_beta: float


@dataclass(frozen=True)
class FoldResult:
    held_out: str
    candidate: Candidate
    training: AggregateResult
    validation: RideResult


@dataclass(frozen=True)
class FeatureReport:
    feature: str
    candidates_evaluated: int
    selected_candidate: Candidate
    fitted_all_rides: AggregateResult
    folds: tuple[FoldResult, ...]
    cross_validated: AggregateResult


@dataclass(frozen=True)
class TuningReport:
    event_tolerance_seconds: float
    state_edge_exclusion_seconds: float
    beta: float
    baseline_arrivals: EventMetrics
    baseline_states: StateMetrics
    features: tuple[FeatureReport, ...]


def f_beta(metrics: EventMetrics, beta: float) -> float:
    if beta <= 0:
        raise ValueError("beta must be positive")
    beta_squared = beta * beta
    denominator = beta_squared * metrics.precision + metrics.recall
    if denominator == 0:
        return 0.0
    return (
        (1 + beta_squared)
        * metrics.precision
        * metrics.recall
        / denominator
    )


def build_candidates(
    feature: str,
    moving_thresholds: Sequence[float],
    stopped_thresholds: Sequence[float],
    moving_durations: Sequence[float],
    stopped_durations: Sequence[float],
) -> tuple[Candidate, ...]:
    if feature not in {"variance", "mean_magnitude"}:
        raise ValueError(f"unsupported feature: {feature}")
    if not all(math.isfinite(value) and value >= 0 for value in moving_thresholds):
        raise ValueError("moving thresholds must be finite and non-negative")
    if not all(math.isfinite(value) and value >= 0 for value in stopped_thresholds):
        raise ValueError("stopped thresholds must be finite and non-negative")
    if not all(math.isfinite(value) and value >= 0 for value in moving_durations):
        raise ValueError("moving durations must be finite and non-negative")
    if not all(math.isfinite(value) and value >= 0 for value in stopped_durations):
        raise ValueError("stopped durations must be finite and non-negative")

    candidates = {
        Candidate(
            feature=feature,
            moving_threshold=moving,
            stopped_threshold=stopped,
            minimum_moving_duration=moving_duration,
            minimum_stopped_duration=stopped_duration,
        )
        for moving in moving_thresholds
        for stopped in stopped_thresholds
        if stopped < moving
        for moving_duration in moving_durations
        for stopped_duration in stopped_durations
    }
    if not candidates:
        raise ValueError(f"{feature}: threshold grid contains no valid hysteresis pair")
    return tuple(sorted(candidates))


def aggregate_result(
    rides: Iterable[RideResult],
    beta: float,
) -> AggregateResult:
    items = tuple(rides)
    if not items:
        raise ValueError("cannot aggregate an empty ride set")
    arrivals = aggregate_event_metrics(item.arrivals for item in items)
    states = aggregate_state_metrics(item.states for item in items)
    duration_hours = sum(item.duration_hours for item in items)
    return AggregateResult(
        rides=len(items),
        duration_hours=duration_hours,
        arrivals=arrivals,
        states=states,
        f_beta=f_beta(arrivals, beta),
        false_positives_per_hour=(
            arrivals.false_positives / duration_hours
            if duration_hours
            else math.inf
        ),
        worst_ride_f_beta=min(f_beta(item.arrivals, beta) for item in items),
    )


def candidate_aggregate(
    result: CandidateResult,
    filenames: set[str],
    beta: float,
) -> AggregateResult:
    return aggregate_result(
        (ride for ride in result.rides if ride.filename in filenames),
        beta,
    )


def selection_key(aggregate: AggregateResult) -> tuple[float, ...]:
    """Rank candidates with precision-weighted event quality before latency."""

    delay = aggregate.arrivals.median_delay_seconds
    return (
        aggregate.f_beta,
        aggregate.worst_ride_f_beta,
        -aggregate.false_positives_per_hour,
        aggregate.arrivals.recall,
        -abs(delay) if delay is not None else -math.inf,
        aggregate.states.balanced_accuracy or 0.0,
    )


def select_candidate(
    results: Sequence[CandidateResult],
    filenames: set[str],
    beta: float,
) -> tuple[CandidateResult, AggregateResult]:
    if not results:
        raise ValueError("candidate results cannot be empty")
    scored = []
    for result in results:
        aggregate = candidate_aggregate(result, filenames, beta)
        scored.append((selection_key(aggregate), result, aggregate))
    _, result, aggregate = max(
        scored,
        key=lambda item: (
            item[0],
            tuple(
                -value
                for value in _candidate_numbers(item[1].candidate)
            ),
        ),
    )
    return result, aggregate


def _candidate_numbers(candidate: Candidate) -> tuple[float, ...]:
    feature_order = 0.0 if candidate.feature == "variance" else 1.0
    return (
        feature_order,
        candidate.moving_threshold,
        candidate.stopped_threshold,
        candidate.minimum_moving_duration,
        candidate.minimum_stopped_duration,
    )


def evaluate_candidates(
    recordings: Sequence[Recording],
    candidates: Sequence[Candidate],
    configuration: DetectorConfiguration,
    event_tolerance: float,
    state_edge_exclusion: float,
) -> tuple[CandidateResult, ...]:
    if not recordings:
        raise ValueError("at least one recording is required")
    features = {candidate.feature for candidate in candidates}
    if len(features) != 1:
        raise ValueError("all candidates in one evaluation must use the same feature")
    feature = next(iter(features))

    prepared = []
    for recording in recordings:
        values = rolling_feature_values(
            recording.samples,
            feature=feature,
            window_size=configuration.window_size,
            maximum_sample_gap=configuration.maximum_sample_gap,
        )
        truth = ground_truth_states(
            recording.samples,
            state_edge_exclusion,
        )
        expected_arrivals = [
            timestamp
            for timestamp, mark in recording.marks
            if mark == "stop"
        ]
        prepared.append((recording, values, truth, expected_arrivals))

    results: list[CandidateResult] = []
    for candidate in candidates:
        rides: list[RideResult] = []
        for recording, values, truth, expected_arrivals in prepared:
            states = replay_feature_states(
                recording.samples,
                values,
                moving_threshold=candidate.moving_threshold,
                stopped_threshold=candidate.stopped_threshold,
                minimum_moving_duration=candidate.minimum_moving_duration,
                minimum_stopped_duration=candidate.minimum_stopped_duration,
                maximum_sample_gap=configuration.maximum_sample_gap,
            )
            predicted_arrivals = arrival_times(recording.samples, states)
            rides.append(
                RideResult(
                    filename=recording.path.name,
                    duration_hours=recording.samples[-1].timestamp / 3600,
                    arrivals=match_events(
                        expected_arrivals,
                        predicted_arrivals,
                        event_tolerance,
                    ),
                    states=state_metrics(truth, states),
                )
            )
        results.append(
            CandidateResult(
                candidate=candidate,
                rides=tuple(rides),
            )
        )
    return tuple(results)


def cross_validate(
    results: Sequence[CandidateResult],
    beta: float,
) -> tuple[FoldResult, ...]:
    if not results:
        raise ValueError("candidate results cannot be empty")
    filenames = {ride.filename for ride in results[0].rides}
    if len(filenames) < 2:
        raise ValueError("leave-one-ride-out validation needs at least two rides")
    for result in results:
        if {ride.filename for ride in result.rides} != filenames:
            raise ValueError("candidate results do not contain the same rides")

    folds: list[FoldResult] = []
    for held_out in sorted(filenames):
        training_names = filenames.difference({held_out})
        selected, training = select_candidate(results, training_names, beta)
        validation = next(
            ride for ride in selected.rides if ride.filename == held_out
        )
        folds.append(
            FoldResult(
                held_out=held_out,
                candidate=selected.candidate,
                training=training,
                validation=validation,
            )
        )
    return tuple(folds)


def feature_report(
    recordings: Sequence[Recording],
    candidates: Sequence[Candidate],
    configuration: DetectorConfiguration,
    event_tolerance: float,
    state_edge_exclusion: float,
    beta: float,
) -> FeatureReport:
    results = evaluate_candidates(
        recordings,
        candidates,
        configuration,
        event_tolerance,
        state_edge_exclusion,
    )
    filenames = {recording.path.name for recording in recordings}
    selected, fitted = select_candidate(results, filenames, beta)
    folds = cross_validate(results, beta)
    cross_validated = aggregate_result(
        (fold.validation for fold in folds),
        beta,
    )
    return FeatureReport(
        feature=selected.candidate.feature,
        candidates_evaluated=len(results),
        selected_candidate=selected.candidate,
        fitted_all_rides=fitted,
        folds=folds,
        cross_validated=cross_validated,
    )


def tune(
    recordings: Sequence[Recording],
    configuration: DetectorConfiguration,
    variance_candidates: Sequence[Candidate],
    mean_candidates: Sequence[Candidate],
    event_tolerance: float,
    state_edge_exclusion: float,
    beta: float,
) -> TuningReport:
    if len(recordings) < 2:
        raise ValueError("threshold tuning needs at least two recordings")
    if beta <= 0 or not math.isfinite(beta):
        raise ValueError("beta must be finite and positive")
    configuration.validate()
    baseline = evaluate(
        recordings,
        classifier="recorded",
        configuration=configuration,
        event_tolerance=event_tolerance,
        state_edge_exclusion=state_edge_exclusion,
    )
    reports = (
        feature_report(
            recordings,
            variance_candidates,
            configuration,
            event_tolerance,
            state_edge_exclusion,
            beta,
        ),
        feature_report(
            recordings,
            mean_candidates,
            configuration,
            event_tolerance,
            state_edge_exclusion,
            beta,
        ),
    )
    return TuningReport(
        event_tolerance_seconds=event_tolerance,
        state_edge_exclusion_seconds=state_edge_exclusion,
        beta=beta,
        baseline_arrivals=baseline.aggregate_arrivals,
        baseline_states=baseline.aggregate_states,
        features=reports,
    )


def candidate_text(candidate: Candidate) -> str:
    return (
        f"move ≥ {candidate.moving_threshold:g}, "
        f"stop ≤ {candidate.stopped_threshold:g}, "
        f"holds {candidate.minimum_moving_duration:g}/"
        f"{candidate.minimum_stopped_duration:g} s"
    )


def metric_summary(result: AggregateResult) -> str:
    arrivals = result.arrivals
    return (
        f"P/R/F1 {arrivals.precision:.1%}/{arrivals.recall:.1%}/"
        f"{arrivals.f1:.1%}, F0.5 {result.f_beta:.1%}, "
        f"FP/h {result.false_positives_per_hour:.2f}, "
        f"delay {format_optional(arrivals.median_delay_seconds)} s"
    )


def markdown_report(report: TuningReport) -> str:
    baseline = report.baseline_arrivals
    lines = [
        "# TrackSense threshold tuning report",
        "",
        "## Method",
        "",
        (
            f"- Leave one complete ride out per fold; no windows from the held-out "
            f"ride participate in selection."
        ),
        (
            f"- Candidate ranking uses F{report.beta:g}, worst-ride F"
            f"{report.beta:g}, false positives per hour, recall, then latency."
        ),
        (
            f"- Arrival matching tolerance: ±"
            f"{report.event_tolerance_seconds:g} s."
        ),
        (
            f"- State scoring excludes {report.state_edge_exclusion_seconds:g} s "
            "on each side of every mark."
        ),
        "",
        "## Recorded baseline",
        "",
        (
            f"- Arrival precision / recall / F1: {baseline.precision:.1%} / "
            f"{baseline.recall:.1%} / {baseline.f1:.1%}"
        ),
        (
            "- State balanced accuracy: "
            f"{format_percent(report.baseline_states.balanced_accuracy)}"
        ),
    ]

    for feature in report.features:
        lines.extend(
            [
                "",
                f"## {feature.feature}",
                "",
                f"- Candidates evaluated: {feature.candidates_evaluated}",
                (
                    "- Fit-all field-test candidate: "
                    f"`{candidate_text(feature.selected_candidate)}`"
                ),
                (
                    "- Fit-all descriptive result: "
                    f"{metric_summary(feature.fitted_all_rides)}"
                ),
                (
                    "- Leave-one-ride-out result: "
                    f"{metric_summary(feature.cross_validated)}"
                ),
                "",
                "| Held-out ride | Training-selected parameters | "
                "Held-out TP/FP/FN | Held-out F1 | Delay |",
                "| --- | --- | ---: | ---: | ---: |",
            ]
        )
        for fold in feature.folds:
            metrics = fold.validation.arrivals
            lines.append(
                f"| {fold.held_out} | {candidate_text(fold.candidate)} | "
                f"{metrics.true_positives}/{metrics.false_positives}/"
                f"{metrics.false_negatives} | {metrics.f1:.1%} | "
                f"{format_optional(metrics.median_delay_seconds)} s |"
            )

    best = max(
        report.features,
        key=lambda item: selection_key(item.cross_validated),
    )
    lines.extend(
        [
            "",
            "## Interpretation",
            "",
            (
                f"- `{best.feature}` is the stronger feature under the configured "
                "leave-one-ride-out ranking."
            ),
            (
                "- The fit-all candidate is for the next field-test shadow run, not "
                "an unbiased production estimate."
            ),
            (
                "- Do not update the app thresholds until additional rides confirm "
                "the held-out precision and false-positive rate."
            ),
        ]
    )
    return "\n".join(lines) + "\n"


def parse_number_list(value: str) -> tuple[float, ...]:
    try:
        numbers = tuple(float(item.strip()) for item in value.split(",") if item.strip())
    except ValueError as error:
        raise argparse.ArgumentTypeError("expected comma-separated numbers") from error
    if not numbers:
        raise argparse.ArgumentTypeError("number list cannot be empty")
    return numbers


def parse_arguments(arguments: Sequence[str]) -> argparse.Namespace:
    parser = argparse.ArgumentParser(
        description=(
            "Tune variance and mean-magnitude hysteresis using complete-ride "
            "cross-validation."
        )
    )
    parser.add_argument(
        "paths",
        nargs="+",
        help="CSV recording files or directories containing CSV files",
    )
    parser.add_argument("--format", choices=("markdown", "json"), default="markdown")
    parser.add_argument("--event-tolerance", type=float, default=10.0)
    parser.add_argument("--state-edge-exclusion", type=float, default=5.0)
    parser.add_argument("--beta", type=float, default=0.5)
    parser.add_argument("--window-seconds", type=float, default=1.0)
    parser.add_argument(
        "--variance-moving-thresholds",
        type=parse_number_list,
        default=DEFAULT_VARIANCE_MOVING,
        metavar="VALUES",
    )
    parser.add_argument(
        "--variance-stopped-thresholds",
        type=parse_number_list,
        default=DEFAULT_VARIANCE_STOPPED,
        metavar="VALUES",
    )
    parser.add_argument(
        "--mean-moving-thresholds",
        type=parse_number_list,
        default=DEFAULT_MEAN_MOVING,
        metavar="VALUES",
    )
    parser.add_argument(
        "--mean-stopped-thresholds",
        type=parse_number_list,
        default=DEFAULT_MEAN_STOPPED,
        metavar="VALUES",
    )
    parser.add_argument(
        "--moving-durations",
        type=parse_number_list,
        default=DEFAULT_MOVING_DURATIONS,
        metavar="VALUES",
    )
    parser.add_argument(
        "--stopped-durations",
        type=parse_number_list,
        default=DEFAULT_STOPPED_DURATIONS,
        metavar="VALUES",
    )
    return parser.parse_args(arguments)


def main(arguments: Sequence[str] | None = None) -> int:
    options = parse_arguments(arguments if arguments is not None else sys.argv[1:])
    configuration = DetectorConfiguration(
        variance_window=options.window_seconds,
    )
    try:
        recordings = [
            load_recording(path)
            for path in input_paths(options.paths)
        ]
        variance_candidates = build_candidates(
            "variance",
            options.variance_moving_thresholds,
            options.variance_stopped_thresholds,
            options.moving_durations,
            options.stopped_durations,
        )
        mean_candidates = build_candidates(
            "mean_magnitude",
            options.mean_moving_thresholds,
            options.mean_stopped_thresholds,
            options.moving_durations,
            options.stopped_durations,
        )
        report = tune(
            recordings,
            configuration,
            variance_candidates,
            mean_candidates,
            event_tolerance=options.event_tolerance,
            state_edge_exclusion=options.state_edge_exclusion,
            beta=options.beta,
        )
    except (OSError, RecordingError, ValueError) as error:
        print(f"error: {error}", file=sys.stderr)
        return 2

    if options.format == "json":
        print(json.dumps(asdict(report), indent=2, sort_keys=True))
    else:
        print(markdown_report(report), end="")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
