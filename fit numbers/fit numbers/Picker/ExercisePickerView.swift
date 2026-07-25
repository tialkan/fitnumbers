//
//  ExercisePickerView.swift
//  fit numbers
//
//  Search + faceted filtering over the catalog. Used both to browse the
//  library and (later) to add exercises to a program via `onPick`.
//

import SwiftUI

struct ExercisePickerView: View {
    /// When set, tapping a row calls this instead of pushing the detail view.
    var onPick: ((CatalogExercise) -> Void)? = nil

    @Environment(\.catalog) private var catalog
    @State private var query = ""
    @State private var filter = ExerciseFilter()
    @State private var results: [CatalogExercise] = []
    @State private var showFilters = false
    /// Suppresses the empty state until the first query has actually run —
    /// otherwise "No Results" flashes during the opening debounce.
    @State private var hasLoaded = false
    @State private var totalCount = 0

    private var searchPrompt: String {
        totalCount > 0 ? "Search \(totalCount.formatted()) exercises" : "Search exercises"
    }

    private var activeFilterCount: Int {
        filter.regions.count + filter.classes.count + filter.environments.count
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
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    showFilters = true
                } label: {
                    Label("Filter", systemImage: activeFilterCount > 0
                          ? "line.3.horizontal.decrease.circle.fill"
                          : "line.3.horizontal.decrease.circle")
                }
                .buttonStyle(.glass)
                .accessibilityLabel(activeFilterCount > 0
                                    ? "Filters, \(activeFilterCount) active" : "Filters")
            }
        }
        .overlay {
            if hasLoaded && results.isEmpty {
                ContentUnavailableView.search(text: query)
            }
        }
        .sheet(isPresented: $showFilters) {
            FilterSheet(filter: $filter)
        }
        .task(id: SearchKey(text: query, filter: filter)) {
            // Debounce so rapid typing doesn't hammer SQLite.
            try? await Task.sleep(for: .milliseconds(150))
            guard !Task.isCancelled else { return }
            let found = await catalog?.search(text: query, filter: filter) ?? []
            guard !Task.isCancelled else { return }
            results = found
            hasLoaded = true
            if totalCount == 0 { totalCount = await catalog?.exerciseCount() ?? 0 }
        }
    }

    @ViewBuilder
    private func row(for ex: CatalogExercise) -> some View {
        if let onPick {
            Button { onPick(ex) } label: { ExerciseRow(exercise: ex).glassRowContent() }
                .buttonStyle(.plain)
        } else {
            NavigationLink(value: ex) { ExerciseRow(exercise: ex) }
                .glassRowContent()
        }
    }

    private struct SearchKey: Equatable {
        let text: String
        let filter: ExerciseFilter
    }
}

private struct ExerciseRow: View {
    let exercise: CatalogExercise
    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(exercise.name)
                .font(.body)
                .lineLimit(1)
            Text("\(exercise.region.label)  ·  \(exercise.equipmentClass.label)")
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(exercise.name), \(exercise.region.label), \(exercise.equipmentClass.label)")
    }
}

// MARK: - Filter sheet

private struct FilterSheet: View {
    @Binding var filter: ExerciseFilter
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section("Muscle group") {
                    ForEach(MuscleRegion.filterable) { region in
                        toggleRow(region.label, isOn: filter.regions.contains(region)) { on in
                            if on { filter.regions.insert(region) } else { filter.regions.remove(region) }
                        }
                    }
                }
                Section("Equipment") {
                    ForEach(EquipmentClass.allCases) { cls in
                        toggleRow(cls.label, isOn: filter.classes.contains(cls)) { on in
                            if on { filter.classes.insert(cls) } else { filter.classes.remove(cls) }
                        }
                    }
                }
                Section("Where") {
                    ForEach(TrainingEnvironment.allCases) { env in
                        toggleRow(env.label, isOn: filter.environments.contains(env)) { on in
                            if on { filter.environments.insert(env) } else { filter.environments.remove(env) }
                        }
                    }
                }
            }
            .navigationTitle("Filters")
            .inlineNavTitle()
            .appSurface()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Clear") { filter = ExerciseFilter() }
                        .disabled(filter.isEmpty)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }.bold()
                }
            }
        }
        .mediumLargeDetents()
    }

    private func toggleRow(_ title: String, isOn: Bool, _ set: @escaping (Bool) -> Void) -> some View {
        Button {
            set(!isOn)
        } label: {
            HStack {
                Text(title).foregroundStyle(.primary)
                Spacer()
                if isOn { Image(systemName: "checkmark").foregroundStyle(.tint) }
            }
        }
        .accessibilityAddTraits(isOn ? [.isSelected] : [])
    }
}
