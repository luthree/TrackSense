# Copyright 2026 luthree
# Licensed under the Apache License, Version 2.0. See LICENSE for the full text.

from __future__ import annotations

import sys
import unittest
from pathlib import Path


sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from evaluate import (  # noqa: E402
    DetectorConfiguration,
    Sample,
    aggregate_state_metrics,
    arrival_times,
    ground_truth_states,
    mark_sequence_issues,
    match_events,
    replay_states,
    rolling_feature_values,
    state_metrics,
)


def sample(
    timestamp: float,
    magnitude: float,
    state: str = "unknown",
    mark: str = "",
) -> Sample:
    return Sample(
        timestamp=timestamp,
        magnitude=magnitude,
        recorded_variance=0.0,
        recorded_state=state,
        mark=mark,
    )


class ReplayTests(unittest.TestCase):
    def test_mean_magnitude_feature_is_causal_and_resets_after_gap(self) -> None:
        samples = (
            sample(0.0, 1.0),
            sample(0.1, 3.0),
            sample(0.2, 5.0),
            sample(1.0, 7.0),
            sample(1.1, 9.0),
        )

        values = rolling_feature_values(
            samples,
            feature="mean_magnitude",
            window_size=2,
            maximum_sample_gap=0.5,
        )

        self.assertEqual(values, (None, 2.0, 4.0, None, 8.0))

    def test_initial_unknown_to_stopped_is_not_an_arrival(self) -> None:
        samples = tuple(sample(index * 0.1, 0.0) for index in range(30))
        configuration = DetectorConfiguration(
            sample_rate=10,
            variance_window=0.5,
            moving_variance=0.01,
            stopped_variance=0.001,
            minimum_moving_duration=0.2,
            minimum_stopped_duration=0.3,
        )

        states = replay_states(samples, configuration)

        self.assertEqual(arrival_times(samples, states), [])
        self.assertEqual(states[-1], "stopped")

    def test_replay_reports_one_moving_to_stopped_arrival(self) -> None:
        magnitudes = (
            [0.0] * 15
            + [0.0, 0.4] * 15
            + [0.0] * 20
        )
        samples = tuple(
            sample(index * 0.1, magnitude)
            for index, magnitude in enumerate(magnitudes)
        )
        configuration = DetectorConfiguration(
            sample_rate=10,
            variance_window=0.5,
            moving_variance=0.01,
            stopped_variance=0.001,
            minimum_moving_duration=0.2,
            minimum_stopped_duration=0.3,
        )

        states = replay_states(samples, configuration)
        arrivals = arrival_times(samples, states)

        self.assertIn("moving", states)
        self.assertEqual(len(arrivals), 1)
        self.assertGreater(arrivals[0], 4.0)

    def test_delivery_gap_resets_state_without_creating_arrival(self) -> None:
        timestamps = [index * 0.1 for index in range(25)]
        timestamps += [5.0 + index * 0.1 for index in range(20)]
        magnitudes = [0.0, 0.4] * 12 + [0.0]
        magnitudes += [0.0] * 20
        samples = tuple(
            sample(timestamp, magnitude)
            for timestamp, magnitude in zip(timestamps, magnitudes)
        )
        configuration = DetectorConfiguration(
            sample_rate=10,
            variance_window=0.5,
            moving_variance=0.01,
            stopped_variance=0.001,
            minimum_moving_duration=0.2,
            minimum_stopped_duration=0.3,
            maximum_sample_gap=0.5,
        )

        states = replay_states(samples, configuration)

        self.assertEqual(arrival_times(samples, states), [])


class MetricsTests(unittest.TestCase):
    def test_event_matching_is_one_to_one(self) -> None:
        metrics = match_events(
            expected=[10.0, 20.0],
            predicted=[9.0, 10.5, 25.0],
            tolerance=2.0,
        )

        self.assertEqual(metrics.true_positives, 1)
        self.assertEqual(metrics.false_positives, 2)
        self.assertEqual(metrics.false_negatives, 1)
        self.assertEqual(metrics.delays_seconds, (0.5,))

    def test_ground_truth_uses_marks_as_events_and_excludes_edges(self) -> None:
        samples = tuple(
            sample(
                index,
                0.0,
                mark={0: "depart", 10: "stop", 20: "depart"}.get(index, ""),
            )
            for index in range(21)
        )

        truth = ground_truth_states(samples, edge_exclusion=2.0)
        metrics = state_metrics(
            truth,
            tuple(
                "moving" if expected == "moving" else "stopped"
                for expected in truth
            ),
        )

        self.assertEqual(truth[1], None)
        self.assertEqual(truth[2], "moving")
        self.assertEqual(truth[8], "moving")
        self.assertEqual(truth[9], None)
        self.assertEqual(truth[12], "stopped")
        self.assertEqual(metrics.balanced_accuracy, 1.0)

    def test_braking_mark_labels_moving_and_preserves_its_edge_exclusion(self) -> None:
        samples = tuple(
            sample(
                index,
                0.0,
                mark={0: "depart", 10: "braking", 20: "stop"}.get(index, ""),
            )
            for index in range(21)
        )

        truth = ground_truth_states(samples, edge_exclusion=2.0)

        self.assertEqual(truth[5], "moving")
        self.assertIsNone(truth[10])
        self.assertEqual(truth[15], "moving")

    def test_repeated_marks_are_reported_not_silently_corrected(self) -> None:
        issues = mark_sequence_issues(
            [(1.0, "depart"), (2.0, "depart"), (3.0, "stop")]
        )

        self.assertEqual(len(issues), 1)
        self.assertIn("2.000", issues[0])

    def test_unpaired_final_departure_is_reported(self) -> None:
        issues = mark_sequence_issues(
            [(1.0, "depart"), (2.0, "stop"), (3.0, "depart")]
        )

        self.assertEqual(len(issues), 1)
        self.assertIn("no following 'stop'", issues[0])

    def test_aggregate_state_recall_uses_each_class_denominator(self) -> None:
        first = state_metrics(
            truth=("moving", "stopped", "stopped", "stopped"),
            predicted=("moving", "stopped", "stopped", "stopped"),
        )
        second = state_metrics(
            truth=("moving", "moving", "moving", "stopped"),
            predicted=("stopped", "stopped", "stopped", "moving"),
        )

        aggregate = aggregate_state_metrics((first, second))

        self.assertEqual(aggregate.moving_samples, 4)
        self.assertEqual(aggregate.moving_correct, 1)
        self.assertEqual(aggregate.stopped_samples, 4)
        self.assertEqual(aggregate.stopped_correct, 3)
        self.assertEqual(aggregate.moving_recall, 0.25)
        self.assertEqual(aggregate.stopped_recall, 0.75)
        self.assertEqual(aggregate.balanced_accuracy, 0.5)


if __name__ == "__main__":
    unittest.main()
