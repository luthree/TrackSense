//
//  SettingsView.swift
//  TrackSense
//

import SwiftUI

/// The settings sheet: the handful of things worth switching, and the ways through to the
/// developer options and About.
///
/// A plain inset-grouped `List`, not hand-built cards. The system already draws exactly
/// this — the corner radii, the inset separators, the press highlight, the dark-mode
/// fills — and a hand-rolled version would only drift away from it with each iOS release.
///
/// No app title or version here; those belong to About, which is also where the developer
/// options are unlocked. A settings sheet gets one screenful, and a splash header would
/// spend it on nothing.
struct SettingsView: View {
    @ObservedObject var session: TripSession
    @ObservedObject private var settings = AppSettings.shared
    @ObservedObject private var developer = DeveloperSettings.shared
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Toggle(isOn: $settings.liveActivityEnabled) {
                        Label {
                            Text("Live Activity")
                        } icon: {
                            SettingsIcon(symbol: "bell.badge.fill")
                        }
                    }
                } header: {
                    Text("Alerts")
                } footer: {
                    Text("Show the trip in the Dynamic Island and on the Lock Screen.")
                }

                Section {
                    Toggle(isOn: $settings.arrivalHapticEnabled) {
                        Label {
                            Text("Arrival haptic")
                        } icon: {
                            SettingsIcon(symbol: "iphone.gen3.radiowaves.left.and.right")
                        }
                    }
                } footer: {
                    Text("Vibrate when you reach your stop, if the app is on screen.")
                }

                Section {
                    if developer.isUnlocked {
                        NavigationLink {
                            DeveloperOptionsView(session: session)
                        } label: {
                            Label {
                                Text("Developer options")
                            } icon: {
                                SettingsIcon(symbol: "hammer.fill")
                            }
                        }
                    }

                    NavigationLink {
                        AboutView()
                    } label: {
                        Label {
                            Text("About")
                        } icon: {
                            SettingsIcon(symbol: "info")
                        }
                    }
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        dismiss()
                    } label: {
                        Label("Close", systemImage: "xmark")
                            .labelStyle(.iconOnly)
                    }
                }
            }
        }
        // The grabber, so pulling the sheet down reads as an option rather than
        // something you have to already know about.
        .presentationDragIndicator(.visible)
    }
}

#Preview {
    SettingsView(session: TripSession())
}
