//
//  ArrivalFeedback.swift
//  TrackSense
//
//  Copyright 2026 luthree
//  Licensed under the Apache License, Version 2.0. See LICENSE for the full text.
//

import UIKit

/// The in-app half of the arrival alert.
///
/// The Live Activity's `AlertConfiguration` covers the case the feature exists for — phone
/// away, Dynamic Island expanding by itself. It does not cover a passenger who is looking
/// at TrackSense when they arrive, because the Dynamic Island is not visible over a
/// full-screen app. That case is this.
///
/// `UIFeedbackGenerator` does nothing while the app is not frontmost, which is exactly the
/// division of labour intended. Main thread only — callers reach it from `TripSession`,
/// which is driven by publishers that already deliver there.
final class ArrivalFeedback {

    private let generator = UINotificationFeedbackGenerator()

    /// Call shortly before `arrived()` when the arrival is foreseeable — the Taptic Engine
    /// takes a moment to spin up, and an unprepared generator fires noticeably late.
    func prepare() {
        guard AppSettings.shared.arrivalAlertEnabled else { return }
        generator.prepare()
    }

    func arrived() {
        guard AppSettings.shared.arrivalAlertEnabled else { return }
        generator.notificationOccurred(.success)
    }
}
