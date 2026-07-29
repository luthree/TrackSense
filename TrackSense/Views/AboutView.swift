//
//  AboutView.swift
//  TrackSense
//
//  Copyright 2026 luthree
//  Licensed under the Apache License, Version 2.0. See LICENSE for the full text.
//

import SwiftUI
import UIKit

/// What the app does, how it does it, and what it cannot promise.
///
/// The location section is the reason this screen exists at all: an app that swears it
/// doesn't use GPS and then asks for location access owes the passenger an explanation
/// somewhere they can actually find it.
///
/// This is also where the app title lives, and therefore where the developer options are
/// unlocked — the row it reveals is one level back, in Settings.
struct AboutView: View {
    @ObservedObject private var developer = DeveloperSettings.shared

    @State private var tapCount = 0
    @State private var lastTapAt = Date.distantPast
    @State private var titleScale: CGFloat = 1

    var body: some View {
        List {
            Section { header }

            Section {
                Text("TrackSense samples the accelerometer 50 times a second and watches how much the acceleration varies. A lot of variation means the carriage is moving; very little means it has stopped. Every moving-to-stopped transition counts as one stop.")
            } header: {
                Text("How it works")
            }

            Section {
                Text("TrackSense never reads your position. iOS only lets an app keep reading motion sensors in the background while a location session is running, so location is requested for one reason: to keep counting while you use other apps. Underground there is no position to read anyway.")
            } header: {
                Text("Why location access")
            }

            Section {
                Text("The detection thresholds have not been calibrated against real rides yet. Treat the count as an experiment rather than a guarantee, and don't rely on it for a stop you can't afford to miss.")
            } header: {
                Text("Accuracy")
            }

            // The footer rides on this section rather than the one above it, so the
            // sentence naming the licence sits directly under the row that opens it.
            Section {
                NavigationLink {
                    AcknowledgementsView()
                } label: {
                    Label {
                        Text("Acknowledgements")
                    } icon: {
                        SettingsIcon(symbol: "heart.fill")
                    }
                }
            } footer: {
                VStack(spacing: 4) {
                    Text("Version \(EventLog.appVersion)")
                    Text("Apache 2.0 licensed open-source project")
                }
                .frame(maxWidth: .infinity)
                .padding(.top, 12)
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("About")
        .navigationBarTitleDisplayMode(.inline)
        .settingsCloseToolbar()
    }

    /// Mirrors the shape iOS Settings uses at the top of a section screen: the icon, the
    /// name, and a sentence saying what this is.
    private var header: some View {
        VStack(alignment: .leading, spacing: 12) {
            AppIconBadge(size: 60)

            Text("TrackSense")
                .font(.title.weight(.bold))
                .scaleEffect(titleScale, anchor: .leading)
                // The way in to the developer options. Deliberately unmarked — see
                // `DeveloperSettings` for why this is not a visible switch.
                .contentShape(Rectangle())
                .onTapGesture(perform: handleTitleTap)

            Text("Detecting subway arrivals from motion alone.")
                .foregroundStyle(.secondary)
            Text("No network. No GPS. Nothing leaves your device.")
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.cyan)
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(.vertical, 10)
    }

    // MARK: - Unlock gesture


    private func handleTitleTap() {
        guard !developer.isUnlocked else { return }
        squeezeTitle()

        let now = Date()
        tapCount = now.timeIntervalSince(lastTapAt) > DeveloperSettings.tapTimeout ? 1 : tapCount + 1
        lastTapAt = now

        if tapCount >= DeveloperSettings.tapsToUnlock {
            tapCount = 0
            // The row this reveals is back in Settings, so nothing appears here. The
            // haptic is the whole confirmation — without it the taps would seem ignored.
            withAnimation(.cardReveal) { developer.isUnlocked = true }
            UINotificationFeedbackGenerator().notificationOccurred(.success)
        } else if tapCount >= 3 {
            // Only start ticking once the taps look deliberate, so an accidental
            // double-tap on the title stays silent.
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
        }
    }

    /// A short give-and-recover under the finger. Every tap gets it, including the ones
    /// before the haptic starts, so the title feels like a surface rather than a label —
    /// which is the only clue that tapping it does anything at all.
    private func squeezeTitle() {
        withAnimation(.spring(response: 0.15, dampingFraction: 0.6)) { titleScale = 0.97 }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
            withAnimation(.spring(response: 0.38, dampingFraction: 0.55)) { titleScale = 1 }
        }
    }
}

#Preview {
    NavigationStack { AboutView() }
}
