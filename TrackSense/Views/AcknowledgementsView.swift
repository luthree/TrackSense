//
//  AcknowledgementsView.swift
//  TrackSense
//
//  Copyright 2026 luthree
//  Licensed under the Apache License, Version 2.0. See LICENSE for the full text.
//

import SwiftUI

/// Who this app owes credit to, and the licence that compels the credit.
///
/// **This screen exists to satisfy Apache-2.0 §4(a).** Distributing a derivative work
/// obliges you to give *recipients* a copy of the licence — and the recipient of an
/// installed app is the passenger, who never sees the repository. A `LICENSE` file on
/// GitHub discharges nothing for them. So the licence text is bundled and readable here.
///
/// The same clause is why the text is the real thing rather than a summary: §4(a) asks
/// for "a copy of this License", and a paraphrase is not a copy.
struct AcknowledgementsView: View {
    var body: some View {
        List {
            Section {
                Text("TrackSense is open source. You are free to use, change and redistribute it — the licence asks in return that this credit travels with it.")
            } footer: {
                Text("Copyright 2026 luthree")
            }

            Section {
                NavigationLink {
                    LicenseTextView(
                        title: "Apache License 2.0",
                        text: BundledText.license
                    )
                } label: {
                    Label {
                        Text("Apache License 2.0")
                    } icon: {
                        SettingsIcon(symbol: "doc.text")
                    }
                }

                NavigationLink {
                    LicenseTextView(
                        title: "Notices",
                        text: BundledText.notice
                    )
                } label: {
                    Label {
                        Text("Notices")
                    } icon: {
                        SettingsIcon(symbol: "info.circle")
                    }
                }
            } header: {
                Text("TrackSense")
            }

            Section {
                Text("The app icon is a derivative of the “tram” symbol from Google's Material Symbols, recoloured and combined with additional elements. The tram shape itself is Google's.")
            } header: {
                Text("Material Symbols")
            } footer: {
                Text("Copyright Google LLC, licensed under the Apache License 2.0 — the same licence as this app, so the text above covers it too.")
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("Acknowledgements")
        .navigationBarTitleDisplayMode(.inline)
        .settingsCloseToolbar()
    }
}

/// A bundled plain-text document, shown whole.
///
/// Monospaced and unwrapped-looking because a licence is a legal document that people
/// compare against the canonical text; reflowing it into body font makes that harder, and
/// the indentation carries the clause numbering.
private struct LicenseTextView: View {
    let title: LocalizedStringKey
    /// Not `body` — that name belongs to `View`, and shadowing it stops the type
    /// conforming at all.
    let text: String

    var body: some View {
        // Scrolls both ways, and the text is left at its natural width rather than
        // constrained to the screen. The canonical licence is hard-wrapped at 80 columns,
        // so letting SwiftUI reflow it to a phone width breaks the wrap a second time and
        // splits the centred heading across lines. Panning sideways keeps the document
        // looking like the document.
        ScrollView([.vertical, .horizontal]) {
            Text(text)
                .font(.system(.footnote, design: .monospaced))
                .textSelection(.enabled)
                .padding()
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .settingsCloseToolbar()
    }
}

/// The licence and notice files, read out of the app bundle.
///
/// They are the repository's own `LICENSE` and `NOTICE`, wired into the Resources build
/// phase by hand rather than copied into the app folder — a second copy is a second thing
/// to forget to update, and a stale licence is worse than an absent one.
enum BundledText {
    static let license = load("LICENSE")
    static let notice = load("NOTICE")

    private static func load(_ name: String) -> String {
        guard let url = Bundle.main.url(forResource: name, withExtension: nil),
              let text = try? String(contentsOf: url, encoding: .utf8) else {
            // Not localized: if this fires the build is misconfigured, and the message is
            // for whoever has to fix it rather than for a passenger.
            return "\(name) is missing from the app bundle."
        }
        return text
    }
}

#Preview {
    NavigationStack { AcknowledgementsView() }
}
