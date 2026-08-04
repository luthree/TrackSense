//
//  MotionRecorder.swift
//  TrackSense
//
//  Copyright 2026 luthree
//  Licensed under the Apache License, Version 2.0. See LICENSE for the full text.
//

import Combine
import CoreMotion
import Foundation

/// Owns the single `CMMotionManager` and drives the 50 Hz pipeline into `StateDetector`.
///
/// Two output paths, deliberately kept apart:
///
/// - **Display** — `displayPoints`, `state`, `currentVariance` and the counters, all
///   republished on the main thread at `Thresholds.displayRefreshRate`. Nothing is ever
///   published at the sensor rate.
/// - **Raw** — the complete `[ClassifiedSample]` recording, which stays off the publisher
///   entirely and is pulled only when the CSV export asks for it.
///
/// `@Observable` would be the natural fit here, but it is iOS 17+ and this project's
/// floor is iOS 16 — hence `ObservableObject`.
final class MotionRecorder: ObservableObject {

    /// Why recording could not start or had to stop. Deliberately not a user-facing
    /// string: the view owns the wording so it stays in the string catalog.
    enum Issue: Equatable {
        case motionUnavailable
        case sensorFailure
    }

    // MARK: - Display path (main thread only)

    @Published private(set) var displayPoints: [DisplayPoint] = []
    @Published private(set) var state: MotionState = .unknown
    @Published private(set) var currentVariance: Double = 0
    @Published private(set) var arrivalCount = 0
    @Published private(set) var sampleCount = 0
    @Published private(set) var isRecording = false
    @Published private(set) var issue: Issue?
    /// Whether this recording is keeping raw samples — and therefore whether a ground
    /// truth mark has anywhere to go. Decided once at `start(retainingSamples:)`, so
    /// unlocking the developer options mid-trip does not retroactively make it true.
    @Published private(set) var isRetainingSamples = false
    /// How many marks of each kind have been placed. Display only: the recording itself is
    /// the record, and these exist so a finger on a button gets an answer.
    @Published private(set) var markCounts: [GroundTruthMark: Int] = [:]

    private(set) var recordingStartedAt = Date()

    // MARK: - Sensing

    private let motionManager = CMMotionManager()

    /// CoreMotion must not deliver 50 Hz updates on the main queue — the handler would
    /// contend with UI work. This serial queue backs `motionQueue`, which means every
    /// property in the section below is confined to it.
    private let processingQueue = DispatchQueue(label: "com.tracksense.motion-processing")

    private lazy var motionQueue: OperationQueue = {
        let queue = OperationQueue()
        queue.name = "com.tracksense.motion-updates"
        queue.maxConcurrentOperationCount = 1
        queue.underlyingQueue = processingQueue
        return queue
    }()

    // MARK: - Processing-queue state

    private let detector = StateDetector()
    private var recorded: [ClassifiedSample] = []
    /// Whether raw samples are kept for export. False for an ordinary passenger, who has
    /// no use for a CSV and should not be paying ~10 MB an hour of memory for one.
    private var retainsSamples = false
    private var displayRing: [DisplayPoint] = []
    private var bucketPeak = 0.0
    private var bucketCount = 0
    private var nextPointID = 0
    /// `CMDeviceMotion.timestamp` counts from device boot; this rebases it to the session.
    private var referenceTimestamp: TimeInterval?
    /// Previous sample's raw timestamp, used to spot a delivery gap.
    private var lastTimestamp: TimeInterval?
    /// Set from the main thread, consumed by the next sample to arrive.
    ///
    /// A mark is a moment, and the nearest thing to that moment the recording has is the
    /// next row — at 50 Hz, within 20 ms of the press. Attaching it to a timestamp of its
    /// own would mean a second series to align against the first for no extra accuracy.
    private var pendingMark: GroundTruthMark?
    private var latestState: MotionState = .unknown
    private var latestVariance = 0.0
    private var arrivals = 0

    private var displayTimer: Timer?

    deinit {
        motionManager.stopDeviceMotionUpdates()
        displayTimer?.invalidate()
    }

    // MARK: - Control

