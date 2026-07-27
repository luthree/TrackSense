//
//  TripSetupCard.swift
//  TrackSense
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
                    .padding(.horizontal, 14)
                    .padding(.vertical, 12)
                    .fieldSurface()
            }

            Button(action: start) {
                Label("Start trip", systemImage: "play.fill")
                    .fontWeight(.semibold)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
        }
        .padding(24)
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardSurface()
        .onTapGesture { destinationFocused = false }
    }

    private var stopPicker: some View {
        HStack(spacing: 20) {
            stepButton(systemName: "minus", delta: -1)

            VStack(spacing: 2) {
                Text("\(totalStops)")
                    .font(.system(size: 68, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .contentTransition(.numericText())
                Text("stops")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Stops to destination")
            .accessibilityValue("\(totalStops)")

            stepButton(systemName: "plus", delta: 1)
        }
    }

    private func stepButton(systemName: String, delta: Int) -> some View {
        Button {
            withAnimation(.spring(response: 0.3, dampingFraction: 0.75)) {
                totalStops = min(Trip.stopRange.upperBound, max(Trip.stopRange.lowerBound, totalStops + delta))
            }
        } label: {
            Image(systemName: systemName)
                .font(.title2.weight(.semibold))
                .frame(width: 34, height: 34)
        }
        .buttonStyle(.bordered)
        .buttonBorderShape(.capsule)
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
