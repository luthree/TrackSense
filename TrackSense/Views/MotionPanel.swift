//
//  MotionPanel.swift
//  TrackSense
//
//  Copyright 2026 luthree
//  Licensed under the Apache License, Version 2.0. See LICENSE for the full text.
//

import SwiftUI

/// The sensing side of the home screen: what the state machine currently thinks, the live
/// waveform, and the raw numbers that make the classification auditable while thresholds
/// are still guesses.
///
/// Observes `MotionRecorder` here rather than in `HomeView` so that the ~12.5 Hz republish
/// only invalidates this subtree.
struct MotionPanel: View {
    @ObservedObject var recorder: MotionRecorder

    var body: some View {
        VStack(spacing: 16) {
            header
            WaveformChart(points: recorder.displayPoints, state: recorder.state)
            readouts
            Text("Thresholds are uncalibrated")
                .font(.caption2)
                .foregroundStyle(.tertiary)
        }
        .padding(20)
        .frame(maxWidth: .infinity)
        .cardSurface()
    }

    private var header: some View {
        HStack(spacing: 10) {
            Image(systemName: recorder.state.symbolName)
                .font(.headline)
            Text(recorder.state.title)
                .font(.headline)
            Spacer()
            if recorder.isRecording {
                RecordingIndicator()
            }
        }
        .foregroundStyle(recorder.state.tint)
        .animation(.easeInOut(duration: 0.3), value: recorder.state)
    }

    private var readouts: some View {
        HStack(spacing: 0) {
            readout(caption: "Variance", value: String(format: "%.2e", recorder.currentVariance))
            readout(caption: "Samples", value: "\(recorder.sampleCount)")
            readout(caption: "Arrivals", value: "\(recorder.arrivalCount)")
        }
    }

    private func readout(caption: LocalizedStringKey, value: String) -> some View {
        VStack(spacing: 3) {
            // These are the widest things on the screen — `2.49e-05` in one unbreakable
            // token, and a sample count that reaches six figures over a commute. Shrinking
            // beats truncating for a number, and both beat pushing the card wider.
            Text(value)
                .font(.callout.weight(.semibold))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Text(caption)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }
}

/// A slow pulse, so it is obvious the sensor is live without being a distraction.
private struct RecordingIndicator: View {
    @State private var isDim = false

    var body: some View {
        Circle()
            .fill(.red)
            .frame(width: 9, height: 9)
            .opacity(isDim ? 0.25 : 1)
            .animation(.easeInOut(duration: 0.9).repeatForever(autoreverses: true), value: isDim)
            .onAppear { isDim = true }
            .accessibilityLabel("Recording")
    }
}
