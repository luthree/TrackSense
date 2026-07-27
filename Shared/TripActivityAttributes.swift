//
//  TripActivityAttributes.swift
//  TrackSense
//
//  Shared source: compiled into both the app and the widget extension. Keep it free of
//  anything that only one of the two can import.
//

import ActivityKit
import Foundation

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
    }

    /// Fixed for the life of the trip.
    /// Empty when the passenger did not name their stop — the widget substitutes a label.
    var destination: String
    var totalStops: Int
}
