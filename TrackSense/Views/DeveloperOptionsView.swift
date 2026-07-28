//
//  DeveloperOptionsView.swift
//  TrackSense
//
//  Copyright 2026 luthree
//  Licensed under the Apache License, Version 2.0. See LICENSE for the full text.
//

import SwiftUI
import UIKit

/// Everything unlocked by the seven taps: the diagnostic log, a way to fake an arrival,
/// and the thresholds currently in force.
struct DeveloperOptionsView: View {
    @ObservedObject var session: TripSession
    @ObservedObject private var log = EventLog.shared
    @ObservedObject private var recordings = RecordingStore.shared
    @Environment(\.dismiss) private var dismiss
    @State private var isConfirmingReset = false

    var body: some View {
        List {
            Section {
                NavigationLink {
                    RecordingsView()
                } label: {
                    LabeledContent {
                        Text(verbatim: "\(recordings.recordings.count)")
                            .monospacedDigit()
                    } label: {
                        Label {
                            Text("Recordings")
                        } icon: {
                            SettingsIcon(symbol: "waveform")
                        }
                    }
                }
            } header: {
                Text("Calibration Data")
            } footer: {
                Text("A recording is saved each time a trip ends, while developer options are on. Nothing is recorded with them off.")
            }

            Section {
                NavigationLink {
                    EventLogView()
                } label: {
                    LabeledContent {
                        Text(verbatim: "\(log.entries.count)")
                            .monospacedDigit()
                    } label: {
                        Label {
                            Text("Event Log")
                        } icon: {
                            SettingsIcon(symbol: "list.bullet")
                        }
                    }
                }

                Button {
                    session.simulateStop()
                } label: {
                    Label {
                        Text("Simulate a Stop")
                    } icon: {
                        SettingsIcon(symbol: "forward.end.fill", size: 13)
                    }
                }
                .disabled(session.phase != .running)
            } header: {
                Text("Diagnostics")
            } footer: {
                Text(session.phase == .running
                     ? "Counts a stop as though the detector had seen one."
                     : "Start a trip first")
            }

            Section {
                // Identifiers, not prose: these name symbols in `Thresholds.swift`, so
                // translating them would break the connection to the code.
                reading("movingVariance", Thresholds.movingVariance, format: "%.4f")
                reading("stoppedVariance", Thresholds.stoppedVariance, format: "%.4f")
                reading("minimumMovingDuration", Thresholds.minimumMovingDuration, format: "%.1f s")
                reading("minimumStoppedDuration", Thresholds.minimumStoppedDuration, format: "%.1f s")
                reading("varianceWindow", Thresholds.varianceWindow, format: "%.1f s")
                reading("maximumSampleGap", Thresholds.maximumSampleGap, format: "%.1f s")
                reading("sampleRate", Thresholds.sampleRate, format: "%.0f Hz")
            } header: {
                Text("Thresholds")
            } footer: {
                // Read-only on purpose: editing belongs in a real settings screen once
                // real ride data says what these should be. A knob without data to
                // calibrate against only invites guessing.
                Text("Uncalibrated — never measured against a real ride.")
                    .foregroundStyle(.orange)
            }

            Section {
                Button(role: .destructive) {
                    isConfirmingReset = true
                } label: {
                    Text("Reset All Data")
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                }
                // Attached to the button, not to the `List`. iOS 26 anchors this dialog
                // to whatever view carries the modifier, so hanging it off the list put
                // it at the top of the screen instead of over the row that opened it.
                .confirmationDialog(
                    "Delete every recording, empty the log, and restore default settings?",
                    isPresented: $isConfirmingReset,
                    titleVisibility: .visible
                ) {
                    Button("Reset All Data", role: .destructive, action: reset)
                }
            } footer: {
                Text("Restores default settings, deletes every recording, empties the log, and locks developer options again — the app as it ships.")
            }

            Section {
                Button(role: .destructive) {
                    // The same reasoning as `reset()`: nothing appears where the finger
                    // is, and the only visible result — this screen popping — looks
                    // identical to tapping Back by accident. `.rigid` rather than the
                    // unlock's `.success`, because locking is not an achievement.
                    //
                    // Fired here and not inside `lockAndLeave()`, which `reset()` also
                    // calls after its own haptic; sharing it would double-buzz that path.
                    Haptics.impact(.rigid)
                    lockAndLeave()
                } label: {
                    Text("Turn Off Developer Options")
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("Developer Options")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func reading(_ name: String, _ value: Double, format: String) -> some View {
        LabeledContent {
            Text(verbatim: String(format: format, value))
                .monospacedDigit()
        } label: {
            Text(verbatim: name)
                .font(.callout)
        }
    }

    /// Back to how the app ships, the unlock included.
    ///
    /// The feedback is the exit itself: the dialog closes, this screen pops, and the row
    /// that led here is gone from Settings. A haptic marks the moment, because the
    /// dismissal alone could be mistaken for a stray tap on the back button.
    private func reset() {
        isConfirmingReset = false

        RecordingStore.shared.deleteAll()
        AppSettings.shared.resetToDefaults()
        // Last of the three, so the two above are still on record if this is being read
        // back after something went wrong.
        EventLog.shared.clear()

        UINotificationFeedbackGenerator().notificationOccurred(.success)
        lockAndLeave()
    }

    /// Leaves first, then locks.
    ///
    /// The Settings row that pushed this screen only exists while the flag is set, so
    /// clearing it immediately would delete this view's own source mid-transition and the
    /// pop would snap rather than animate. Dismissing first and settling the flag once the
    /// navigation animation is done keeps both the pop and the row's departure smooth.
    private func lockAndLeave() {
        dismiss()
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.popDuration) {
            withAnimation(.cardReveal) { DeveloperSettings.shared.isUnlocked = false }
        }
    }

    /// Long enough for a standard navigation pop to finish.
    private static let popDuration: TimeInterval = 0.4
}

#Preview {
    NavigationStack { DeveloperOptionsView(session: TripSession()) }
}
