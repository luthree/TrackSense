//
//  DeveloperSettings.swift
//  TrackSense
//
//  Copyright 2026 luthree
//  Licensed under the Apache License, Version 2.0. See LICENSE for the full text.
//

import Foundation

/// Whether the developer options are showing.
///
/// Hidden behind repeated taps on the About screen's title rather than a visible switch:
/// the things it unlocks — an event log, a way to fake an arrival — are for working on
/// the app, not for using it, and a passenger who stumbles into "simulate a stop"
/// mid-journey gets a count that quietly no longer matches reality.
final class DeveloperSettings: ObservableObject {

    static let shared = DeveloperSettings()

    /// Enough taps that nobody arrives here by accident, few enough to be a known gesture.
    static let tapsToUnlock = 7

    /// Taps have to be consecutive; pausing this long starts over.
    static let tapTimeout: TimeInterval = 1.5

    @Published var isUnlocked: Bool {
        didSet {
            guard isUnlocked != oldValue else { return }
            UserDefaults.standard.set(isUnlocked, forKey: Self.key)
            EventLog.shared.log(.app, "Developer options \(isUnlocked ? "unlocked" : "locked")")
        }
    }

    private static let key = "TrackSense.developerOptionsUnlocked"

    private init() {
        isUnlocked = UserDefaults.standard.bool(forKey: Self.key)
    }
}
