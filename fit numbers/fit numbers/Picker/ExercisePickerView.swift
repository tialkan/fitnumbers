//
//  ExercisePickerView.swift
//  fit numbers
//
//  Search the catalogue and pick an exercise for a block.
//
//  Search only — no facets. The catalogue is names and aliases, with no muscle
//  or equipment data to filter on, so the search field carries the whole
//  screen. It earns that: 1,444 aliases mean short forms, abbreviations and
//  Turkish names all land on the right exercise.
//

import SwiftUI

struct ExercisePickerView: View {
    /// When set, tapping a row calls this instead of just selecting.
    var onPick: ((CatalogExercise) -> Void)? = nil

    @Environment(\.catalog) private var catalog
    @State private var query = ""
    @State private var results: [CatalogExercise] = []
    /// Suppresses the empty state until the first query has actually run —
    /// otherwise "No Results" flashes during the opening debounce.
    @State private var hasLoaded = false
    @State private var totalCount = 0

    private var searchPrompt: String {
        totalCount > 0 ? "Search \(totalCount.formatted()) exercises" : "Search exercises"
    }

    var body: some View {
        GlassEffectContainer(spacing: DS.glassSpacing) {
            List(results) { ex in
                row(for: ex).glassListSection()
            }
            .glassList()
        }
        .navigationTitle("Exercises")
        .searchable(text: $query, prompt: searchPrompt)
        .appSurface()
        .overlay {
            if hasLoaded && results.isEmpty {
                ContentUnavailableView.search(text: query)
            }
        }
        .task(id: query) {
            // Debounce so rapid typing doesn't hammer SQLite.
            try? await Task.sleep(for: .milliseconds(150))
            guard !Task.isCancelled else { return }
            let found = await catalog?.search(text: query) ?? []
            guard !Task.isCancelled else { return }
            results = found
            hasLoaded = true
            if totalCount == 0 { totalCount = await catalog?.exerciseCount() ?? 0 }
        }
    }

    @ViewBuilder
    private func row(for ex: CatalogExercise) -> some View {
        if let onPick {
            Button { onPick(ex) } label: { ExerciseRow(exercise: ex) }
                .buttonStyle(.plain)
        } else {
            ExerciseRow(exercise: ex)
        }
    }
}

private struct ExerciseRow: View {
    let exercise: CatalogExercise

    var body: some View {
        Text(exercise.name)
            .font(.body)
            .lineLimit(2)
            .frame(maxWidth: .infinity, alignment: .leading)
            .glassRowContent()
            .accessibilityLabel(exercise.name)
    }
}
