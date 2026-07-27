//
//  RootView.swift
//  TrackSense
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
