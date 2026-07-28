//
//  TripProgressCard.swift
//  TrackSense
//
//  Copyright 2026 luthree
//  Licensed under the Apache License, Version 2.0. See LICENSE for the full text.
//

import SwiftUI

/// Mirrors what the Live Activity shows, so the in-app answer and the Dynamic Island
/// never disagree: stops passed, stops left, progress.
struct TripProgressCard: View {
    let trip: Trip
    let isRunning: Bool
    let motionState: MotionState

    /// Arrival outranks motion, the same rule the Dynamic Island applies.
    private var tint: Color {
        trip.hasArrived ? TripPalette.arrived : motionState.tint
    }

    var body: some View {
        VStack(spacing: 20) {
            HStack(spacing: 8) {
                Image(systemName: "flag.checkered")
                    .foregroundStyle(.secondary)
                if trip.destination.isEmpty {
                    Text("Your stop")
                } else {
                    Text(trip.destination)
                }
                Spacer(minLength: 8)
                if trip.hasArrived {
                    Text("Arrived")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(TripPalette.arrived)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(TripPalette.arrived.opacity(0.15), in: Capsule())
                }
            }
            .font(.subheadline.weight(.medium))

            HStack(spacing: 0) {
                // These two only ever move in opposite directions, so the roll is fixed
                // per counter rather than tracked.
                counter(value: trip.stopsPassed, caption: "Stops passed", tint: .secondary, countsDown: false)
                Divider().frame(height: 44)
                counter(value: trip.stopsLeft, caption: "Stops left", tint: .primary, countsDown: true)
            }

            ProgressView(value: trip.progress)
                .tint(tint)
                .animation(.easeInOut(duration: 0.3), value: tint)
                .animation(.easeInOut(duration: 0.4), value: trip.progress)
        }
        .padding(24)
        .frame(maxWidth: .infinity)
        .cardSurface()
        .opacity(isRunning || trip.hasArrived ? 1 : 0.7)
    }

    private func counter(
        value: Int,
        caption: LocalizedStringKey,
        tint: HierarchicalShapeStyle,
        countsDown: Bool
    ) -> some View {
        VStack(spacing: 4) {
            Text("\(value)")
                .font(.system(size: 44, weight: .bold, design: .rounded))
                .monospacedDigit()
                .contentTransition(.numeric(countsDown: countsDown))
                .foregroundStyle(tint)
            Text(caption)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }
}

#Preview {
    ZStack {
        PageBackground()
        TripProgressCard(trip: Trip(destination: "Shinjuku", totalStops: 7, stopsPassed: 3), isRunning: true, motionState: .moving)
            .padding()
    }
}
