//
//  Trip.swift
//  TrackSense
//

import Foundation

/// One ride, counted in stops.
///
/// This is the minimum needed to answer "how many stops left" — it is *not* the station
/// data structure on the roadmap. There is no station list, no line, no timetable: the
/// passenger says how many stops they are riding, and arrival events count them down.
struct Trip: Equatable {
    /// Free text. May be empty — the passenger does not have to name their stop.
    var destination: String
    /// Stops from boarding to getting off.
    var totalStops: Int
    var stopsPassed: Int = 0

    /// What the stepper offers. An upper bound mostly to keep the control usable.
    static let stopRange = 1...40

    var stopsLeft: Int { max(0, totalStops - stopsPassed) }
    var hasArrived: Bool { stopsPassed >= totalStops }

    var progress: Double {
        guard totalStops > 0 else { return 0 }
        return min(1, Double(stopsPassed) / Double(totalStops))
    }

    /// Counts an arrival, saturating at the destination rather than overshooting.
    mutating func advance(by count: Int = 1) {
        stopsPassed = min(totalStops, stopsPassed + count)
    }
}
