//
//  TripSession.swift
//  TrackSense
//
//  Copyright 2026 luthree
//  Licensed under the Apache License, Version 2.0. See LICENSE for the full text.
//

import Combine
import Foundation

/// Ties the sensing layer to the trip counter, the Live Activity, and the app lifecycle.
///
/// `MotionRecorder` deliberately knows nothing about trips, and the view layer
/// deliberately holds no counting logic — this is the one place they meet.
final class TripSession: ObservableObject {

    enum Phase: Equatable {
        /// No trip yet: the home screen is asking how many stops.
        case setup
        case running
        /// Recording finished — the summary and the CSV export stay available.
        case finished
    }

    let recorder = MotionRecorder()

    @Published private(set) var phase: Phase = .setup
    @Published private(set) var trip: Trip?
    /// Mirror of the detector's state, republished here rather than read off the recorder.
    ///
    /// Views that only need the state — the progress card's tint — would otherwise have
    /// to observe `MotionRecorder`, and that invalidates on every waveform republish at
    /// 12.5 Hz. This changes a handful of times per ride.
    @Published private(set) var motionState: MotionState = .unknown
    /// True when a trip started but the Live Activity could not: usually because the
    /// user has them switched off in Settings. The trip itself is unaffected.
    @Published private(set) var liveActivityUnavailable = false
    /// Whether counting survives the passenger leaving the app. `.limited` is a real
    /// degradation and the home screen says so.
    @Published private(set) var backgroundMode: BackgroundContinuation.Mode = .limited

    private let liveActivity = LiveActivityController()
    private let background = BackgroundContinuation()
    private let feedback = ArrivalFeedback()
    private var cancellables = Set<AnyCancellable>()
    private var lastArrivalCount = 0
    private var isInBackground = false

    init() {
        recorder.$arrivalCount
            .removeDuplicates()
            .sink { [weak self] count in self?.handleArrivals(upTo: count) }
            .store(in: &cancellables)

        recorder.$state
            .removeDuplicates()
            .sink { [weak self] state in self?.handleStateChange(state) }
            .store(in: &cancellables)

        background.onModeChanged = { [weak self] mode in
            EventLog.shared.log(.background, "Mode → \(mode == .continuous ? "continuous" : "limited")")
            self?.backgroundMode = mode
            self?.refreshLiveActivity()
        }
        background.onEnteredBackground = { [weak self] in
            self?.isInBackground = true
            self?.recorder.setDisplayUpdatesEnabled(false)
            self?.refreshLiveActivity()
        }
        background.onReturnedToForeground = { [weak self] in
            self?.isInBackground = false
            self?.recorder.setDisplayUpdatesEnabled(true)
            self?.refreshLiveActivity()
        }
    }

    // MARK: - Control

    func startTrip(destination: String, totalStops: Int) {
        let trimmed = destination.trimmingCharacters(in: .whitespacesAndNewlines)
        let newTrip = Trip(destination: trimmed, totalStops: totalStops)

        lastArrivalCount = 0
        // Raw samples exist to be calibrated against, which is a developer activity. With
        // the developer options locked there is nobody to export them to.
        recorder.start(retainingSamples: DeveloperSettings.shared.isUnlocked)
        guard recorder.isRecording else { return } // `recorder.issue` explains why

        trip = newTrip
        phase = .running
        EventLog.shared.log(.trip, "Trip started, \(totalStops) stops")

        background.start()

        guard AppSettings.shared.arrivalAlertEnabled else {
            // Switched off deliberately, so this is not the "unavailable" case — the home
            // screen's notice is about iOS refusing, not about the passenger choosing.
            liveActivityUnavailable = false
            EventLog.shared.log(.activity, "Arrival alert off in settings")
            return
        }

        liveActivityUnavailable = !liveActivity.start(trip: newTrip, motion: .unknown)
        EventLog.shared.log(
            .activity,
            liveActivityUnavailable ? "Live Activity could not start" : "Live Activity started"
        )
    }

