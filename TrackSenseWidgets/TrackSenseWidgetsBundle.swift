//
//  TrackSenseWidgetsBundle.swift
//  TrackSenseWidgets
//

import SwiftUI
import WidgetKit

/// The extension exists purely for the trip Live Activity — there is no Home Screen
/// widget, because nothing here is meaningful outside an active ride.
@main
struct TrackSenseWidgetsBundle: WidgetBundle {
    var body: some Widget {
        TripLiveActivity()
    }
}