    /// - Parameter retainingSamples: whether to keep every raw sample for export. The
    ///   caller decides; the recorder deliberately knows nothing about developer mode.
    func start(retainingSamples: Bool) {
        guard !isRecording else { return }
        guard motionManager.isDeviceMotionAvailable else {
            issue = .motionUnavailable
            EventLog.shared.log(.sensor, "Device motion unavailable")
            return
        }

        issue = nil
        recordingStartedAt = Date()

        processingQueue.sync {
            detector.reset()
            retainsSamples = retainingSamples
            pendingMark = nil
            recorded = []
            displayRing.removeAll(keepingCapacity: true)
            bucketPeak = 0
            bucketCount = 0
            nextPointID = 0
            referenceTimestamp = nil
            lastTimestamp = nil
            latestState = .unknown
            latestVariance = 0
            arrivals = 0
        }

        displayPoints = []
        state = .unknown
        currentVariance = 0
        arrivalCount = 0
        sampleCount = 0
        isRetainingSamples = retainingSamples
        markCounts = [:]
        isRecording = true

        motionManager.deviceMotionUpdateInterval = Thresholds.sampleInterval
        motionManager.startDeviceMotionUpdates(to: motionQueue) { [weak self] motion, error in
            guard let self else { return }
            guard let motion, error == nil else {
                EventLog.shared.log(.sensor, "CoreMotion stopped delivering: \(error?.localizedDescription ?? "no data")")
                DispatchQueue.main.async {
                    self.issue = .sensorFailure
                    self.stop()
                }
                return
            }
            self.ingest(motion)
        }

        startDisplayTimer()
    }

    func stop() {
        guard isRecording else { return }
        motionManager.stopDeviceMotionUpdates()
        displayTimer?.invalidate()
        displayTimer = nil
        isRecording = false
        publishSnapshot()
        EventLog.shared.log(.sensor, "Recording stopped, \(sampleCount) samples")
    }

    /// Suspends the display republish while nothing is watching it.
    ///
    /// The sensing pipeline is untouched — samples keep arriving, the state machine keeps
    /// running, arrivals keep being counted. Only the 12.5 Hz snapshot to the main thread
    /// stops, which is pure waste once the app is backgrounded and matters on a battery
    /// that now has to last a whole commute.
    ///
    /// Arrivals and state changes deliberately do **not** come through here — see
    /// `ingest(_:)`. They are published as they happen, precisely so that turning this off
    /// cannot freeze the Live Activity.
    func setDisplayUpdatesEnabled(_ enabled: Bool) {
        guard isRecording else { return }
        if enabled {
            startDisplayTimer()
            publishSnapshot()
        } else {
            displayTimer?.invalidate()
            displayTimer = nil
        }
    }

    /// Notes what the carriage is actually doing, for the recording to be calibrated
    /// against.
    ///
    /// A no-op unless raw samples are being kept — with the developer options locked there
    /// is no recording for a mark to attach to, and the button that calls this is not on
    /// screen either. Returns whether it took.
    @discardableResult
    func mark(_ kind: GroundTruthMark) -> Bool {
        guard isRecording, isRetainingSamples else { return false }
        // Not `sync`: this is called from a finger on a button, and blocking the main
        // thread behind a 50 Hz handler to set one enum is the wrong trade.
        processingQueue.async { [weak self] in self?.pendingMark = kind }
        markCounts[kind, default: 0] += 1
        EventLog.shared.log(.trip, "Ground truth: \(kind.rawValue) (#\(markCounts[kind] ?? 0))")
        return true
    }

    /// Snapshots the raw recording for export. Copy-on-write means this is a retain, not
    /// a copy of the whole buffer.
    func makeCSVFile() -> MotionCSVFile {
        let samples = processingQueue.sync { recorded }
        return MotionCSVFile(
            filename: CSVExporter.filename(startedAt: recordingStartedAt),
            samples: samples
        )
    }

    // MARK: - Pipeline (processing queue)

