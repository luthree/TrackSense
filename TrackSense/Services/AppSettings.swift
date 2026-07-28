//
//  AppSettings.swift
//  TrackSense
//
//  Copyright 2026 luthree
//  Licensed under the Apache License, Version 2.0. See LICENSE for the full text.
//

import Foundation

/// User-facing preferences.
///
/// Deliberately short. The detection thresholds are *not* here: exposing a knob before
/// there is real ride data to calibrate against would only invite guessing, and the
/// developer screen shows them read-only for that reason. They graduate to real settings
/// once step 5 has said what the values should be.
final class AppSettings: ObservableObject {

    static let shared = AppSettings()

    /// Whether TrackSense tells the passenger anything at all.
    ///
    /// One switch rather than two, because the parts were never independent. The Live
    /// Activity is what carries the whole feedback system — it puts the count in the
    /// Dynamic Island, and its `AlertConfiguration` is what expands the island and buzzes
    /// on arrival with the screen off. Switching the activity off and leaving the alert
    /// on left nothing to alert *with*; leaving the activity on with the alert off left a
    /// counter you had to keep looking at, which is precisely the usage model this app
    /// exists to avoid.
    ///
    /// Off means the app still counts, but only for someone watching it.
    @Published var arrivalAlertEnabled: Bool {
        didSet { persist(arrivalAlertEnabled, forKey: Key.arrivalAlert, oldValue: oldValue) }
    }

    enum Key {
        static let arrivalAlert = "TrackSense.arrivalAlertEnabled"

        /// Names this setting used to be stored under. Cleared on reset so the container
        /// does not accumulate keys nothing reads.
        static let retired = ["TrackSense.arrivalHapticEnabled", "TrackSense.liveActivityEnabled"]

        /// Everything this app persists, so a reset does not have to guess.
        static var all: [String] { [arrivalAlert] + retired }
    }

    private init() {
        let defaults = UserDefaults.standard
        // Defaults to on: registered here rather than read as `bool(forKey:)`, which
        // would silently make a missing key mean "off".
        defaults.register(defaults: [Key.arrivalAlert: true])
        arrivalAlertEnabled = defaults.bool(forKey: Key.arrivalAlert)
    }

    /// Developer action: back to how the app ships.
    func resetToDefaults() {
        let defaults = UserDefaults.standard
        for key in Key.all {
            defaults.removeObject(forKey: key)
        }
        // Read back rather than assigning `true` directly, so this stays correct if a
        // registered default ever changes.
        arrivalAlertEnabled = defaults.bool(forKey: Key.arrivalAlert)
        EventLog.shared.log(.app, "Settings reset to defaults")
    }

    private func persist(_ value: Bool, forKey key: String, oldValue: Bool) {
        guard value != oldValue else { return }
        UserDefaults.standard.set(value, forKey: key)
        EventLog.shared.log(.app, "\(key.replacingOccurrences(of: "TrackSense.", with: "")) → \(value)")
    }
}
