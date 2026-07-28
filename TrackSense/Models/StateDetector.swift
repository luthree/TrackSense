//
//  StateDetector.swift
//  TrackSense
//
//  Copyright 2026 luthree
//  Licensed under the Apache License, Version 2.0. See LICENSE for the full text.
//

import Foundation

/// What the carriage is doing, as far as the accelerometer can tell.
enum MotionState: Sendable {
    /// Not enough data yet — the variance window has not filled.
    case unknown
    case moving
    case stopped

    /// Stable, machine-readable form for the CSV. Never localized: this column is data.
    var csvValue: String {
        switch self {
        case .unknown: return "unknown"
        case .moving: return "moving"
        case .stopped: return "stopped"
        }
    }
}

/// Sliding-window variance of |userAcceleration| → moving / stopped.
///
/// Implements CLAUDE.md § Core technical approach, plus two things that section does not
/// specify but that 50 Hz data makes unavoidable: hysteresis between the two thresholds,
/// and a minimum duration before a candidate state is accepted. Without them a single
/// threshold chatters on every sample that grazes the boundary.
///
/// Not thread safe by design — `process(_:)` is only ever called from the one queue that
/// receives CoreMotion updates.
final class StateDetector {

    struct Result {
        let state: MotionState
        let variance: Double
        /// True on exactly the sample where a moving → stopped transition is accepted.
        /// One arrival event.
        let didArrive: Bool
    }

    private(set) var state: MotionState = .unknown

    // Ring buffer plus running sums, so variance is O(1) per sample rather than O(window).
    private var window: [Double]
    private var head = 0
    private var filled = 0
    private var sum = 0.0
    private var sumOfSquares = 0.0

    // The state the signal currently looks like, and since when. Distinct from `state`,
    // which only moves once the candidate has held long enough.
    private var candidate: MotionState = .unknown
    private var candidateSince: TimeInterval = 0

    init(windowSize: Int = Thresholds.varianceWindowSize) {
        window = Array(repeating: 0, count: max(1, windowSize))
    }

    func reset() {
        for index in window.indices { window[index] = 0 }
        head = 0
        filled = 0
        sum = 0
        sumOfSquares = 0
        state = .unknown
        candidate = .unknown
        candidateSince = 0
    }

    func process(_ sample: MotionSample) -> Result {
        push(sample.magnitude)

        guard filled == window.count else {
            return Result(state: state, variance: 0, didArrive: false)
        }

        let count = Double(filled)
        let mean = sum / count
        // Clamped: the running-sums form can land a hair below zero on constant input.
        let variance = max(0, sumOfSquares / count - mean * mean)

        let observed: MotionState
        if variance >= Thresholds.movingVariance {
            observed = .moving
        } else if variance <= Thresholds.stoppedVariance {
            observed = .stopped
        } else {
            observed = state // inside the hysteresis band — hold whatever we had
        }

        if observed != candidate {
            candidate = observed
            candidateSince = sample.timestamp
        }

        var didArrive = false
        if candidate != state, sample.timestamp - candidateSince >= requiredHold(for: candidate) {
            didArrive = (state == .moving && candidate == .stopped)
            state = candidate
        }

        return Result(state: state, variance: variance, didArrive: didArrive)
    }

    private func requiredHold(for candidate: MotionState) -> TimeInterval {
        switch candidate {
        case .moving: return Thresholds.minimumMovingDuration
        case .stopped: return Thresholds.minimumStoppedDuration
        case .unknown: return .infinity // never transition back into "no data"
        }
    }

    private func push(_ value: Double) {
        if filled == window.count {
            let evicted = window[head]
            sum -= evicted
            sumOfSquares -= evicted * evicted
        } else {
            filled += 1
        }

        window[head] = value
        sum += value
        sumOfSquares += value * value
        head = (head + 1) % window.count

        // Rebuild the sums exactly once per wrap. Amortized O(1), and it stops the
        // add/subtract cycle from accumulating rounding error over a long recording.
        if head == 0, filled == window.count {
            sum = 0
            sumOfSquares = 0
            for element in window {
                sum += element
                sumOfSquares += element * element
            }
        }
    }
}
