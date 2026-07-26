//
//  DesignSystem.swift
//  fit numbers
//
//  A monochrome design system built on Liquid Glass (iOS 26).
//
//  There is no accent colour. Hierarchy is carried by three things instead:
//  type weight, spacing, and how much glass sits between the content and the
//  backdrop. The one exception is destructive actions, which stay red — that
//  is a safety signal, not decoration, and removing it would make deleting a
//  program look identical to cancelling.
//
//  Glass only reads as glass when there is something behind it to refract, so
//  a very low-contrast grey mesh sits under everything. It is deliberately
//  almost invisible on its own; its job is to give the glass edges something
//  to bend.
//
//  The app is called Fit Numbers, so numerals are the identity: every figure
//  the user reads uses monospaced digits and animates by rolling rather than
//  cross-fading.
//

import SwiftUI

enum DS {
    // Spacing — 4pt base scale.
    static let xs: CGFloat = 4
    static let s: CGFloat = 8
    static let m: CGFloat = 12
    static let l: CGFloat = 16
    static let xl: CGFloat = 24
    static let xxl: CGFloat = 36

    /// Radii are concentric: a row inside a card uses `rowCorner` so the two
    /// curves stay parallel instead of fighting each other.
    static let cardCorner: CGFloat = 24
    static let rowCorner: CGFloat = 14

    static let minTouch: CGFloat = 44

    /// Shared spacing for `GlassEffectContainer`, which decides how close two
    /// glass shapes must be before they merge into one.
    static let glassSpacing: CGFloat = 14
}

// MARK: - Backdrop

/// The grey mesh the whole app floats on. Two stops of the system background
/// plus a hint of `.secondary`, so it adapts to light and dark automatically
/// and never introduces a hue.
struct AppBackdrop: View {
    /// Shades of the label colour over the system background: monochrome by
    /// construction, correct in light and dark, and free of any UIKit-only
    /// colour so the same code builds for macOS and visionOS.
    private static let shades: [Color] = [
        .primary.opacity(0.00), .primary.opacity(0.05), .primary.opacity(0.00),
        .primary.opacity(0.06), .primary.opacity(0.02), .primary.opacity(0.07),
        .primary.opacity(0.01), .primary.opacity(0.06), .primary.opacity(0.03),
    ]

    var body: some View {
        Rectangle()
            .fill(.background)
            .overlay {
                MeshGradient(
                    width: 3,
                    height: 3,
                    points: [
                        [0.0, 0.0], [0.5, 0.0], [1.0, 0.0],
                        [0.0, 0.5], [0.5, 0.5], [1.0, 0.5],
                        [0.0, 1.0], [0.5, 1.0], [1.0, 1.0],
                    ],
                    colors: Self.shades
                )
            }
            .overlay { DoodleBackdrop() }
            .ignoresSafeArea()
    }
}

// MARK: - Glass surfaces

extension View {
    /// A raised panel: the main content surface.
    func glassCard(corner: CGFloat = DS.cardCorner) -> some View {
        glassEffect(.regular, in: .rect(cornerRadius: corner))
    }

    /// A tappable row inside a card. `interactive` gives Liquid Glass its
    /// press response, so rows feel like objects rather than text.
    func glassRow(corner: CGFloat = DS.rowCorner) -> some View {
        glassEffect(.regular.interactive(), in: .rect(cornerRadius: corner))
    }

    /// A pill for short, secondary information (weekday, filter count).
    func glassPill() -> some View {
        font(.footnote.weight(.medium))
            .padding(.horizontal, DS.m)
            .padding(.vertical, DS.s)
            .glassEffect(.regular, in: .capsule)
    }

    /// Standard page treatment: backdrop behind, monochrome tint on top so
    /// system controls stop being blue.
    func appSurface() -> some View {
        background(AppBackdrop())
            .tint(.primary)
    }

    /// Lets the backdrop show through a `List` and spaces the rows so each one
    /// reads as its own pane rather than a table row.
    ///
    /// Adds clearance below the last row: the ad banner is stacked under the
    /// content in a plain `VStack` rather than a safe-area inset, so the List
    /// has no idea anything sits beneath it. Without this, the final row
    /// (e.g. "Add block") ends up flush against the ad bar with no gap,
    /// making it easy to mis-tap while scrolling.
    @ViewBuilder
    func glassList() -> some View {
        #if os(iOS)
        scrollContentBackground(.hidden).listRowSpacing(DS.s)
            .contentMargins(.bottom, DS.xxl, for: .scrollContent)
        #else
        scrollContentBackground(.hidden)
        #endif
    }

    /// Applied to a `Section`: strips the table chrome so the rows inside can
    /// be glass panes. The glass itself goes on the row *content* via
    /// `glassRowContent()` — used as a row background it sits in front of the
    /// label in the compositing order and blurs the text into illegibility.
    func glassListSection() -> some View {
        listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
            .listRowInsets(.init(top: 0, leading: DS.l, bottom: 0, trailing: DS.l))
    }

    /// Turns a row's content into a glass pane. Owns its padding, because the
    /// list's own insets are removed by `glassListSection()`.
    func glassRowContent() -> some View {
        padding(.horizontal, DS.l)
            .padding(.vertical, DS.m)
            .frame(maxWidth: .infinity, alignment: .leading)
            .glassEffect(.regular.interactive(), in: .rect(cornerRadius: DS.rowCorner))
    }
}

// MARK: - Typography

extension View {
    /// Screen title inside content (not the navigation bar).
    func dsTitle() -> some View {
        font(.largeTitle.weight(.semibold))
            .tracking(-0.5)
    }

    /// Group heading — small, wide-tracked, quiet.
    func dsSectionHeader() -> some View {
        font(.caption.weight(.semibold))
            .tracking(0.8)
            .textCase(.uppercase)
            .foregroundStyle(.secondary)
    }

    /// Any figure the user reads. Monospaced so columns line up and numbers
    /// do not jitter as they change; `.numericText` rolls the digits.
    func dsNumeric() -> some View {
        monospacedDigit()
            .contentTransition(.numericText())
    }
}
