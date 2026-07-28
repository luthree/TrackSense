//
//  WaveformChart.swift
//  TrackSense
//
//  Copyright 2026 luthree
//  Licensed under the Apache License, Version 2.0. See LICENSE for the full text.
//

import Charts
import SwiftUI

/// The live acceleration waveform.
///
/// Plots magnitude as a single line rather than three axes — one trace is far easier to
/// read at a glance, and magnitude is the feature the state machine actually uses.
/// The points arriving here are already downsampled by `MotionRecorder`; nothing on this
/// screen ever sees 50 Hz.
struct WaveformChart: View {
    let points: [DisplayPoint]
    let state: MotionState

    var body: some View {
        Chart(points) { point in
            LineMark(
                x: .value("Time (s)", point.time),
                y: .value("Magnitude (g)", point.magnitude)
            )
            .interpolationMethod(.monotone)
            .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round))
            .foregroundStyle(state.tint.gradient)

            AreaMark(
                x: .value("Time (s)", point.time),
                y: .value("Magnitude (g)", point.magnitude)
            )
            .interpolationMethod(.monotone)
            .foregroundStyle(
                LinearGradient(
                    colors: [state.tint.opacity(0.35), state.tint.opacity(0)],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )
        }
        .chartXScale(domain: xDomain)
        .chartYScale(domain: 0...yMaximum)
        // The window slides while the marks animate, so the oldest point sits fractionally
        // left of the domain for part of every frame and Swift Charts happily draws it
        // there — straight out through the side of the card. Clipping to the plot area is
        // the fix; trimming points would just move the seam.
        .chartPlotStyle { plotArea in
            plotArea.clipped()
        }
        .chartXAxis(.hidden)
        .chartYAxis {
            AxisMarks(position: .trailing, values: .automatic(desiredCount: 3)) {
                AxisGridLine().foregroundStyle(Color.primary.opacity(0.12))
                AxisValueLabel().font(.caption2)
            }
        }
        .animation(.linear(duration: 1 / Thresholds.displayRefreshRate), value: points.last?.id)
        .frame(height: 150)
        .overlay {
            if points.isEmpty {
                Text("Waiting for motion data")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
    }

    /// A fixed-width sliding window, so the trace scrolls instead of compressing.
    private var xDomain: ClosedRange<Double> {
        let latest = points.last?.time ?? 0
        let upper = max(latest, Thresholds.displayWindow)
        return (upper - Thresholds.displayWindow)...upper
    }

    /// Autoscaled, with a floor — otherwise a stationary phone makes sensor noise look
    /// like a violent ride.
    private var yMaximum: Double {
        let peak = points.map(\.magnitude).max() ?? 0
        return max(0.2, peak * 1.25)
    }
}

extension MotionState {
    var title: LocalizedStringKey {
        switch self {
        case .moving: return "Moving"
        case .stopped: return "Stopped"
        case .unknown: return "Waiting"
        }
    }

    /// Shared with the Dynamic Island — see `TripPalette`.
    var tint: Color {
        switch self {
        case .moving: return TripPalette.moving
        case .stopped: return TripPalette.stopped
        case .unknown: return TripPalette.waiting
        }
    }

    var symbolName: String {
        switch self {
        case .moving: return "figure.seated.side.right"
        case .stopped: return "parkingsign"
        case .unknown: return "wave.3.right"
        }
    }
}

#Preview {
    WaveformChart(
        points: (0..<125).map {
            DisplayPoint(
                id: $0,
                time: Double($0) / Thresholds.displayRefreshRate,
                magnitude: 0.05 + 0.04 * sin(Double($0) / 6)
            )
        },
        state: .moving
    )
    .padding()
}