    func endTrip() {
        guard phase == .running else { return }
        EventLog.shared.log(.trip, "Trip ended by hand")
        finish(motion: recorder.state)
    }

    /// Clears the finished trip and returns the home screen to the stop picker.
    func reset() {
        endTrip() // no-op unless the trip is still running
        // A finished trip's activity is deliberately left on screen for a while, so
        // asking for a new one has to take it down explicitly — otherwise the Dynamic
        // Island keeps showing a count for a journey that is over.
        liveActivity.dismissAll()
        trip = nil
        phase = .setup
    }

    /// Developer action: counts a stop as though the detector had seen one.
    ///
    /// Exercises the entire downstream chain — counter, Live Activity, arrival haptic,
    /// Dynamic Island expansion — without needing a train. It is the only way to check
    /// any of that at a desk.
    func simulateStop() {
        countStops(1, simulated: true)
    }

    // MARK: - Counting

    private func handleArrivals(upTo count: Int) {
        defer { lastArrivalCount = count }
        guard count > lastArrivalCount else { return }
        countStops(count - lastArrivalCount)
    }

    private func countStops(_ count: Int, simulated: Bool = false) {
        guard count > 0, phase == .running, var trip else { return }

        trip.advance(by: count)
        self.trip = trip
        EventLog.shared.log(
            .trip,
            "\(simulated ? "Simulated" : "Detected") stop → \(trip.stopsPassed)/\(trip.totalStops)"
        )

        if trip.hasArrived {
            finish(motion: .stopped, announcingArrival: true)
        } else {
            // One stop out is the last chance to warm up the Taptic Engine before the
            // alert has to fire on time.
            if trip.stopsLeft == 1 { feedback.prepare() }
            liveActivity.update(trip: trip, motion: recorder.state, staleDate: staleDate)
        }
    }

    private func handleStateChange(_ state: MotionState) {
        motionState = state
        guard phase == .running, let trip else { return }
        EventLog.shared.log(.detector, "State → \(state.csvValue)")
        liveActivity.update(trip: trip, motion: state, staleDate: staleDate)
    }

    // MARK: - Lifecycle

    /// - Parameter announcingArrival: true only when the passenger reached their stop.
    ///   A trip ended by hand should not buzz — they already know where they are.
    private func finish(motion: MotionState, announcingArrival: Bool = false) {
        recorder.stop()
        background.stop()
        isInBackground = false

        // Saved here rather than on demand: the ride is over, and a calibration recording
        // that only exists until the app is reopened is worth nothing. No-op when nothing
        // was retained.
        RecordingStore.shared.save(recorder.makeCSVFile())

        if announcingArrival, let trip {
            EventLog.shared.log(.trip, "Arrived, alerting")
            // Two halves of one alert. The Live Activity's is the one that matters — it
            // fires with the screen off — but the Dynamic Island is not visible over a
            // full-screen app, so the in-app haptic covers that case. Both are already
            // gated on the same setting: with it off there is no activity to alert
            // through, and `ArrivalFeedback` checks it too.
            feedback.arrived()
            liveActivity.announceArrival(trip: trip)
        } else {
            liveActivity.end(trip: trip, motion: motion)
        }

        phase = .finished
    }

    private func refreshLiveActivity() {
        guard phase == .running, let trip else { return }
        liveActivity.update(trip: trip, motion: recorder.state, staleDate: staleDate)
    }

    /// When the figures stop being observations.
    ///
    /// In `.continuous` mode, never — the app goes on sensing in the background, which is
    /// the whole point. In `.limited` mode the figures are only good for as long as the
    /// background task lasts, and WidgetKit is told the date in advance precisely because
    /// the app will not be alive to say so afterwards.
    private var staleDate: Date? {
        guard isInBackground, backgroundMode == .limited else { return nil }
        return Date().addingTimeInterval(Thresholds.backgroundSensingGrace)
    }
}
