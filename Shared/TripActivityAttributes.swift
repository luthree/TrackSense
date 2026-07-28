//
//  TripActivityAttributes.swift
//  TrackSense
//
//  Copyright 2026 luthree
//  Licensed under the Apache License, Version 2.0. See LICENSE for the full text.
//
//  Shared source: compiled into both the app and the widget extension. Keep it free of
//  anything that only one of the two can import.
//

import ActivityKit
import Foundation
import SwiftUI

/// The state palette, in the one file both targets compile.
///
/// It lives here rather than in either target because the app and the Dynamic Island have
/// to agree: a passenger who glances at the island and then opens the app is checking the
/// same fact twice, and two definitions would drift apart the first time one of them was
/// tweaked.
enum TripPalette {
    /// Cyan and orange rather than a flat blue and yellow: these are read as small text
    /// and thin chart strokes on a white card as well as on the Lock Screen, and pure
    /// yellow at that size is barely legible against white.
    static let moving = Color.cyan
    static let stopped = Color.orange
    static let waiting = Color.gray
    static let arrived = Color.green
}

/// The contract between the app and the Live Activity / Dynamic Island presentation.
struct TripActivityAttributes: ActivityAttributes {

    /// Everything that changes while the trip is under way.
    struct ContentState: Codable, Hashable {
        var stopsPassed: Int
        var stopsLeft: Int
        var motion: Motion
        var updatedAt: Date

        /// Mirrors `MotionState`, redeclared here because the widget extension does not
        /// compile the sensing layer and this type has to stay `Codable`.
        enum Motion: String, Codable, Hashable {
            case unknown
            case moving
            case stopped
        }

        var hasArrived: Bool { stopsLeft == 0 }

        /// Arrival outranks motion: once there, standing still is no longer the news.
        var tint: Color {
            guard !hasArrived else { return TripPalette.arrived }
            switch motion {
            case .moving: return TripPalette.moving
            case .stopped: return TripPalette.stopped
            case .unknown: return TripPalette.waiting
            }
        }
    }

    /// Fixed for the life of the trip.
    /// Empty when the passenger did not name their stop — the widget substitutes a label.
    var destination: String
    var totalStops: Int
}
