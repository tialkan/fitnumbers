//
//  ExerciseDetailView.swift
//  fit numbers
//

import SwiftUI

struct ExerciseDetailView: View {
    let exercise: CatalogExercise

    var body: some View {
        GlassEffectContainer(spacing: DS.glassSpacing) {
        List {
            Section {
                VStack(alignment: .leading, spacing: DS.xs) {
                    Text(exercise.name)
                        .font(.title2.weight(.semibold))
                    Text(exercise.region.label)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .padding(.vertical, DS.s)
            }
            .glassListSection()

            Section {
                LabeledContent("Category", value: exercise.category)
                LabeledContent("Region", value: exercise.region.label)
                LabeledContent("Family", value: exercise.family)
                LabeledContent("Equipment class", value: exercise.equipmentClass.label)
            }
            .glassListSection()

            if !exercise.primaryMuscles.isEmpty {
                Section {
                    Text(exercise.primaryMuscles.joined(separator: ", "))
                } header: { Text("Primary muscles").dsSectionHeader() }
                .glassListSection()
            }
            if !exercise.secondaryMuscles.isEmpty {
                Section {
                    Text(exercise.secondaryMuscles.joined(separator: ", "))
                } header: { Text("Secondary muscles").dsSectionHeader() }
                .glassListSection()
            }
            if !exercise.equipment.isEmpty {
                Section {
                    Text(exercise.equipment.joined(separator: ", "))
                } header: { Text("Equipment").dsSectionHeader() }
                .glassListSection()
            }
            if !exercise.environments.isEmpty {
                Section {
                    Text(exercise.environments.map(\.label).joined(separator: ", "))
                } header: { Text("Where").dsSectionHeader() }
                .glassListSection()
            }
            if !exercise.altNames.isEmpty {
                Section {
                    Text(exercise.altNames.joined(separator: ", "))
                } header: { Text("Also known as").dsSectionHeader() }
                .glassListSection()
            }
            if !exercise.attribution.isEmpty {
                Section {
                    Text(exercise.attribution)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                } header: { Text("Source & license").dsSectionHeader() }
                .glassListSection()
            }
        }
        .glassList()
        }
        .navigationTitle(exercise.name)
        .inlineNavTitle()
        .appSurface()
    }
}
