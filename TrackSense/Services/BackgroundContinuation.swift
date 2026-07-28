//
//  BackgroundContinuation.swift
//  TrackSense
//
//  Copyright 2026 luthree
//  Licensed under the Apache License, Version 2.0. See LICENSE for the full text.
//

import CoreLocation
import Foundation
import UIKit

/// Keeps a trip sensing while the passenger uses their phone for something else.
///
/// The usage this exists for is the only one that matters: set the stop count, put
/// TrackSense away, watch a video or listen to music, get told when to get off. Nobody
/// stares at a waveform for twenty minutes. That requires CoreMotion updates to keep
/// arriving while the app is backgrounded, and iOS has exactly one sanctioned way to
/// arrange it — the `location` background mode.
///
/// **No location fix is ever read.** `CLLocationManager` is started for one reason: an app
/// with the location background mode and active updates does not get suspended. The fix
/// itself is discarded in the delegate, and underground there is none to discard anyway —
/// which is the entire premise of the project. Accuracy is pinned to the coarsest setting
/// available so the radio work stays cheap.
///
/// If the passenger declines, the app degrades honestly instead of pretending: sensing
/// gets the ~30 seconds `beginBackgroundTask` provides, and the Live Activity is handed a
/// stale date so it stops presenting figures it can no longer verify.
final class BackgroundContinuation: NSObject {

    enum Mode: Equatable {
        /// Location access granted — sensing continues indefinitely in the background.
        case continuous
        /// Declined, or not yet granted. Roughly 30 seconds after backgrounding, then
        /// suspension.
        case limited
    }

    /// Called on the main thread whenever the achievable mode changes.
    var onModeChanged: ((Mode) -> Void)?
    var onEnteredBackground: (() -> Void)?
    var onReturnedToForeground: (() -> Void)?

    private(set) var mode: Mode = .limited

    private let locationManager = CLLocationManager()
    private var backgroundTask: UIBackgroundTaskIdentifier = .invalid
    private var observers: [NSObjectProtocol] = []
    private var isActive = false

    override init() {
        super.init()
        locationManager.delegate = self
        // The coarsest accuracy on offer. Nothing reads the result, so this is purely
        // about keeping the work off GPS and onto the cheap radios.
        locationManager.desiredAccuracy = kCLLocationAccuracyThreeKilometers
        locationManager.distanceFilter = 3000
        // Without this iOS pauses updates once it decides nothing is moving, and a paused
        // location manager stops holding the app awake — which is the one thing it is
        // here to do.
        locationManager.pausesLocationUpdatesAutomatically = false
        locationManager.activityType = .otherNavigation
    }

    deinit { stop() }

    // MARK: - Control

    func start() {
        guard !isActive else { return }
        isActive = true
        observeLifecycle()

        switch locationManager.authorizationStatus {
        case .notDetermined:
            locationManager.requestWhenInUseAuthorization()
        case .authorizedWhenInUse, .authorizedAlways:
            beginLocationUpdates()
        default:
            update(mode: .limited)
        }
    }

    func stop() {
        guard isActive else { return }
        isActive = false

        locationManager.stopUpdatingLocation()
        locationManager.allowsBackgroundLocationUpdates = false
        endBackgroundTask()

        observers.forEach(NotificationCenter.default.removeObserver)
        observers.removeAll()

        update(mode: .limited)
    }

    private func beginLocationUpdates() {
        locationManager.allowsBackgroundLocationUpdates = true
        // Show the indicator. The passenger should be able to see that something is
        // holding location open, even though nothing is being recorded from it.
        locationManager.showsBackgroundLocationIndicator = true
        locationManager.startUpdatingLocation()
        update(mode: .continuous)
    }

    private func update(mode newMode: Mode) {
        guard newMode != mode else { return }
        mode = newMode
        onModeChanged?(newMode)
    }

    // MARK: - Lifecycle

    private func observeLifecycle() {
        let center = NotificationCenter.default
        observers = [
            center.addObserver(
                forName: UIApplication.didEnterBackgroundNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                EventLog.shared.log(.background, "App backgrounded")
                self?.beginBackgroundTask()
                self?.onEnteredBackground?()
            },
            center.addObserver(
                forName: UIApplication.willEnterForegroundNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                EventLog.shared.log(.background, "App returned to foreground")
                self?.endBackgroundTask()
                self?.onReturnedToForeground?()
            }
        ]
    }

    /// Covers the gap in `.limited` mode, and costs nothing in `.continuous` — where the
    /// task simply expires while the app carries on running.
    private func beginBackgroundTask() {
        endBackgroundTask()
        backgroundTask = UIApplication.shared.beginBackgroundTask(withName: "TrackSense trip") {
            self.endBackgroundTask()
        }
    }

    private func endBackgroundTask() {
        guard backgroundTask != .invalid else { return }
        UIApplication.shared.endBackgroundTask(backgroundTask)
        backgroundTask = .invalid
    }
}

// MARK: - CLLocationManagerDelegate

extension BackgroundContinuation: CLLocationManagerDelegate {

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        guard isActive else { return }
        switch manager.authorizationStatus {
        case .authorizedWhenInUse, .authorizedAlways:
            beginLocationUpdates()
        case .notDetermined:
            break // the prompt is still on screen
        default:
            update(mode: .limited)
        }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        // Deliberately discarded. Reading the fix would turn this into a positioning
        // feature, which is precisely what the project exists to avoid.
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        // Underground, failing to get a fix is the expected case rather than a fault. The
        // background mode holds either way, so there is nothing to recover from.
    }
}
