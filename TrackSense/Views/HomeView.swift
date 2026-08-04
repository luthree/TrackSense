//
//  HomeView.swift
//  TrackSense
//
//  Copyright 2026 luthree
//  Licensed under the Apache License, Version 2.0. See LICENSE for the full text.
//

import SwiftUI
import UIKit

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
            GroundTruthCard(recorder: session.recorder)
            TripControls(session: session)
        }
    }
}

/// Three buttons that write departure, braking, and full-stop events into the recording,
/// so a temporal event model can be scored against what a person saw out of the window.
///
/// **Only present with the developer options unlocked, and only while a recording is
/// actually retaining samples.** With them locked this is not a hidden or a disabled
/// control — it is not in the view tree at all, and the home screen is byte-for-byte the
/// one a passenger sees. That is the constraint this card is built around; looks come
/// second, and it is deliberately plain.
///
/// The marks are independent. Pressing *departed* five times without a *stopped* between
/// them is allowed and recorded five times, because that is what a person leaning against
/// a door actually does — double-presses, missed ones, corrections — and a control that
/// quietly swallowed the extras would be hiding the uncertainty the calibration exists to
/// measure.
private struct GroundTruthCard: View {
    /// Observed directly, which means this redraws at the waveform's 12.5 Hz even though
    /// nothing on it changes that often. Accepted rather than mirrored through
    /// `TripSession` the way `motionState` is: this card only exists during a calibration
    /// ride, and it sits directly below `MotionPanel`, which is redrawing at that rate
    /// anyway and is far more expensive. Mirror it if it ever ships to a passenger.
    @ObservedObject var recorder: MotionRecorder
    @ObservedObject private var developer = DeveloperSettings.shared

    var body: some View {
        if developer.isUnlocked, recorder.isRetainingSamples, recorder.isRecording {
            VStack(alignment: .leading, spacing: 10) {
                Text("Ground truth")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.secondary)

                HStack(spacing: 12) {
                    // Different weights, not decoration: on a calibration ride you are
                    // watching the platform, not the screen, and the press has to confirm
                    // itself through your thumb.
                    markButton(.departed, title: "Departed", symbol: "arrow.right", haptic: .light)
                    markButton(.braking, title: "Braking", symbol: "arrow.down.right", haptic: .medium)
                    markButton(.stopped, title: "Stopped", symbol: "stop.fill", haptic: .heavy)
                }
            }
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .cardSurface(cornerRadius: 22)
            .transition(.cardAppear)
        }
    }

    private func markButton(
        _ kind: GroundTruthMark,
        title: LocalizedStringKey,
        symbol: String,
        haptic: UIImpactFeedbackGenerator.FeedbackStyle
    ) -> some View {
        Button {
            // Only buzz if it was actually written. The guard inside `mark` is the same
            // one the view already checked, but a confirming tap for a mark that went
            // nowhere is the one lie this control must not tell.
            if recorder.mark(kind) { Haptics.impact(haptic) }
        } label: {
            VStack(spacing: 2) {
                Label(title, systemImage: symbol)
                    .font(.subheadline.weight(.semibold))
                Text(verbatim: "\(recorder.markCounts[kind] ?? 0)")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
        }
        .glassButtonStyle()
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
