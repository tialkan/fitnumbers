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
    private let modelContainer: ModelContainer

    init() {
        do {
            modelContainer = try FitNumbersPersistence.makeContainer()
        } catch {
            fatalError("Unable to open the Fit Numbers data store: \(error)")
        }
    }

    var body: some Scene {
        WindowGroup {
            ProgramsView()
                .environment(\.catalog, catalog)
        }
        .modelContainer(modelContainer)
    }
}
