//
//  RootView.swift
//  TrackSense
//
//  Copyright 2026 luthree
//  Licensed under the Apache License, Version 2.0. See LICENSE for the full text.
//
//  The app's entry screen.
//

import SwiftUI

struct RootView: View {
    /// Owned here rather than inside `HomeView` so it outlives any navigation the home
    /// screen pushes — the developer options act on the same live trip.
    @StateObject private var session = TripSession()

    var body: some View {
        HomeView(session: session)
    }
}

#Preview {
    RootView()
}
