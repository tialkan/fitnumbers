//
//  View+Platform.swift
//  fit numbers
//
//  Small cross-platform shims so the same views compile on iOS, iPadOS and
//  macOS. iOS-only navigation-bar APIs are applied conditionally.
//

import SwiftUI

extension View {
    /// Applies the inline navigation-title style on platforms that support it.
    @ViewBuilder
    func inlineNavTitle() -> some View {
        #if os(iOS)
        self.navigationBarTitleDisplayMode(.inline)
        #else
        self
        #endif
    }

    /// Applies medium/large sheet detents where supported (iOS/iPadOS).
    @ViewBuilder
    func mediumLargeDetents() -> some View {
        #if os(iOS)
        self.presentationDetents([.medium, .large])
        #else
        self
        #endif
    }
}
