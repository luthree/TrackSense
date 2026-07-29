# Copyright 2026 luthree
# Licensed under the Apache License, Version 2.0. See LICENSE for the full text.

from __future__ import annotations

import sys
import unittest
from pathlib import Path


sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from evaluate import match_events, state_metrics  # noqa: E402
from tune import (  # noqa: E402
    Candidate,
    CandidateResult,
    RideResult,
    build_candidates,
    cross_validate,
    f_beta,
    select_candidate,
)


def ride_result(
    filename: str,
    expected: list[float],
    predicted: list[float],
) -> RideResult:
    return RideResult(
        filename=filename,
        duration_hours=1.0,
        arrivals=match_events(expected, predicted, tolerance=0.5),
        states=state_metrics(
            truth=("moving", "stopped"),
            predicted=("moving", "stopped"),
        ),
    )


class CandidateTests(unittest.TestCase):
    def test_candidate_grid_rejects_non_hysteretic_pairs(self) -> None:
        with self.assertRaisesRegex(ValueError, "no valid hysteresis pair"):
            build_candidates(
                "variance",
                moving_thresholds=(0.1,),
                stopped_thresholds=(0.1, 0.2),
                moving_durations=(2.0,),
                stopped_durations=(3.0,),
            )

    def test_candidate_grid_is_unique_and_deterministic(self) -> None:
        candidates = build_candidates(
            "variance",
            moving_thresholds=(0.2, 0.1, 0.2),
            stopped_thresholds=(0.05,),
            moving_durations=(2.0,),
            stopped_durations=(3.0,),
        )

        self.assertEqual(
            [candidate.moving_threshold for candidate in candidates],
            [0.1, 0.2],
        )

    def test_f_beta_weights_precision_more_than_recall(self) -> None:
        high_precision = match_events(
            expected=[1.0, 2.0, 3.0, 4.0],
            predicted=[1.0, 2.0],
            tolerance=0.1,
        )
        high_recall = match_events(
            expected=[1.0, 2.0],
            predicted=[1.0, 2.0, 3.0, 4.0],
            tolerance=0.1,
        )

        self.assertGreater(f_beta(high_precision, 0.5), f_beta(high_recall, 0.5))


class CrossValidationTests(unittest.TestCase):
    def setUp(self) -> None:
        self.first = Candidate("variance", 0.2, 0.1, 2.0, 3.0)
        self.second = Candidate("variance", 0.3, 0.1, 2.0, 3.0)
        expected = [1.0, 2.0]
        self.results = (
            CandidateResult(
                candidate=self.first,
                rides=(
                    ride_result("a.csv", expected, [1.0, 2.0]),
                    ride_result("b.csv", expected, [1.0, 2.0]),
                    ride_result("c.csv", expected, []),
                ),
            ),
            CandidateResult(
                candidate=self.second,
                rides=(
                    ride_result("a.csv", expected, []),
                    ride_result("b.csv", expected, []),
                    ride_result("c.csv", expected, [1.0, 2.0]),
                ),
            ),
        )

    def test_selection_uses_only_named_training_rides(self) -> None:
        selected, _ = select_candidate(
            self.results,
            filenames={"a.csv", "b.csv"},
            beta=0.5,
        )

        self.assertEqual(selected.candidate, self.first)

    def test_held_out_ride_cannot_influence_selection(self) -> None:
        folds = cross_validate(self.results, beta=0.5)
        c_fold = next(fold for fold in folds if fold.held_out == "c.csv")

        self.assertEqual(c_fold.candidate, self.first)
        self.assertEqual(c_fold.validation.arrivals.true_positives, 0)
        self.assertEqual(c_fold.validation.arrivals.false_negatives, 2)


if __name__ == "__main__":
    unittest.main()
