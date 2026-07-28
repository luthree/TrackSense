//
//  TripSetupCard.swift
//  TrackSense
//
//  Copyright 2026 luthree
//  Licensed under the Apache License, Version 2.0. See LICENSE for the full text.
//

import SwiftUI

/// The home screen before a trip starts: pick how many stops, then go.
///
/// There is deliberately no route map and no station list in this version — the app has
/// no station data structure yet, so the passenger supplies the only number the counter
/// needs.
struct TripSetupCard: View {
    @Binding var destination: String
    @Binding var totalStops: Int
    let start: () -> Void

    @FocusState private var destinationFocused: Bool
    /// Which way the last change went, so the digits roll to match.
    @State private var countsDown = false

    /// Typing the count directly, for the passenger riding eighteen stops who would
    /// otherwise tap `+` eighteen times.
    @State private var isEditingStops = false
    @State private var stopsDraft = ""
    @FocusState private var stopsFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            VStack(alignment: .leading, spacing: 6) {
                Text("How many stops?")
                    .font(.title2.weight(.semibold))
                Text("No route map in this version. Enter how many stops you are riding and TrackSense counts them from motion alone — no network, no GPS.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            stopPicker

            VStack(alignment: .leading, spacing: 8) {
                Text("Destination (optional)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                TextField("Name your stop", text: $destination)
                    .textFieldStyle(.plain)
                    .submitLabel(.done)
                    .focused($destinationFocused)
                    .padding(.horizontal, 20)
                    .padding(.vertical, 14)
                    .capsuleFieldSurface()
            }

            Button(action: start) {
                Label("Start Trip", systemImage: "play.fill")
                    .fontWeight(.semibold)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
            }
            .glassButtonStyle(prominent: true)
            .controlSize(.large)
        }
        .padding(24)
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardSurface()
    }

    private var stopPicker: some View {
        HStack(spacing: 20) {
            stepButton(systemName: "minus", delta: -1)

            VStack(spacing: 2) {
                if isEditingStops {
                    // The current value becomes the placeholder rather than the contents:
                    // typing then replaces it instead of appending to it, which is what
                    // anyone tapping a number to retype it expects. An empty field on
                    // commit means they changed their mind, and keeps the old value.
                    TextField(String(totalStops), text: $stopsDraft)
                        .keyboardType(.numberPad)
                        .multilineTextAlignment(.center)
                        .focused($stopsFocused)
                        .onChange(of: stopsDraft) { newValue in
                            // Two digits is the whole range; anything longer is a typo in
                            // progress, and trimming it beats rejecting it on commit.
                            let digits = newValue.filter(\.isNumber).prefix(2)
                            if digits != newValue { stopsDraft = String(digits) }
                        }
                        .font(numberFont)
                        .monospacedDigit()
                        .frame(width: 130)
                        .padding(.vertical, 4)
                        .fieldSurface(cornerRadius: 16)
                } else {
                    Text("\(totalStops)")
                        .font(numberFont)
                        .monospacedDigit()
                        .contentTransition(.numeric(countsDown: countsDown))
                        .padding(.vertical, 4)
                        .contentShape(Rectangle())
                        .onTapGesture(perform: beginEditingStops)
                }

                Text("stops")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Stops to destination")
            .accessibilityValue("\(totalStops)")
            .accessibilityAddTraits(.isButton)

            stepButton(systemName: "plus", delta: 1)
        }
        // No keyboard accessory. A Done button above the number pad is the standard iOS
        // pattern and Apple's own apps use it, but on iOS 26 SwiftUI draws it as a
        // capsule jammed against the keyboard with no gap (FB22938104), and tapping
        // anywhere already dismisses and commits — so it earned nothing but the bug.
        // Revisit if Apple fixes the spacing.
        //
        // Losing focus commits, whatever took it away: a tap anywhere on the screen, an
        // interactive scroll, or moving to the destination field. Without this, any of
        // them would silently drop what was typed and leave the field stuck open.
        .onChange(of: stopsFocused) { focused in
            guard !focused, isEditingStops else { return }
            commitStops()
        }
    }

    private var numberFont: Font {
        .system(size: 68, weight: .bold, design: .rounded)
    }

    private func beginEditingStops() {
        destinationFocused = false
        stopsDraft = ""
        isEditingStops = true
        stopsFocused = true
    }

    /// Clamps rather than rejects. Someone typing 99 means "as many as you allow", and an
    /// empty field means they changed their mind — neither is worth an error message.
    private func commitStops() {
        if let typed = Int(stopsDraft) {
            // No animation. The field has been showing this number the whole time the
            // keyboard was up, so rolling the digits on commit would replay a change the
            // passenger already watched themselves type. `countsDown` is left alone too —
            // the stepper sets it before each of its own changes.
            totalStops = min(Trip.stopRange.upperBound, max(Trip.stopRange.lowerBound, typed))
        }
        stopsFocused = false
        isEditingStops = false
    }

    private func stepButton(systemName: String, delta: Int) -> some View {
        Button {
            // Set before the animated change, so the transition already knows which way
            // the digits should roll.
            countsDown = delta < 0
            Haptics.selection()
            withAnimation(.spring(response: 0.3, dampingFraction: 0.75)) {
                totalStops = min(Trip.stopRange.upperBound, max(Trip.stopRange.lowerBound, totalStops + delta))
            }
        } label: {
            Image(systemName: systemName)
                .font(.title2.weight(.semibold))
                // Square label, so the circular border shape has nothing to stretch.
                .frame(width: 30, height: 30)
        }
        .glassButtonStyle()
        .circularButtonShape()
        .disabled(!Trip.stopRange.contains(totalStops + delta))
        .accessibilityLabel(delta > 0 ? "Add a stop" : "Remove a stop")
    }
}

#Preview {
    ZStack {
        PageBackground()
        TripSetupCard(destination: .constant(""), totalStops: .constant(5)) {}
            .padding()
    }
}
