//
//  HomeView.swift
//  TrackSense
//

import SwiftUI

struct HomeView: View {
    var body: some View {
        NavigationStack {
            VStack(spacing: 12) {
                Image(systemName: "square.dashed")
                    .font(.system(size: 48))
                    .foregroundStyle(.secondary)
                Text("Nothing here yet")
                    .font(.title3.weight(.semibold))
                Text("Home screen placeholder")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .navigationTitle("TrackSense")
        }
    }
}

#Preview {
    HomeView()
}
