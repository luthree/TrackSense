//
//  HomeView.swift
//  TrackSense
//
//  Copyright 2026 luthree
//  Licensed under the Apache License, Version 2.0. See LICENSE for the full text.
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

                GeometryReader { viewport in
                    ScrollView(.vertical) {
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
                        // An exact width, not `maxWidth: .infinity`. That only *permits*
                        // filling the viewport; a subview reporting a wider ideal width
                        // still stretches the stack, and a scroll view whose content is
                        // wider than its viewport pans sideways under a drag. Pinning the
                        // width leaves nothing to pan — an over-wide child now has to
                        // compress, which is visible and fixable, rather than silently
                        // dragging the whole page off screen.
                        //
                        // Measured rather than hard-coded, so rotation and every size
                        // class go through the same path. Making that width *look* right
                        // on an iPad or a landscape phone is a separate job — see
                        // CLAUDE.md § Known limitations.
                        .frame(width: viewport.size.width)
                        .animation(.cardReveal, value: session.phase)
                    }
                    .scrollDismissesKeyboard(.interactively)
                }
            }
            // Anywhere on the screen, not just the card: a tap that is not on a control
            // puts the keyboard away, and the field commits on losing focus so nothing
            // typed is lost. Simultaneous rather than exclusive so buttons and the other
            // text field still get their taps — and dismissing on the way to them is the
            // right behaviour anyway.
            .contentShape(Rectangle())
            .simultaneousGesture(TapGesture().onEnded(Keyboard.dismiss))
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
            .transition(.cardAppear)
        case .running, .finished:
            if let trip = session.trip {
                TripProgressCard(trip: trip, isRunning: session.phase == .running, motionState: session.motionState)
                    .transition(.cardAppear)
            }
            MotionPanel(recorder: session.recorder)
                .transition(.cardAppear)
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
                    Label("End Trip", systemImage: "stop.fill")
                        .fontWeight(.semibold)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                }
                .glassButtonStyle(prominent: true)
            } else {
                // No export here. A passenger has no use for a CSV, and the recording it
                // would export is only kept while the developer options are unlocked —
                // where the export now lives, alongside every other saved ride.
                Button {
                    session.reset()
                } label: {
                    Label("New Trip", systemImage: "arrow.counterclockwise")
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                }
                .glassButtonStyle()
            }
        }
        .controlSize(.large)
    }
}

private struct IssueNotice: View {
    @ObservedObject var recorder: MotionRecorder
    let backgroundMode: BackgroundContinuation.Mode
    let liveActivityUnavailable: Bool

    var body: some View {
        VStack(spacing: 18) {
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
        // These arrive in response to a permission answer or a sensor failure, so they
        // appear under the passenger's hands rather than on load. Sliding them in says
        // something changed; blinking them in reads as a glitch.
        .animation(.cardReveal, value: recorder.issue)
        .animation(.cardReveal, value: backgroundMode)
        .animation(.cardReveal, value: liveActivityUnavailable)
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
        .transition(.cardAppear)
    }
}

#Preview {
    HomeView(session: TripSession())
}
