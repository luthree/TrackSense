//
//  Theme.swift
//  TrackSense
//
//  Copyright 2026 luthree
//  Licensed under the Apache License, Version 2.0. See LICENSE for the full text.
//

import SwiftUI
import UIKit

/// The app follows iOS Settings, and splits surfaces the same way the system does:
///
/// - **Panels are opaque.** Cards, list sections, notices. A card you can see through
///   reads as something floating *over* content, and on these screens the card **is** the
///   content. Don't put `glassEffect` on a panel.
/// - **Controls are glass.** Buttons and text fields are things you reach for rather than
///   read, and on iOS 26 the system gives them Liquid Glass — including the circular
///   toolbar buttons, which it renders that way without being asked. Below iOS 26 they
///   fall back to bordered styles and a plain fill.
///
/// Every availability check for this lives here; don't scatter `if #available` through
/// the views.
enum Theme {
    /// The radius iOS 26 gives an inset-grouped section. Anything smaller reads as an
    /// older iOS and stops matching the screens it sits next to.
    static let cardCornerRadius: CGFloat = 26
    /// For controls sitting *inside* a card, which have to look nested rather than equal.
    static let innerCornerRadius: CGFloat = 14

    /// 29 pt, measured off iOS Settings itself rather than guessed — every row on that
    /// screen is 87 native pixels at @3x.
    static let iconSize: CGFloat = 29
    static let iconCornerRadius: CGFloat = 7
    static let iconSymbolSize: CGFloat = 14

    /// Settings' own glyphs are drawn light and simple. `.semibold` at this size turns a
    /// symbol into a blob, and anything with a badge or a second element stops being
    /// legible — prefer a plain symbol over an accurate one.
    static let iconSymbolWeight: Font.Weight = .medium

    /// One tint for every row icon rather than a colour per row. Settings can afford a
    /// rainbow because it has sixty rows and the colour is a landmark; this app has four,
    /// and varying them would imply categories that do not exist.
    ///
    /// `AccentColor`, which is `#F7A8B8` in both appearances — the same pink as the app
    /// icon's background, so a tile and the icon are never two shades of almost the same
    /// thing.
    ///
    /// It used to darken to `#E96A95` in light mode, to hold a white glyph at WCAG's 3:1
    /// for non-text. That was dropped because it is a stricter bar than iOS applies to
    /// this exact component: half of Apple's own system colours fail it behind a white
    /// Settings glyph — `systemYellow` sits at 1.51:1, below this pink's 1.87:1. The row
    /// label carries the meaning and the glyph is redundant with it, which is why the
    /// platform treats the tile as decoration. Matching the icon is worth more here than
    /// clearing a threshold the system itself doesn't.
    ///
    /// Any icon tile added later takes this too.
    static let iconTint = Color.accentColor
}

extension View {
    /// An opaque grouped card — the fill the system uses behind a settings section.
    func cardSurface(cornerRadius: CGFloat = Theme.cardCornerRadius) -> some View {
        background(
            Color(.secondarySystemGroupedBackground),
            in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        )
    }

    /// A text field or similar control sitting inside a card.
    func fieldSurface(cornerRadius: CGFloat = Theme.innerCornerRadius) -> some View {
        modifier(
            FieldSurface(shape: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        )
    }

    /// A field shaped like the buttons around it. On a card whose primary action is a
    /// capsule, a squarer field reads as a different family of control.
    func capsuleFieldSurface() -> some View {
        modifier(FieldSurface(shape: Capsule(style: .continuous)))
    }

    /// A true circle, not a capsule that happens to look round.
    ///
    /// A bordered button pads its label asymmetrically — more horizontally than
    /// vertically — so `.capsule` around a square label still comes out an oval.
    /// `.circle` is iOS 17+; below that `.capsule` is as close as the shape vocabulary
    /// gets.
    @ViewBuilder
    func circularButtonShape() -> some View {
        if #available(iOS 17.0, *) {
            buttonBorderShape(.circle)
        } else {
            buttonBorderShape(.capsule)
        }
    }

