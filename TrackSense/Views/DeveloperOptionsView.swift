//
//  DeveloperOptionsView.swift
//  TrackSense
//

import SwiftUI

/// Everything unlocked by the seven taps: the diagnostic log, a way to fake an arrival,
/// and the thresholds currently in force.
struct DeveloperOptionsView: View {
    @ObservedObject var session: TripSession
    @ObservedObject private var log = EventLog.shared
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        List {
            Section {
                NavigationLink {
                    EventLogView()
                } label: {
                    LabeledContent {
                        Text(verbatim: "\(log.entries.count)")
                            .monospacedDigit()
                    } label: {
                        Label {
                            Text("Event log")
                        } icon: {
                            SettingsIcon(symbol: "list.bullet.rectangle.fill")
                        }
                    }
                }

                Button {
                    session.simulateStop()
                } label: {
                    Label {
                        Text("Simulate a stop")
                    } icon: {
                        SettingsIcon(symbol: "forward.end.alt.fill")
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
                Button(role: .destructive, action: lockAndLeave) {
                    Text("Turn off developer options")
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("Developer options")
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
