//
//  TrackSenseWidgetsBundle.swift
//  TrackSenseWidgets
//
//  Copyright 2026 luthree
//  Licensed under the Apache License, Version 2.0. See LICENSE for the full text.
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
