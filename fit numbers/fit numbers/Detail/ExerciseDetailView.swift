//
//  ExerciseDetailView.swift
//  fit numbers
//

import SwiftUI

struct ExerciseDetailView: View {
    let exercise: CatalogExercise

    var body: some View {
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
                .listRowBackground(Color.clear)
            }

            Section {
                LabeledContent("Category", value: exercise.category)
                LabeledContent("Region", value: exercise.region.label)
                LabeledContent("Family", value: exercise.family)
                LabeledContent("Equipment class", value: exercise.equipmentClass.label)
            }

            if !exercise.primaryMuscles.isEmpty {
                Section("Primary muscles") {
                    Text(exercise.primaryMuscles.joined(separator: ", "))
                }
            }
            if !exercise.secondaryMuscles.isEmpty {
                Section("Secondary muscles") {
                    Text(exercise.secondaryMuscles.joined(separator: ", "))
                }
            }
            if !exercise.equipment.isEmpty {
                Section("Equipment") {
                    Text(exercise.equipment.joined(separator: ", "))
                }
            }
            if !exercise.environments.isEmpty {
                Section("Where") {
                    Text(exercise.environments.map(\.label).joined(separator: ", "))
                }
            }
            if !exercise.altNames.isEmpty {
                Section("Also known as") {
                    Text(exercise.altNames.joined(separator: ", "))
                }
            }
            if !exercise.attribution.isEmpty {
                Section("Source & license") {
                    Text(exercise.attribution)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .navigationTitle(exercise.name)
        .inlineNavTitle()
    }
}
