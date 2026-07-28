//
//  Haptics.swift
//  TrackSense
//
//  Copyright 2026 luthree
//  Licensed under the Apache License, Version 2.0. See LICENSE for the full text.
//

import UIKit

/// Every discrete touch response in the app, in one place.
///
/// Not because the call sites are hard — `UIImpactFeedbackGenerator(style:).impactOccurred()`
/// is one line — but because they are scattered, and the day the deployment target reaches
/// iOS 17 the whole set wants replacing with SwiftUI's `.sensoryFeedback(_:trigger:)`.
/// Going through here makes that one file rather than a hunt through the views.
///
/// **The app never vibrates in place of a Live Activity alert.** If the passenger has
/// turned the alert off in TrackSense, or Live Activities off in iOS, silence is the
/// correct answer — substituting a haptic would be the app overruling a decision that was
/// deliberately made about it. Everything here is either interaction feedback for a finger
/// already on the glass, or a pattern layered *on top of* an alert that is itself firing.
///
/// Main thread only. `UIFeedbackGenerator` says so, and every caller is either a view or a
/// `TripSession` method reached from one.
enum Haptics {

    // MARK: - Generators
    //
    // Retained rather than built per call. A generator constructed and fired in the same
    // breath has not had time to wake the Taptic Engine, and the first pulse comes out
    // weak or missing — which is why the three-tap pattern below was landing as two.

    private static let selectionGenerator = UISelectionFeedbackGenerator()
    private static let rigidGenerator = UIImpactFeedbackGenerator(style: .rigid)
    private static let heavyGenerator = UIImpactFeedbackGenerator(style: .heavy)

    /// Wakes the engine ahead of a pattern that has to land on time. Called one stop
    /// before the alerts that matter, which is the last quiet moment there is.
    static func warmUp() {
        rigidGenerator.prepare()
        heavyGenerator.prepare()
    }

    // MARK: - Single taps

    /// A value moved through a series — the stop stepper.
    static func selection() {
        selectionGenerator.selectionChanged()
        // Re-arm immediately: a tap on `+` is good evidence another is coming.
        selectionGenerator.prepare()
    }

    /// Something happened because a control was pressed.
    static func impact(_ style: UIImpactFeedbackGenerator.FeedbackStyle) {
        UIImpactFeedbackGenerator(style: style).impactOccurred()
    }

    /// A firm single knock. Ending a trip, against the soft one that starts it.
    static func thud() {
        heavyGenerator.impactOccurred()
        heavyGenerator.prepare()
    }

    /// An outcome worth distinguishing by feel alone.
    static func notify(_ type: UINotificationFeedbackGenerator.FeedbackType) {
        UINotificationFeedbackGenerator().notificationOccurred(type)
    }

    // MARK: - Patterns

    /// Three sharp taps in quick succession. One stop out.
    ///
    /// A count of pulses is the only property that survives a coat pocket — weight alone
    /// does not, which an earlier single `.medium` proved by being indistinguishable from
    /// the arrival alert. Played as an aftershock to the alert rather than under it; see
    /// `Thresholds.finalApproachTapsDelay`.
    static func ticks() {
        rigidGenerator.impactOccurred()
        rigidGenerator.prepare()
        after(0.11) {
            rigidGenerator.impactOccurred()
            rigidGenerator.prepare()
        }
        after(0.22) { rigidGenerator.impactOccurred() }
    }

    private static func after(_ delay: TimeInterval, _ work: @escaping () -> Void) {
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }
}
