//
//  PrescriptionEditorView.swift
//  fit numbers
//
//  Edit the prescription for one programmed exercise: sets, rep range, rest,
//  RPE, tempo and a device-local note.
//

import SwiftUI

struct PrescriptionEditorView: View {
    @Bindable var exercise: ProgrammedExercise
    @Environment(\.catalog) private var catalog
    @Environment(\.dismiss) private var dismiss
    @State private var exerciseName: String?

    var body: some View {
        NavigationStack {
            Form {
                Section("Sets & reps") {
                    Toggle("Track sets & reps", isOn: setsEnabled)
                    if exercise.sets != nil {
                        Stepper("Sets: \(exercise.sets ?? 0)", value: setsBinding, in: 1...20)
                            .dsNumeric()
                        Stepper("Reps from: \(exercise.repsLow ?? 0)", value: repsLowBinding, in: 1...60)
                        Stepper("Reps to: \(exercise.repsHigh ?? 0)", value: repsHighBinding,
                                in: (exercise.repsLow ?? 1)...80)
                    }
                }

                Section("Rest") {
                    Toggle("Track rest", isOn: restEnabled)
                    if let r = exercise.restSec {
                        Stepper("Rest: \(restLabel(r))", value: restBinding, in: 0...900, step: 15)
                            .dsNumeric()
                    }
                }

                Section("Intensity") {
                    Toggle("RPE", isOn: rpeEnabled)
                    if exercise.rpeTimes10 != nil {
                        Stepper("RPE: \(rpeLabel)", value: rpeBinding, in: 50...100, step: 5)
                            .dsNumeric()
                    }
                    Toggle("Tempo", isOn: tempoEnabled)
                    if exercise.tempo != nil {
                        tempoStepper("Eccentric", tempoBinding(\.eccentric))
                        tempoStepper("Pause (bottom)", tempoBinding(\.pauseBottom))
                        tempoStepper("Concentric", tempoBinding(\.concentric))
                        tempoStepper("Pause (top)", tempoBinding(\.pauseTop))
                    }
                }

                Section {
                    TextField("Note", text: noteBinding, axis: .vertical)
                        .lineLimit(1...4)
                } header: {
                    Text("Note")
                } footer: {
                    Text("Notes stay on this device and are not included in share codes.")
                }
            }
            .scrollContentBackground(.hidden)
            .task {
                exerciseName = await catalog?.exercise(id: exercise.catalogExerciseId)?.name
            }
            .navigationTitle(exerciseName ?? "Exercise")
            .inlineNavTitle()
            .appSurface()
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        exercise.block?.program?.updatedAt = .now
                        dismiss()
                    }
                    .buttonStyle(.glassProminent)
                }
            }
        }
    }

    // MARK: - Bindings

    private var setsEnabled: Binding<Bool> {
        Binding(get: { exercise.sets != nil }, set: { on in
            if on { exercise.sets = 3; exercise.repsLow = 8; exercise.repsHigh = 12 }
            else { exercise.sets = nil; exercise.repsLow = nil; exercise.repsHigh = nil }
        })
    }
    private var setsBinding: Binding<Int> {
        Binding(get: { exercise.sets ?? 3 }, set: { exercise.sets = $0 })
    }
    private var repsLowBinding: Binding<Int> {
        Binding(get: { exercise.repsLow ?? 8 }, set: {
            exercise.repsLow = $0
            if let hi = exercise.repsHigh, hi < $0 { exercise.repsHigh = $0 }
        })
    }
    private var repsHighBinding: Binding<Int> {
        Binding(get: { exercise.repsHigh ?? (exercise.repsLow ?? 8) }, set: { exercise.repsHigh = $0 })
    }

    private var restEnabled: Binding<Bool> {
        Binding(get: { exercise.restSec != nil }, set: { exercise.restSec = $0 ? 90 : nil })
    }
    private var restBinding: Binding<Int> {
        Binding(get: { exercise.restSec ?? 90 }, set: { exercise.restSec = $0 })
    }

    private var rpeEnabled: Binding<Bool> {
        Binding(get: { exercise.rpeTimes10 != nil }, set: { exercise.rpeTimes10 = $0 ? 80 : nil })
    }
    private var rpeBinding: Binding<Int> {
        Binding(get: { exercise.rpeTimes10 ?? 80 }, set: { exercise.rpeTimes10 = $0 })
    }

    private var tempoEnabled: Binding<Bool> {
        Binding(get: { exercise.tempo != nil }, set: { exercise.tempo = $0 ? .standard : nil })
    }
    private func tempoBinding(_ key: WritableKeyPath<Tempo, Int>) -> Binding<Int> {
        Binding(
            get: { exercise.tempo?[keyPath: key] ?? 0 },
            set: { var t = exercise.tempo ?? .standard; t[keyPath: key] = $0; exercise.tempo = t }
        )
    }

    private var noteBinding: Binding<String> {
        Binding(get: { exercise.note ?? "" }, set: { exercise.note = $0.isEmpty ? nil : $0 })
    }

    // MARK: - Formatting

    private func tempoStepper(_ title: String, _ binding: Binding<Int>) -> some View {
        Stepper("\(title): \(binding.wrappedValue)", value: binding, in: 0...9)
            .dsNumeric()
    }

    private func restLabel(_ s: Int) -> String {
        s % 60 == 0 ? "\(s / 60)m" : (s > 60 ? "\(s / 60)m \(s % 60)s" : "\(s)s")
    }

    private var rpeLabel: String {
        let v = Double(exercise.rpeTimes10 ?? 80) / 10
        return v.truncatingRemainder(dividingBy: 1) == 0 ? String(Int(v)) : String(v)
    }
}
