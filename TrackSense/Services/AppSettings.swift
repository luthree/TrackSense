//
//  AppSettings.swift
//  TrackSense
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

    /// Whether a trip appears in the Dynamic Island and on the Lock Screen.
    ///
    /// Off is a legitimate choice — the count still works in the app — but it removes the
    /// only way to be told about an arrival while looking at something else.
    @Published var liveActivityEnabled: Bool {
        didSet { persist(liveActivityEnabled, forKey: Key.liveActivity, oldValue: oldValue) }
    }

    /// Whether reaching the destination buzzes while the app is on screen. Does not
    /// affect the Live Activity's own alert, which is the system's to play.
    @Published var arrivalHapticEnabled: Bool {
        didSet { persist(arrivalHapticEnabled, forKey: Key.arrivalHaptic, oldValue: oldValue) }
    }

    private enum Key {
        static let liveActivity = "TrackSense.liveActivityEnabled"
        static let arrivalHaptic = "TrackSense.arrivalHapticEnabled"
    }

    private init() {
        let defaults = UserDefaults.standard
        // Both default to on: registered here rather than read as `bool(forKey:)`, which
        // would silently make a missing key mean "off".
        defaults.register(defaults: [Key.liveActivity: true, Key.arrivalHaptic: true])
        liveActivityEnabled = defaults.bool(forKey: Key.liveActivity)
        arrivalHapticEnabled = defaults.bool(forKey: Key.arrivalHaptic)
    }

    private func persist(_ value: Bool, forKey key: String, oldValue: Bool) {
        guard value != oldValue else { return }
        UserDefaults.standard.set(value, forKey: key)
        EventLog.shared.log(.app, "\(key.replacingOccurrences(of: "TrackSense.", with: "")) → \(value)")
    }
}
