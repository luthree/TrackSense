//
//  Theme.swift
//  TrackSense
//

import SwiftUI
import UIKit

/// The app follows iOS Settings: a flat grouped background, opaque cards with a generous
/// corner radius, tinted icon tiles.
///
/// Surfaces are solid rather than translucent on purpose. A card you can see through
/// reads as something floating *over* content, and on these screens the card **is** the
/// content. Liquid Glass survives in exactly one place, and not by our doing: iOS 26
/// renders icon-only toolbar items as circular glass by itself, which is what the
/// system's own Settings looks like too. Don't reintroduce it on panels.
enum Theme {
    /// The radius iOS 26 gives an inset-grouped section. Anything smaller reads as an
    /// older iOS and stops matching the screens it sits next to.
    static let cardCornerRadius: CGFloat = 26
    /// For controls sitting *inside* a card, which have to look nested rather than equal.
    static let innerCornerRadius: CGFloat = 14

    static let iconSize: CGFloat = 30
    static let iconCornerRadius: CGFloat = 8

    /// One tint for every row icon rather than a colour per row. Settings can afford a
    /// rainbow because it has sixty rows and the colour is a landmark; this app has four,
    /// and varying them would imply categories that do not exist.
    static let iconTint = Color(red: 0.53, green: 0.47, blue: 0.60)
}

extension View {
    /// An opaque grouped card — the fill the system uses behind a settings section.
    func cardSurface(cornerRadius: CGFloat = Theme.cardCornerRadius) -> some View {
        background(
            Color(.secondarySystemGroupedBackground),
            in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        )
    }

    /// A recessed control inside a card. Text fields, mostly.
    func fieldSurface(cornerRadius: CGFloat = Theme.innerCornerRadius) -> some View {
        background(
            Color(.tertiarySystemFill),
            in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        )
    }
}

/// The flat page background. Cards only read as physical if what is behind them does not
/// compete — which is why this replaced the gradient that used to live here.
struct PageBackground: View {
    var body: some View {
        Color(.systemGroupedBackground).ignoresSafeArea()
    }
}

/// The tinted rounded square iOS Settings puts in front of every row.
struct SettingsIcon: View {
    let symbol: String
    var tint: Color = Theme.iconTint

    var body: some View {
        RoundedRectangle(cornerRadius: Theme.iconCornerRadius, style: .continuous)
            .fill(tint)
            .frame(width: Theme.iconSize, height: Theme.iconSize)
            .overlay {
                Image(systemName: symbol)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.white)
            }
    }
}

/// Motion for a card appearing or disappearing.
///
/// A spring with a little overshoot rather than an ease: a card that arrives and stops
/// dead reads as a switch being flipped rather than something settling into place.
extension Animation {
    static var cardReveal: Animation {
        .spring(response: 0.45, dampingFraction: 0.72)
    }
}

extension AnyTransition {
    /// Cards grow into place from slightly small, anchored at the top so one appearing in
    /// a stack pushes downward — the direction the eye expects.
    static var cardAppear: AnyTransition {
        .scale(scale: 0.94, anchor: .top).combined(with: .opacity)
    }
}