    @ViewBuilder
    func glassButtonStyle(prominent: Bool = false) -> some View {
        if #available(iOS 26.0, *) {
            if prominent {
                buttonStyle(.glassProminent)
            } else {
                buttonStyle(.glass)
            }
        } else {
            if prominent {
                buttonStyle(.borderedProminent)
            } else {
                buttonStyle(.bordered)
            }
        }
    }
}

struct FieldSurface<S: InsettableShape>: ViewModifier {
    let shape: S

    @ViewBuilder
    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            // `.interactive()` so it responds to touch the way the glass buttons beside
            // it do — a field that stays inert next to controls that flex reads as
            // disabled.
            content.glassEffect(.regular.interactive(), in: shape)
        } else {
            content.background(Color(.tertiarySystemFill), in: shape)
        }
    }
}

/// Drops the keyboard from anywhere.
///
/// Lets a background tap dismiss a field it knows nothing about — the owning view keeps
/// its `FocusState` private, and the resulting focus change flows through its own
/// `onChange`, so whatever was being typed still gets committed rather than discarded.
enum Keyboard {
    static func dismiss() {
        UIApplication.shared.sendAction(
            #selector(UIResponder.resignFirstResponder),
            to: nil,
            from: nil,
            for: nil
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

/// The app icon, shown inside the app.
///
/// **It does not get the Home Screen's glass edge, and cannot.** That treatment is applied
/// by the system when it renders a launcher icon from an Icon Composer `.icon` file;
/// there is no API to ask for the composited result, and `glassEffect` is the wrong tool
/// — it draws a material *behind* its content, so an opaque bitmap on top hides it. This
/// was tried and reverted; don't retry it without a new API to point at.
///
/// The artwork is loaded from its own image set rather than from `AppIcon`. On iOS 26 the
/// launcher asset can resolve to an internal rendition with no `CGImage`, and asking for
/// it by name at runtime risks a crash — keeping a plain copy is the documented way round
/// that.
///
/// The corner radius is the icon's own: iOS masks app icons with a superellipse whose
/// radius is ≈22.4% of the side, so this is a ratio rather than a number.
struct AppIconBadge: View {
    var size: CGFloat

    var body: some View {
        Image("AppIconArt")
            .resizable()
            .aspectRatio(contentMode: .fit)
            .frame(width: size, height: size)
            .clipShape(RoundedRectangle(cornerRadius: size * 0.2237, style: .continuous))
    }
}

/// The tinted rounded square iOS Settings puts in front of every row.
struct SettingsIcon: View {
    let symbol: String
    var tint: Color = Theme.iconTint
    /// Point size, for the glyphs that need to differ from the default.
    ///
    /// A font size sets a glyph's *height*, not its width, so a wide symbol drawn at the
    /// same size as a narrow one runs out to the edges of the tile while the narrow one
    /// sits comfortably inside. Apple draws each Settings icon by hand to a shared
    /// margin; with SF Symbols the nearest equivalent is nudging the size down for the
    /// wide ones. Prefer a compact symbol over this when there is one.
    var size: CGFloat = Theme.iconSymbolSize

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: size, weight: Theme.iconSymbolWeight))
            .foregroundStyle(.white)
            .frame(width: Theme.iconSize, height: Theme.iconSize)
            .modifier(IconTile(tint: tint))
    }
}

/// The tile behind a row icon.
///
/// Tinted glass on iOS 26, which is what gives the edge its specular rim — the tile stops
/// being a flat swatch and picks up the light like the controls elsewhere on the screen.
/// A plain fill below that, where the rim would have to be faked with a border and would
/// look like one.
private struct IconTile: ViewModifier {
    let tint: Color

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: Theme.iconCornerRadius, style: .continuous)
    }

    @ViewBuilder
    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content.glassEffect(.regular.tint(tint), in: shape)
        } else {
            content.background(tint, in: shape)
        }
    }
}

extension ContentTransition {
    /// Digits roll in the direction the value is actually moving.
    ///
    /// Without this, incrementing and decrementing animate identically and the number
    /// stops reading as a quantity that went up or down — it just flickers. `countsDown:`
    /// is iOS 17+; below that the roll is directionless, which is no worse than before.
    static func numeric(countsDown: Bool) -> ContentTransition {
        if #available(iOS 17.0, *) {
            return .numericText(countsDown: countsDown)
        }
        return .numericText()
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
