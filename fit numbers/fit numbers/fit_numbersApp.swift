//
//  fit_numbersApp.swift
//  fit numbers
//
//  Created by Barıştıran on 24.07.2026.
//

import SwiftUI
import SwiftData

@main
struct fit_numbersApp: App {
    /// Opened once and shared through the environment. The catalog is read-only.
    private let catalog = CatalogStore()
    @State private var store: StoreOpenOutcome
    /// Set when the user chooses to carry on in a store that saves nothing.
    @State private var acceptedTemporaryStore = false

    init() {
        _store = State(initialValue: FitNumbersPersistence.open())
    }

    var body: some Scene {
        WindowGroup {
            content
                .environment(\.catalog, catalog)
                .task { startAdsIfNeeded() }
        }
    }

    /// Consent first, then the ad SDK. Kept here so it runs once per launch
    /// rather than per screen.
    private func startAdsIfNeeded() {
        #if os(iOS)
        AdConsent.shared.startIfNeeded()
        #endif
    }

    @ViewBuilder
    private var content: some View {
        switch store {
        case .ready(let container):
            ProgramsView()
                .modelContainer(container)
                .withAdBanner()

        case .temporary(let container, let error):
            if acceptedTemporaryStore {
                // Stacked rather than a safe-area inset: the inset would be
                // applied outside the navigation stack and sit on top of the
                // navigation bar instead of above it.
                VStack(spacing: 0) {
                    temporaryStoreBanner
                    ProgramsView()
                        .modelContainer(container)
                        .withAdBanner()
                }
            } else {
                StoreFailureView(
                    error: error,
                    onRetry: reopenStore,
                    onContinueWithoutSaving: { acceptedTemporaryStore = true }
                )
            }

        case .unavailable(let error):
            StoreFailureView(error: error, onRetry: reopenStore,
                             onContinueWithoutSaving: nil)
        }
    }

    private var temporaryStoreBanner: some View {
        Text("Temporary session — nothing you change is being saved.")
            .font(.footnote.weight(.medium))
            .padding(.vertical, DS.s)
            .padding(.horizontal, DS.l)
            .frame(maxWidth: .infinity)
            .background(.orange.opacity(0.25))
    }

    private func reopenStore() {
        store = FitNumbersPersistence.open()
        acceptedTemporaryStore = false
    }
}
