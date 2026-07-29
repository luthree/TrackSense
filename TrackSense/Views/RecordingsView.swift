//
//  RecordingsView.swift
//  TrackSense
//
//  Copyright 2026 luthree
//  Licensed under the Apache License, Version 2.0. See LICENSE for the full text.
//

import SwiftUI

/// Saved rides, newest first. This is where the calibration data actually lives.
///
/// Tapping a row exports it; swiping deletes it. Nothing here is reachable — or written —
/// unless the developer options are unlocked.
struct RecordingsView: View {
    @ObservedObject private var store = RecordingStore.shared

    var body: some View {
        List {
            if store.recordings.isEmpty {
                Section {
                    Text("No recordings yet")
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .center)
                } footer: {
                    Text("A recording is saved each time a trip ends, while developer options are on.")
                }
            } else {
                Section {
                    ForEach(store.recordings) { recording in
                        ShareLink(item: recording.url) {
                            row(for: recording)
                        }
                        .tint(.primary)
                    }
                    .onDelete(perform: delete)
                } footer: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Total \(byteCount(store.totalByteCount))")
                        Text("Swipe a row to delete a recording.")
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("Recordings")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Button(role: .destructive) {
                    store.deleteAll()
                } label: {
                    Label("Delete All", systemImage: "trash")
                        .labelStyle(.iconOnly)
                }
                .disabled(store.recordings.isEmpty)
            }
        }
        .settingsCloseToolbar()
        .onAppear { store.refresh() }
    }

    private func row(for recording: RecordingStore.Recording) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 3) {
                Text(recording.startedAt, format: .dateTime.year().month().day().hour().minute())
                Text(verbatim: detail(for: recording))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Image(systemName: "square.and.arrow.up")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.secondary)
        }
    }

    private func detail(for recording: RecordingStore.Recording) -> String {
        let size = byteCount(recording.byteCount)
        guard let duration = recording.duration else { return size }
        return "\(clockTime(duration)) · \(size)"
    }

    private func delete(at offsets: IndexSet) {
        for index in offsets {
            store.delete(store.recordings[index])
        }
    }

    private func byteCount(_ bytes: Int) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file)
    }

    /// mm:ss, or h:mm:ss once a ride runs past an hour.
    private func clockTime(_ seconds: TimeInterval) -> String {
        let total = Int(seconds.rounded())
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let secs = total % 60
        return hours > 0
            ? String(format: "%d:%02d:%02d", hours, minutes, secs)
            : String(format: "%d:%02d", minutes, secs)
    }
}

#Preview {
    NavigationStack { RecordingsView() }
}
