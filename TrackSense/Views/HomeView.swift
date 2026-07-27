//
//  HomeView.swift
//  TrackSense
//

import SwiftUI

struct HomeView: View {
    @ObservedObject var session: TripSession
    @State private var destination = ""
    @State private var totalStops = 5
    @State private var showingSettings = false

    var body: some View {
        NavigationStack {
            ZStack {
                PageBackground()

                ScrollView {
                    VStack(spacing: 18) {
                        content
                        IssueNotice(
                            recorder: session.recorder,
                            backgroundMode: session.backgroundMode,
                            liveActivityUnavailable: session.liveActivityUnavailable
                        )
                    }
                    .padding(.horizontal)
                    .padding(.bottom, 32)
                }
                .scrollDismissesKeyboard(.interactively)
            }
            .navigationTitle("TrackSense")
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        showingSettings = true
                    } label: {
                        // Icon only, so iOS renders it as a circular toolbar button.
                        Label("Settings", systemImage: "gearshape")
                            .labelStyle(.iconOnly)
                    }
                }
            }
            // A sheet rather than a push: settings are a detour from the trip, not a
            // place in it, and sliding back down leaves the home screen exactly as it was.
            .sheet(isPresented: $showingSettings) {
                SettingsView(session: session)
            }
        }
    }

    @ViewBuilder
    private var content: some View {
        switch session.phase {
        case .setup:
            TripSetupCard(destination: $destination, totalStops: $totalStops) {
                session.startTrip(destination: destination, totalStops: totalStops)
            }
        case .running, .finished:
            if let trip = session.trip {
                TripProgressCard(trip: trip, isRunning: session.phase == .running)
            }
            MotionPanel(recorder: session.recorder)
            TripControls(session: session)
        }
    }
}

private struct TripControls: View {
    @ObservedObject var session: TripSession

    var body: some View {
        VStack(spacing: 12) {
            if session.phase == .running {
                Button(role: .destructive) {
                    session.endTrip()
                } label: {
                    Label("End trip", systemImage: "stop.fill")
                        .fontWeight(.semibold)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                }
                .buttonStyle(.borderedProminent)
            } else {
                ExportButton(recorder: session.recorder)
                Button {
                    session.reset()
                } label: {
                    Label("New trip", systemImage: "arrow.counterclockwise")
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                }
                .buttonStyle(.bordered)
            }
        }
        .controlSize(.large)
    }
}

/// The CSV export. Hidden while recording — building the file mid-recording would
/// snapshot a partial ride, and the whole point of the export is calibration data.
private struct ExportButton: View {
    @ObservedObject var recorder: MotionRecorder

    @ViewBuilder
    var body: some View {
        if !recorder.isRecording, recorder.sampleCount > 0 {
            ShareLink(
                item: recorder.makeCSVFile(),
                preview: SharePreview("Recorded motion data")
            ) {
                Label("Export CSV", systemImage: "square.and.arrow.up")
                    .fontWeight(.semibold)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
            }
            .buttonStyle(.borderedProminent)
        }
    }
}

private struct IssueNotice: View {
    @ObservedObject var recorder: MotionRecorder
    let backgroundMode: BackgroundContinuation.Mode
    let liveActivityUnavailable: Bool

    @ViewBuilder
    var body: some View {
        if let issue = recorder.issue {
            switch issue {
            case .motionUnavailable:
                notice(symbol: "exclamationmark.triangle.fill", tint: .orange) {
                    Text("Device motion is unavailable. TrackSense needs a physical iPhone — the simulator has no accelerometer.")
                }
            case .sensorFailure:
                notice(symbol: "exclamationmark.triangle.fill", tint: .orange) {
                    Text("The motion sensor stopped sending data. Start the trip again.")
                }
            }
        }

        if backgroundMode == .limited {
            notice(symbol: "location.slash.fill", tint: .orange) {
                Text("Background counting is off. TrackSense asks for location access only to keep running — it never reads your position, and underground there is none to read. Without it, counting stops shortly after you leave the app.")
            }
        }

        if liveActivityUnavailable {
            notice(symbol: "bell.slash.fill", tint: .secondary) {
                Text("Live Activities are off for TrackSense, so the Dynamic Island will not update. Stops are still counted in the app.")
            }
        }
    }

    private func notice<Content: View>(
        symbol: String,
        tint: Color,
        @ViewBuilder content: () -> Content
    ) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: symbol)
                .foregroundStyle(tint)
            content()
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .font(.footnote)
        .padding(18)
        .cardSurface(cornerRadius: 22)
    }
}

#Preview {
    HomeView(session: TripSession())
}
