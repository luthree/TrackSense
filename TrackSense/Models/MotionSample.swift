//
//  MotionSample.swift
//  TrackSense
//
//  Copyright 2026 luthree
//  Licensed under the Apache License, Version 2.0. See LICENSE for the full text.
//

import Foundation

/// One `CMDeviceMotion` reading, including the orientation reference needed to make its
/// acceleration useful across phone placements.
struct MotionSample: Sendable {
    /// Seconds since the current recording session started, not since device boot.
    let timestamp: TimeInterval
    let x: Double
    let y: Double
    let z: Double
    /// `sqrt(x² + y² + z²)` — the single feature the state machine runs on.
    let magnitude: Double
    /// Gravity in device coordinates, in g. It is retained so future analysis can audit
    /// the projection rather than trusting a feature whose inputs were discarded.
    let gravityX: Double
    let gravityY: Double
    let gravityZ: Double
    /// Rotation rate in device coordinates, in rad/s.
    let rotationRateX: Double
    let rotationRateY: Double
    let rotationRateZ: Double
    /// Attitude quaternion from CoreMotion's sensor fusion. Unlike roll/pitch/yaw it has
    /// no Euler-angle discontinuity, so it is the form retained for later sequence work.
    let attitudeQuaternionX: Double
    let attitudeQuaternionY: Double
    let attitudeQuaternionZ: Double
    let attitudeQuaternionW: Double
    /// Calibrated magnetic field in microteslas. It is recorded as raw context only;
    /// neither it nor any heading derived from it participates in arrival detection.
    let magneticFieldX: Double
    let magneticFieldY: Double
    let magneticFieldZ: Double
    /// `CMMagneticFieldCalibrationAccuracy.rawValue` at this sample (−1 through 3).
    let magneticFieldCalibrationAccuracy: Int
    /// Signed user acceleration projected onto the normalized gravity vector, in g.
    /// Positive is in the direction gravity points in device coordinates.
    let verticalAcceleration: Double
    /// Magnitude of the user acceleration left after the gravity-axis projection, in g.
    let horizontalAcceleration: Double
    /// `sqrt(rotation_rate_x² + rotation_rate_y² + rotation_rate_z²)`, in rad/s.
    let rotationRateMagnitude: Double

    init(
        timestamp: TimeInterval,
        x: Double,
        y: Double,
        z: Double,
        gravityX: Double,
        gravityY: Double,
        gravityZ: Double,
        rotationRateX: Double,
        rotationRateY: Double,
        rotationRateZ: Double,
        attitudeQuaternionX: Double,
        attitudeQuaternionY: Double,
        attitudeQuaternionZ: Double,
        attitudeQuaternionW: Double,
        magneticFieldX: Double,
        magneticFieldY: Double,
        magneticFieldZ: Double,
        magneticFieldCalibrationAccuracy: Int
    ) {
        self.timestamp = timestamp
        self.x = x
        self.y = y
        self.z = z
        self.magnitude = (x * x + y * y + z * z).squareRoot()
        self.gravityX = gravityX
        self.gravityY = gravityY
        self.gravityZ = gravityZ
        self.rotationRateX = rotationRateX
        self.rotationRateY = rotationRateY
        self.rotationRateZ = rotationRateZ
        self.attitudeQuaternionX = attitudeQuaternionX
        self.attitudeQuaternionY = attitudeQuaternionY
        self.attitudeQuaternionZ = attitudeQuaternionZ
        self.attitudeQuaternionW = attitudeQuaternionW
        self.magneticFieldX = magneticFieldX
        self.magneticFieldY = magneticFieldY
        self.magneticFieldZ = magneticFieldZ
        self.magneticFieldCalibrationAccuracy = magneticFieldCalibrationAccuracy

        let gravityMagnitude = (gravityX * gravityX + gravityY * gravityY + gravityZ * gravityZ).squareRoot()
        guard gravityMagnitude > .ulpOfOne else {
            // CoreMotion normally supplies a near-1 g vector. Keeping a defined value
            // nevertheless makes a malformed sensor sample visible in the CSV without
            // introducing NaN values that would poison downstream tooling.
            self.verticalAcceleration = 0
            self.horizontalAcceleration = self.magnitude
            self.rotationRateMagnitude = (rotationRateX * rotationRateX + rotationRateY * rotationRateY + rotationRateZ * rotationRateZ).squareRoot()
            return
        }

        let normalizedGravityX = gravityX / gravityMagnitude
        let normalizedGravityY = gravityY / gravityMagnitude
        let normalizedGravityZ = gravityZ / gravityMagnitude
        let vertical = x * normalizedGravityX + y * normalizedGravityY + z * normalizedGravityZ
        let horizontalX = x - vertical * normalizedGravityX
        let horizontalY = y - vertical * normalizedGravityY
        let horizontalZ = z - vertical * normalizedGravityZ
        self.verticalAcceleration = vertical
        self.horizontalAcceleration = (horizontalX * horizontalX + horizontalY * horizontalY + horizontalZ * horizontalZ).squareRoot()
        self.rotationRateMagnitude = (rotationRateX * rotationRateX + rotationRateY * rotationRateY + rotationRateZ * rotationRateZ).squareRoot()
    }
}

/// What actually happened, according to a person watching out of the window.
///
/// The detector's `state` is a provisional classification; this is the answer it is
/// supposed to arrive at. Recording both in the same file is the whole point — a row
/// where they disagree is evidence that the detector still needs work.
///
/// Marks are events, not a state: they land on a single sample and the rows around them
/// carry nothing. Nothing here tracks whether departures and stops alternate, because a
/// person pressing a button on a moving train will double-press, miss one, and correct
/// themselves, and a recording that silently dropped the extras would be hiding exactly
/// the uncertainty the calibration has to account for.
enum GroundTruthMark: String, Sendable {
    case departed = "depart"
    case braking = "braking"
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
