//
//  TripLiveActivity.swift
//  TrackSenseWidgets
//

import ActivityKit
import SwiftUI
import WidgetKit

/// Lock Screen and Dynamic Island presentation of a trip in progress.
///
/// The one number that matters at a glance is *stops left*, so that is what the compact
/// and minimal presentations show — those are a few points wide and get read from a
/// pocket-height glance, which leaves room for exactly one figure.
///
/// The expanded presentation is not something the app opens on demand; iOS opens it in
/// response to an update carrying an `AlertConfiguration`, which is why arrival is the
/// only moment this view expands on its own.
struct TripLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: TripActivityAttributes.self) { context in
            LockScreenView(
                attributes: context.attributes,
                state: context.state,
                isStale: context.isStale
            )
            .activityBackgroundTint(Color.black.opacity(0.45))
            .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    CountBlock(value: context.state.stopsPassed, caption: "Passed")
                        .foregroundStyle(.secondary)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    CountBlock(value: context.state.stopsLeft, caption: "Left")
                        .foregroundStyle(context.tint)
                }
                DynamicIslandExpandedRegion(.center) {
                    DestinationLabel(destination: context.attributes.destination)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(spacing: 6) {
                        ProgressView(value: context.progress)
                            .tint(context.tint)
                        StatusLabel(state: context.state, isStale: context.isStale)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
            } compactLeading: {
                Image(systemName: context.isStale ? "zzz" : context.state.symbolName)
                    .foregroundStyle(context.tint)
            } compactTrailing: {
                Text(verbatim: "\(context.state.stopsLeft)")
                    .monospacedDigit()
                    .foregroundStyle(context.tint)
            } minimal: {
                Text(verbatim: "\(context.state.stopsLeft)")
                    .monospacedDigit()
                    .foregroundStyle(context.tint)
            }
            .keylineTint(context.tint)
        }
    }
}

// MARK: - Lock Screen

private struct LockScreenView: View {
    let attributes: TripActivityAttributes
    let state: TripActivityAttributes.ContentState
    let isStale: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: isStale ? "zzz" : state.symbolName)
                    .foregroundStyle(tint)
                DestinationLabel(destination: attributes.destination)
                Spacer(minLength: 8)
                StatusLabel(state: state, isStale: isStale)
                    .foregroundStyle(.secondary)
            }
            .font(.subheadline.weight(.medium))

            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(verbatim: "\(state.stopsLeft)")
                    .font(.system(size: 42, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(tint)
                if state.hasArrived {
                    Text("Arrived")
                        .font(.headline)
                } else {
                    Text("Stops left")
                        .font(.headline)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                Text(verbatim: "\(state.stopsPassed) / \(attributes.totalStops)")
                    .font(.footnote)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }

            ProgressView(value: progress)
                .tint(tint)
        }
        .padding()
        .opacity(isStale ? 0.55 : 1)
    }

    private var progress: Double {
        guard attributes.totalStops > 0 else { return 0 }
        return min(1, Double(state.stopsPassed) / Double(attributes.totalStops))
    }

    private var tint: Color {
        isStale ? .secondary : state.tint
    }
}

// MARK: - Pieces

private struct CountBlock: View {
    let value: Int
    let caption: LocalizedStringKey

    var body: some View {
        VStack(spacing: 1) {
            Text(verbatim: "\(value)")
                .font(.system(size: 26, weight: .bold, design: .rounded))
                .monospacedDigit()
            Text(caption)
                .font(.caption2)
        }
    }
}

/// Falls back to a label when the passenger did not name their stop. The fallback lives
/// here rather than in the app so it is localized against the widget's own bundle.
private struct DestinationLabel: View {
    let destination: String

    var body: some View {
        if destination.isEmpty {
            Text("Your stop")
        } else {
            Text(destination)
        }
    }
}

/// What the activity is currently able to say. "Not updating" wins over the motion state:
/// once the app is suspended the motion state is a memory, not an observation, and
/// presenting it as though it were live is the one thing worse than saying nothing.
private struct StatusLabel: View {
    let state: TripActivityAttributes.ContentState
    let isStale: Bool

    var body: some View {
        if isStale {
            Text("Not updating")
        } else if state.hasArrived {
            Text("Arrived")
        } else {
            switch state.motion {
            case .moving: Text("Moving")
            case .stopped: Text("Stopped")
            case .unknown: Text("Waiting")
            }
        }
    }
}

// MARK: - Presentation helpers

private extension TripActivityAttributes.ContentState {
    var symbolName: String {
        if hasArrived { return "flag.checkered" }
        switch motion {
        case .moving: return "figure.seated.side.right"
        case .stopped: return "parkingsign"
        case .unknown: return "wave.3.right"
        }
    }
}

private extension ActivityViewContext where Attributes == TripActivityAttributes {
    var progress: Double {
        guard attributes.totalStops > 0 else { return 0 }
        return min(1, Double(state.stopsPassed) / Double(attributes.totalStops))
    }

    /// Grey wins while stale: the motion state is a memory at that point, and colouring
    /// it as though it were an observation is the lie the stale treatment exists to avoid.
    var tint: Color {
        isStale ? .secondary : state.tint
    }

}
