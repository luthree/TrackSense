//
//  MotionSample.swift
//  TrackSense
//
//  Copyright 2026 luthree
//  Licensed under the Apache License, Version 2.0. See LICENSE for the full text.
//

import Foundation

/// One accelerometer reading, with gravity already removed by `CMMotionManager.deviceMotion`.
struct MotionSample: Sendable {
    /// Seconds since the current recording session started, not since device boot.
    let timestamp: TimeInterval
    let x: Double
    let y: Double
    let z: Double
    /// `sqrt(x² + y² + z²)` — the single feature the state machine runs on.
    let magnitude: Double

    init(timestamp: TimeInterval, x: Double, y: Double, z: Double) {
        self.timestamp = timestamp
        self.x = x
        self.y = y
        self.z = z
        self.magnitude = (x * x + y * y + z * z).squareRoot()
    }
}

/// What actually happened, according to a person watching out of the window.
///
/// The detector's `state` is a guess produced by uncalibrated thresholds; this is the
/// answer it is supposed to arrive at. Recording both in the same file is the whole point
/// — a row where they disagree is a threshold that needs moving.
///
/// Marks are events, not a state: they land on a single sample and the rows around them
/// carry nothing. Nothing here tracks whether departures and stops alternate, because a
/// person pressing a button on a moving train will double-press, miss one, and correct
/// themselves, and a recording that silently dropped the extras would be hiding exactly
/// the uncertainty the calibration has to account for.
enum GroundTruthMark: String, Sendable {
    case departed = "depart"
    case stopped = "stop"
}

/// A sample plus what `StateDetector` made of it at the moment it arrived.
///
/// This — not `MotionSample` — is what gets exported, because calibration needs to see
/// the classification the thresholds produced, not just the raw signal.
struct ClassifiedSample: Sendable {
    let sample: MotionSample
    /// Sliding-window variance at this sample. Zero until the window has filled.
    let variance: Double
    let state: MotionState
    /// Set on the one sample that a button press landed on. `nil` on every other row.
    let mark: GroundTruthMark?

    init(
        sample: MotionSample,
        variance: Double,
        state: MotionState,
        mark: GroundTruthMark? = nil
    ) {
        self.sample = sample
        self.variance = variance
        self.state = state
        self.mark = mark
    }
}

/// One point on the live waveform: a bucket of raw samples reduced to a single value.
///
/// Deliberately separate from `MotionSample` — the chart never sees sensor-rate data.
struct DisplayPoint: Identifiable, Sendable {
    let id: Int
    let time: TimeInterval
    let magnitude: Double
}
