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

/// A sample plus what `StateDetector` made of it at the moment it arrived.
///
/// This — not `MotionSample` — is what gets exported, because calibration needs to see
/// the classification the thresholds produced, not just the raw signal.
struct ClassifiedSample: Sendable {
    let sample: MotionSample
    /// Sliding-window variance at this sample. Zero until the window has filled.
    let variance: Double
    let state: MotionState
}

/// One point on the live waveform: a bucket of raw samples reduced to a single value.
///
/// Deliberately separate from `MotionSample` — the chart never sees sensor-rate data.
struct DisplayPoint: Identifiable, Sendable {
    let id: Int
    let time: TimeInterval
    let magnitude: Double
}
