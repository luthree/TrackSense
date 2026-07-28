//
//  RecordingStore.swift
//  TrackSense
//
//  Copyright 2026 luthree
//  Licensed under the Apache License, Version 2.0. See LICENSE for the full text.
//

import Foundation

/// Keeps finished recordings on disk so a ride can be exported long after it ended.
///
/// Only ever written to while the developer options are unlocked. With them off the app
/// does not retain raw samples at all — see `MotionRecorder.start(retainingSamples:)` —
/// so there is nothing here to save. That is deliberate on two counts: a passenger using
/// the app has no use for a CSV, and a whole commute at 50 Hz is on the order of ten
/// megabytes an hour that would otherwise accumulate silently.
///
/// Files live in Application Support rather than Documents: they are the app's working
/// data, not the user's documents, and nothing here is meant to show up in Files.
final class RecordingStore: ObservableObject {

    static let shared = RecordingStore()

    struct Recording: Identifiable, Equatable {
        var id: String { url.lastPathComponent }
        let url: URL
        let startedAt: Date
        let byteCount: Int
        /// Length of the ride in seconds, read back from the last row's elapsed time.
        /// Nil when the file is empty or unreadable.
        let duration: TimeInterval?
    }

    @Published private(set) var recordings: [Recording] = []

    private let queue = DispatchQueue(label: "com.tracksense.recording-store")
    private let fileManager = FileManager.default

    private init() {
        refresh()
    }

    // MARK: - Directory

    private var directory: URL? {
        guard let base = try? fileManager.url(
            for: .applicationSupportDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        ) else { return nil }

        let folder = base.appendingPathComponent("Recordings", isDirectory: true)
        if !fileManager.fileExists(atPath: folder.path) {
            try? fileManager.createDirectory(at: folder, withIntermediateDirectories: true)
        }
        return folder
    }

    // MARK: - Writing

    /// Serializes and stores a finished recording. Off the main thread: a full commute is
    /// six figures of rows, and formatting them is not something to do during a screen
    /// transition.
    func save(_ file: MotionCSVFile) {
        guard !file.samples.isEmpty, let directory else { return }
        let url = directory.appendingPathComponent(file.filename)

        queue.async { [weak self] in
            let text = CSVExporter.csv(from: file.samples)
            do {
                try Data(text.utf8).write(to: url, options: .atomic)
                EventLog.shared.log(.app, "Recording saved: \(file.filename)")
            } catch {
                EventLog.shared.log(.app, "Recording could not be saved: \(error.localizedDescription)")
            }
            DispatchQueue.main.async { self?.refresh() }
        }
    }

    // MARK: - Managing

    func refresh() {
        guard let directory else {
            recordings = []
            return
        }

        let urls = (try? fileManager.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: [.contentModificationDateKey, .fileSizeKey],
            options: [.skipsHiddenFiles]
        )) ?? []

        recordings = urls
            .filter { $0.pathExtension == "csv" }
            .map { url in
                let values = try? url.resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey])
                return Recording(
                    url: url,
                    startedAt: values?.contentModificationDate ?? .distantPast,
                    byteCount: values?.fileSize ?? 0,
                    duration: Self.duration(of: url)
                )
            }
            .sorted { $0.startedAt > $1.startedAt } // newest first: the ride you just took
    }

    func delete(_ recording: Recording) {
        try? fileManager.removeItem(at: recording.url)
        EventLog.shared.log(.app, "Recording deleted: \(recording.id)")
        refresh()
    }

    func deleteAll() {
        for recording in recordings {
            try? fileManager.removeItem(at: recording.url)
        }
        EventLog.shared.log(.app, "All recordings deleted (\(recordings.count))")
        refresh()
    }

    var totalByteCount: Int {
        recordings.reduce(0) { $0 + $1.byteCount }
    }

    // MARK: - Metadata

    /// Reads the ride length out of the last row rather than storing it alongside.
    ///
    /// The elapsed time is already the first column of the final line, so the file is its
    /// own metadata — no index to keep in sync, and nothing to go stale if a file is
    /// deleted from underneath. Only the tail is read, so file size does not matter.
    private static func duration(of url: URL) -> TimeInterval? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }

        guard let end = try? handle.seekToEnd(), end > 0 else { return nil }
        let window = UInt64(256)
        try? handle.seek(toOffset: end > window ? end - window : 0)

        guard let data = try? handle.readToEnd(),
              let tail = String(data: data, encoding: .utf8) else { return nil }

        guard let lastRow = tail
            .split(separator: "\n", omittingEmptySubsequences: true)
            .last,
            let elapsed = lastRow.split(separator: ",").first
        else { return nil }

        return Double(elapsed)
    }
}
