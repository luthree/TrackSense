//
//  Thresholds.swift
//  TrackSense
//
//  Copyright 2026 luthree
//  Licensed under the Apache License, Version 2.0. See LICENSE for the full text.
//

import Foundation

/// Every magic number the sensing pipeline uses, in one place, so they can later be
/// exposed as a settings screen.
///
/// - Important: **The classification parameters below are provisional.** They are the
///   strongest fit-all candidate from four recorded rides, not release-ready values.
///   Leave-one-ride-out validation still produced too many missed and false arrivals, so
///   they exist to improve the next field recordings, not to claim detection accuracy
///   (see CLAUDE.md § Current work, step 5).
enum Thresholds {

    // MARK: - Sensing

    /// Sensor sample rate, in Hz.
    static let sampleRate: Double = 50

    static var sampleInterval: TimeInterval { 1 / sampleRate }

    /// Length of the sliding window used for the variance feature, in seconds.
    static let varianceWindow: TimeInterval = 1.0

    /// The same window expressed in samples (~50).
    static var varianceWindowSize: Int { Int((sampleRate * varianceWindow).rounded()) }

    // MARK: - Classification (PROVISIONAL: 4 RIDES)

    /// Variance of |userAcceleration| (g²) at or above which the carriage reads as moving.
    static let movingVariance: Double = 0.00030

    /// Variance at or below which it reads as stopped.
    ///
    /// Deliberately lower than `movingVariance`: the gap between the two is hysteresis.
    /// Inside the gap the state is held, so a signal sitting on the boundary cannot flip
    /// the state machine 50 times a second.
    static let stoppedVariance: Double = 0.00018

    /// How long a candidate state has to hold before the state machine accepts it.
    ///
    /// This is debouncing, not dwell-time filtering — it rejects momentary spikes, and
    /// makes no attempt to tell a station from a signal stop. That distinction waits for
    /// real data (CLAUDE.md § Current work, step 3).
    static let minimumMovingDuration: TimeInterval = 5.0
    static let minimumStoppedDuration: TimeInterval = 2.0

    // MARK: - Continuity

    /// A gap between consecutive samples larger than this means CoreMotion stopped
    /// delivering — in practice, the app was suspended. The variance window is restarted
    /// rather than allowed to straddle the gap.
    ///
    /// Comfortably above one sample interval (0.02 s) so ordinary scheduling jitter does
    /// not trip it, well below the window length so a real gap always does.
    static let maximumSampleGap: TimeInterval = 0.5

    /// How long `beginBackgroundTask` realistically buys once the app is backgrounded.
    /// Used as the Live Activity's stale date, so the Dynamic Island marks itself
    /// out of date on its own if the app never comes back.
    static let backgroundSensingGrace: TimeInterval = 30

    /// How long the arrival alert stays on screen before the Live Activity is retired.
    /// Long enough to be noticed, read, and acted on while standing up to leave.
    static let arrivalLingerDuration: TimeInterval = 60

    /// How long after the "one stop left" alert its three taps follow.
    ///
    /// iOS vibrates for its own alert, and that vibration is identical for this moment and
    /// for arrival — `AlertConfiguration` exposes `sound` and nothing else — so the taps
    /// are the only thing telling the two apart, and they have to be felt as three rather
    /// than smeared into the buzz.
    ///
    /// Tuned by hand, because **nothing reports when a system haptic ends**: ActivityKit
    /// has no completion for the alert, and Core Haptics only observes players this app
    /// owns.
    ///
    /// Half a second reads as an aftershock — close enough to belong to the alert, late
    /// enough to be counted. It felt like two taps at this delay once, but that was the
    /// generator being built cold and losing its first pulse, not the buzz swallowing it;
    /// with `Haptics` holding a prepared generator the same delay lands all three. 1.2 s
    /// was tried after that and reads as a second, unrelated event.
    static let finalApproachTapsDelay: TimeInterval = 0.5

    // MARK: - Display

    /// Chart refresh rate, in Hz. Deliberately far below `sampleRate`: republishing 50
    /// times a second drops frames.
    static let displayRefreshRate: Double = 12.5

    /// How many raw samples collapse into one point on the waveform.
    static var displayDownsampleFactor: Int {
        max(1, Int((sampleRate / displayRefreshRate).rounded()))
    }

    /// How much history the live waveform shows, in seconds.
    static let displayWindow: TimeInterval = 10

    static var displayPointCount: Int { Int((displayRefreshRate * displayWindow).rounded()) }
}
