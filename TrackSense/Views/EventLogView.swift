//
//  EventLogView.swift
//  TrackSense
//
//  Copyright 2026 luthree
//  Licensed under the Apache License, Version 2.0. See LICENSE for the full text.
//

import SwiftUI

/// The diagnostic log, newest first.
///
/// Reverse chronological because the question being asked is almost always "what just
/// happened", not "how did this session begin".
struct EventLogView: View {
    @ObservedObject private var log = EventLog.shared

    var body: some View {
        List {
            if log.entries.isEmpty {
                Text("No events yet")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .listRowBackground(Color.clear)
            } else {
                ForEach(log.entries.reversed()) { entry in
                    row(for: entry)
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("Event Log")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            // Two separate items rather than a group, split by a spacer: clearing the log
            // is destructive enough that it should not sit flush against the button next
            // to it. The spacer is iOS 26 only; below that the two simply sit adjacent.
            ToolbarItem(placement: .navigationBarTrailing) {
                Button(role: .destructive) {
                    log.clear()
                } label: {
                    // `Label` rather than a bare `Image` so the icon-only button still
                    // carries its name into VoiceOver.
                    Label("Clear", systemImage: "trash")
                        .labelStyle(.iconOnly)
                }
                .disabled(log.entries.isEmpty)
            }

            if #available(iOS 26.0, *) {
                ToolbarSpacer(.fixed, placement: .navigationBarTrailing)
            }

            ToolbarItem(placement: .navigationBarTrailing) {
                ShareLink(item: log.makeLogFile(), preview: SharePreview("Event Log")) {
                    Label("Export", systemImage: "square.and.arrow.up")
                        .labelStyle(.iconOnly)
                }
                .disabled(log.entries.isEmpty)
            }
        }
        .settingsCloseToolbar()
    }

    private func row(for entry: EventLog.Entry) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Text(verbatim: Self.timeFormatter.string(from: entry.timestamp))
                    .monospacedDigit()
                Text(verbatim: entry.category.rawValue)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 1)
                    .background(tint(for: entry.category).opacity(0.18), in: Capsule())
                    .foregroundStyle(tint(for: entry.category))
            }
            .font(.caption2)
            .foregroundStyle(.secondary)

            Text(verbatim: entry.message)
                .font(.footnote)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.vertical, 2)
    }

    private func tint(for category: EventLog.Category) -> Color {
        switch category {
        case .app: return .gray
        case .trip: return .cyan
        case .detector: return .purple
        case .sensor: return .orange
        case .background: return .green
        case .activity: return .pink
        }
    }

    private static let timeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "HH:mm:ss.SSS"
        return formatter
    }()
}

#Preview {
    NavigationStack { EventLogView() }
}
