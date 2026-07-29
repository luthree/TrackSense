//
//  SettingsView.swift
//  TrackSense
//
//  Copyright 2026 luthree
//  Licensed under the Apache License, Version 2.0. See LICENSE for the full text.
//

import SwiftUI

private struct SettingsSheetDismissActionKey: EnvironmentKey {
    static let defaultValue: (() -> Void)? = nil
}

extension EnvironmentValues {
    fileprivate var dismissSettingsSheet: (() -> Void)? {
        get { self[SettingsSheetDismissActionKey.self] }
        set { self[SettingsSheetDismissActionKey.self] = newValue }
    }
}

private struct SettingsCloseToolbarItem: ToolbarContent {
    @Environment(\.dismissSettingsSheet) private var dismissSettingsSheet

    var body: some ToolbarContent {
        ToolbarItem(placement: .navigationBarTrailing) {
            if let dismissSettingsSheet {
                Button(role: .cancel, action: dismissSettingsSheet) {
                    Label("Close", systemImage: "xmark")
                        .labelStyle(.iconOnly)
                }
            }
        }
    }
}

extension View {
    /// Adds the shared close button to the currently visible page in the Settings stack.
    func settingsCloseToolbar() -> some View {
        toolbar {
            SettingsCloseToolbarItem()
        }
    }
}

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
                // Both toggles in one section, the way Settings groups related rows: one
                // card, hairline-separated. A section per row to give each its own footer
                // turned the screen into a column of isolated pills.
                // One switch, because the parts were never independent — see
                // `AppSettings.arrivalAlertEnabled`. A bell says what it does without
                // needing the mechanism explained first.
                Section {
                    Toggle(isOn: $settings.arrivalAlertEnabled) {
                        Label {
                            Text("Arrival Alert")
                        } icon: {
                            SettingsIcon(symbol: "bell.fill")
                        }
                    }
                } header: {
                    Text("Alerts")
                } footer: {
                    Text("Be told when to get off. The trip appears as a Live Activity on the Lock Screen and in the Dynamic Island, and arriving expands it with a sound and a vibration — screen on or off. With this off, TrackSense only counts inside the app.")
                }

                Section {
                    if developer.isUnlocked {
                        NavigationLink {
                            DeveloperOptionsView(session: session)
                        } label: {
                            Label {
                                Text("Developer Options")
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
            .settingsCloseToolbar()
        }
        // A child view's own `dismiss()` would only pop that view. Inject the sheet's
        // action so every page closes the whole Settings detour.
        .environment(\.dismissSettingsSheet) { dismiss() }
        // No grabber: the sheet still pulls down to dismiss, but the close button is
        // right there and the bar was competing with the navigation title for the top
        // edge.
    }
}

#Preview {
    SettingsView(session: TripSession())
}
