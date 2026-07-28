//
//  LiveActivityController.swift
//  TrackSense
//
//  Copyright 2026 luthree
//  Licensed under the Apache License, Version 2.0. See LICENSE for the full text.
//

import ActivityKit
import Foundation

/// Wraps ActivityKit so nothing else in the app has to know `Activity<_>` exists.
///
/// Updates are pushed locally from the app process — there is no push token and no
/// server, which matters here: the whole point of the project is that it works with no
/// network. That also means the Live Activity only advances while the app is alive to
/// observe arrivals; background execution is a separate, unsolved problem
/// (CLAUDE.md § Current work, step 0).
final class LiveActivityController {

    private var activity: Activity<TripActivityAttributes>?

    /// False when the user has turned Live Activities off for this app in Settings.
    var areActivitiesEnabled: Bool {
        ActivityAuthorizationInfo().areActivitiesEnabled
    }

    var isActive: Bool { activity != nil }

    @discardableResult
    func start(trip: Trip, motion: MotionState) -> Bool {
        guard areActivitiesEnabled, activity == nil else { return false }

        let attributes = TripActivityAttributes(
            destination: trip.destination,
            totalStops: trip.totalStops
        )
        let content = ActivityContent(state: Self.state(for: trip, motion: motion), staleDate: nil)

        do {
            activity = try Activity<TripActivityAttributes>.request(
                attributes: attributes,
                content: content,
                pushType: nil
            )
            return true
        } catch {
            activity = nil
            return false
        }
    }

    /// - Parameter staleDate: when the shown figures should stop being presented as
    ///   current. `nil` while the app is frontmost and sensing is live. Set on the way
    ///   into the background so that WidgetKit flips the presentation to stale *by
    ///   itself* — the app cannot rely on getting a chance to say so once suspended.
    func update(trip: Trip, motion: MotionState, staleDate: Date? = nil) {
        guard let activity else { return }
        let content = ActivityContent(
            state: Self.state(for: trip, motion: motion),
            staleDate: staleDate
        )
        Task { await activity.update(content) }
    }

    /// Warns that the next stop is the passenger's, and leaves the activity running.
    ///
    /// Same mechanism as `announceArrival(trip:)` — an `update` carrying an
    /// `AlertConfiguration` is the only way to make iOS expand the Dynamic Island — but
    /// deliberately *not* the same ending. The ride is not over, so the activity stays up
    /// and keeps counting; only the alert is spent.
    ///
    /// This is the alert that is actually useful. By the time "you have arrived" fires the
    /// doors are already open, and a passenger who has to stand up, gather a bag and cross
    /// a carriage needed to know one stop earlier.
    func announceFinalApproach(trip: Trip, motion: MotionState) {
        guard let activity else { return }

        let content = ActivityContent(state: Self.state(for: trip, motion: motion), staleDate: nil)
        let alert = AlertConfiguration(
            title: "One stop left",
            body: "Get off at the next stop",
            sound: .default
        )
        Task { await activity.update(content, alertConfiguration: alert) }
    }

    /// Announces that the passenger has reached their stop, then retires the activity.
    ///
    /// The `AlertConfiguration` is the point: an update carrying one is what makes iOS
    /// expand the Dynamic Island and play the alert, haptic included. There is no API for
    /// an app to expand it directly, which is why arrival goes through `update` with an
    /// alert rather than straight to `end`.
    func announceArrival(trip: Trip) {
        guard let activity else { return }
        self.activity = nil

        let content = ActivityContent(state: Self.state(for: trip, motion: .stopped), staleDate: nil)
        let alert = AlertConfiguration(
            title: "Arrived",
            body: "This is your stop",
            sound: .default
        )

        Task {
            await activity.update(content, alertConfiguration: alert)
            // Leave the expanded island up long enough to read and act on. If the app is
            // suspended before this finishes the activity lingers until the system retires
            // it — which is the right failure: better a stale arrival notice than one that
            // vanishes before it is seen.
            try? await Task.sleep(
                nanoseconds: UInt64(Thresholds.arrivalLingerDuration * 1_000_000_000)
            )
            await activity.end(content, dismissalPolicy: .after(Date().addingTimeInterval(30)))
        }
    }

    /// Ends the activity without an alert, leaving it on the Lock Screen briefly so the
    /// final state is still readable after the app is closed.
    func end(trip: Trip?, motion: MotionState = .stopped) {
        guard let activity else { return }
        self.activity = nil

        let content = trip.map {
            ActivityContent(state: Self.state(for: $0, motion: motion), staleDate: nil)
        }
        Task {
            await activity.end(
                content,
                dismissalPolicy: .after(Date().addingTimeInterval(30))
            )
        }
    }

    /// Takes every trip activity off the screen immediately.
    ///
    /// Not the same as `end(trip:motion:)`, which leaves the final state up for a while
    /// on purpose. Once the passenger has asked for a new trip, the old one's count is
    /// just wrong — and by then `activity` is usually already nil, because both ending
    /// paths release it while the activity is still displayed. So this asks ActivityKit
    /// what is actually live rather than trusting what we are holding, which also clears
    /// anything left over from a previous launch.
    func dismissAll() {
        activity = nil
        Task {
            for activity in Activity<TripActivityAttributes>.activities {
                await activity.end(nil, dismissalPolicy: .immediate)
            }
        }
    }

    private static func state(for trip: Trip, motion: MotionState) -> TripActivityAttributes.ContentState {
        TripActivityAttributes.ContentState(
            stopsPassed: trip.stopsPassed,
            stopsLeft: trip.stopsLeft,
            motion: motion.activityMotion,
            updatedAt: Date()
        )
    }
}

private extension MotionState {
    var activityMotion: TripActivityAttributes.ContentState.Motion {
        switch self {
        case .unknown: return .unknown
        case .moving: return .moving
        case .stopped: return .stopped
        }
    }
}