    private func ingest(_ motion: CMDeviceMotion) {
        if referenceTimestamp == nil { referenceTimestamp = motion.timestamp }
        let reference = referenceTimestamp ?? motion.timestamp

        // A gap means CoreMotion stopped delivering — the app was suspended. Restarting
        // the detector matters for correctness, not tidiness: a window holding samples
        // from both sides of a five-minute gap has a variance that describes nothing, and
        // the moving → stopped edge it produces would be counted as a station the
        // passenger never passed.
        if let last = lastTimestamp, motion.timestamp - last > Thresholds.maximumSampleGap {
            let gap = motion.timestamp - last
            EventLog.shared.log(.sensor, String(format: "Delivery gap %.1f s — detector reset", gap))
            detector.reset()
        }
        lastTimestamp = motion.timestamp

        let acceleration = motion.userAcceleration
        let gravity = motion.gravity
        let rotationRate = motion.rotationRate
        let quaternion = motion.attitude.quaternion
        let magneticField = motion.magneticField
        let sample = MotionSample(
            timestamp: motion.timestamp - reference,
            x: acceleration.x,
            y: acceleration.y,
            z: acceleration.z,
            gravityX: gravity.x,
            gravityY: gravity.y,
            gravityZ: gravity.z,
            rotationRateX: rotationRate.x,
            rotationRateY: rotationRate.y,
            rotationRateZ: rotationRate.z,
            attitudeQuaternionX: quaternion.x,
            attitudeQuaternionY: quaternion.y,
            attitudeQuaternionZ: quaternion.z,
            attitudeQuaternionW: quaternion.w,
            magneticFieldX: magneticField.field.x,
            magneticFieldY: magneticField.field.y,
            magneticFieldZ: magneticField.field.z,
            magneticFieldCalibrationAccuracy: Int(magneticField.accuracy.rawValue)
        )

        let result = detector.process(sample)
        if retainsSamples {
            recorded.append(
                ClassifiedSample(
                    sample: sample,
                    variance: result.variance,
                    state: result.state,
                    mark: pendingMark
                )
            )
            pendingMark = nil
        }

        let previousState = latestState
        latestState = result.state
        latestVariance = result.variance
        if result.didArrive { arrivals += 1 }

        // Arrivals and state changes are published the moment they happen, not on the
        // display timer.
        //
        // The timer is stopped while the app is backgrounded — which is exactly when the
        // Live Activity is the only thing the passenger can see. Routing these through it
        // meant the count sat frozen in the Dynamic Island for the whole ride and then
        // jumped by five stops the instant the app was reopened. The timer throttles the
        // waveform and the raw readouts; it must never gate a semantic event.
        //
        // Cheap: the detector's debounce means these fire seconds apart at most.
        if result.state != previousState || result.didArrive {
            let state = result.state
            let count = arrivals
            DispatchQueue.main.async {
                self.state = state
                self.arrivalCount = count
            }
        }

        accumulateDisplayPoint(from: sample)
    }

    /// Collapses `displayDownsampleFactor` raw samples into one chart point, keeping the
    /// bucket's peak rather than its mean — magnitude is non-negative, so the peak reads
    /// as an envelope and keeps vibration visible instead of averaging it away.
    private func accumulateDisplayPoint(from sample: MotionSample) {
        bucketPeak = max(bucketPeak, sample.magnitude)
        bucketCount += 1
        guard bucketCount >= Thresholds.displayDownsampleFactor else { return }

        displayRing.append(
            DisplayPoint(id: nextPointID, time: sample.timestamp, magnitude: bucketPeak)
        )
        nextPointID += 1
        if displayRing.count > Thresholds.displayPointCount {
            displayRing.removeFirst(displayRing.count - Thresholds.displayPointCount)
        }

        bucketPeak = 0
        bucketCount = 0
    }

    // MARK: - Publishing (main thread)

    private func startDisplayTimer() {
        displayTimer?.invalidate()
        let timer = Timer(timeInterval: 1 / Thresholds.displayRefreshRate, repeats: true) { [weak self] _ in
            self?.publishSnapshot()
        }
        // `.common` so the waveform keeps updating while a scroll is in flight.
        RunLoop.main.add(timer, forMode: .common)
        displayTimer = timer
    }

    private func publishSnapshot() {
        let snapshot = processingQueue.sync {
            (
                points: displayRing,
                state: latestState,
                variance: latestVariance,
                arrivals: arrivals,
                count: recorded.count
            )
        }

        displayPoints = snapshot.points
        state = snapshot.state
        currentVariance = snapshot.variance
        arrivalCount = snapshot.arrivals
        sampleCount = snapshot.count
    }
}
