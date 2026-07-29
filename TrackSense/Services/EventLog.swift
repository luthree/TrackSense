//
//  EventLog.swift
//  TrackSense
//
//  Copyright 2026 luthree
//  Licensed under the Apache License, Version 2.0. See LICENSE for the full text.
//

import CoreTransferable
import Foundation
import UIKit
import UniformTypeIdentifiers

/// An in-memory diagnostic log of the things that are hard to reconstruct afterwards:
/// when the detector changed its mind, when iOS took the app away, whether the Live
/// Activity actually started.
///
/// A singleton, deliberately. The alternative is threading a logger through the sensing
/// pipeline, the lifecycle observer and the view layer, which would put diagnostic
/// plumbing in the signature of every type it passes through — a bad trade for something
/// that exists to answer "what happened on that ride".
///
/// Nothing here is persisted. It is a debugging aid for a session, not an audit trail,
/// and the recorded motion data is what actually matters for calibration.
final class EventLog: ObservableObject {

    static let shared = EventLog()

    enum Category: String, CaseIterable {
        case app
        case trip
        case detector
        case sensor
        case background
        case activity
    }

    struct Entry: Identifiable {
        let id = UUID()
        let timestamp: Date
        let category: Category
        let message: String
    }

    /// Old entries are dropped rather than allowed to grow without bound. A long ride at
    /// this event rate does not come close, so in practice nothing is ever lost.
    private static let capacity = 2000

    @Published private(set) var entries: [Entry] = []

    private init() {}

    /// Safe to call from any thread — the sensing pipeline logs from its own queue.
    func log(_ category: Category, _ message: String) {
        let entry = Entry(timestamp: Date(), category: category, message: message)
        if Thread.isMainThread {
            append(entry)
        } else {
            DispatchQueue.main.async { self.append(entry) }
        }
    }

    func clear() {
        entries.removeAll()
    }

    private func append(_ entry: Entry) {
        entries.append(entry)
        if entries.count > Self.capacity {
            entries.removeFirst(entries.count - Self.capacity)
        }
    }
}

// MARK: - Export

extension EventLog {

    /// A log plus the context needed to read it: without the build and the thresholds in
    /// force, a line saying "state → moving" is unreadable a week later.
    func exportText() -> String {
        var lines = ["TrackSense event log"]
        lines.append("exported: \(Self.timestampFormatter.string(from: Date()))")
        lines.append("app: \(Self.appVersion)")
        lines.append("device: \(UIDevice.current.model), iOS \(UIDevice.current.systemVersion)")
        lines.append("")
        lines.append("thresholds (PROVISIONAL, 4 RIDES)")
        lines.append("  sampleRate            \(Thresholds.sampleRate) Hz")
        lines.append("  varianceWindow        \(Thresholds.varianceWindow) s (\(Thresholds.varianceWindowSize) samples)")
        lines.append("  movingVariance        \(Thresholds.movingVariance)")
        lines.append("  stoppedVariance       \(Thresholds.stoppedVariance)")
        lines.append("  minimumMovingDuration \(Thresholds.minimumMovingDuration) s")
        lines.append("  minimumStoppedDuration \(Thresholds.minimumStoppedDuration) s")
        lines.append("  maximumSampleGap      \(Thresholds.maximumSampleGap) s")
        lines.append("")
        lines.append("events (\(entries.count))")

        for entry in entries {
            lines.append(
                "\(Self.timestampFormatter.string(from: entry.timestamp))  "
                + "[\(entry.category.rawValue)] \(entry.message)"
            )
        }

        return lines.joined(separator: "\n") + "\n"
    }

    func makeLogFile() -> EventLogFile {
        EventLogFile(filename: Self.filename(), text: exportText())
    }

    static var appVersion: String {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String ?? "—"
        let build = info?["CFBundleVersion"] as? String ?? "—"
        return "\(short) (\(build))"
    }

    private static func filename() -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd-HHmmss"
        return "TrackSense-log-\(formatter.string(from: Date())).txt"
    }

    private static let timestampFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss.SSS"
        return formatter
    }()
}

/// Mirrors `MotionCSVFile`: a `FileRepresentation` so the export lands with a real
/// filename on iOS 16, where `suggestedFileName` is not available.
struct EventLogFile: Transferable {
    let filename: String
    let text: String

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .plainText) { file in
            SentTransferredFile(try file.writeToTemporaryDirectory())
        }
    }

    func writeToTemporaryDirectory() throws -> URL {
        let directory = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
            .appendingPathComponent("TrackSenseExports", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

        let url = directory.appendingPathComponent(filename)
        try Data(text.utf8).write(to: url, options: .atomic)
        return url
    }
}
