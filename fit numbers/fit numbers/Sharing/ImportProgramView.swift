//
//  ImportProgramView.swift
//  fit numbers
//
//  Paste a share code, preview the decoded program (resolving exercise names
//  against the local catalog), then add it. Invalid codes show a clear message
//  and never crash.
//

import SwiftUI
import SwiftData

struct ImportProgramView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.catalog) private var catalog
    @Environment(\.dismiss) private var dismiss
    @Query private var existingPrograms: [Program]

    @State private var codeText = ""
    @State private var decoded: SharedProgram?
    @State private var errorMessage: String?
    @State private var resolved: [Int: CatalogExercise] = [:]
    @State private var pendingImport: SharedProgram?
    @State private var conflictingPrograms: [Program] = []
    @State private var showNameConflict = false

    var body: some View {
        NavigationStack {
            Form {
                Section("Paste code") {
                    TextField("FN1-…", text: $codeText, axis: .vertical)
                        .font(.system(.body, design: .monospaced))
                        .lineLimit(2...6)
                    Button {
                        if let c = Clipboard.contents { codeText = c }
                    } label: {
                        Label("Paste from clipboard", systemImage: "doc.on.clipboard")
                    }
                }

                if let errorMessage, !codeText.isEmpty {
                    Section {
                        Label(errorMessage, systemImage: "exclamationmark.triangle")
                            .foregroundStyle(.orange)
                    }
                }

                if let decoded {
                    previewSection(decoded)
                }
            }
            .navigationTitle("Import Program")
            .inlineNavTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add") { addProgram() }
                        .bold()
                        .disabled(decoded == nil)
                }
            }
            .task(id: codeText) {
                // Debounced so a long pasted code isn't decoded and looked up
                // once per keystroke.
                try? await Task.sleep(for: .milliseconds(150))
                guard !Task.isCancelled else { return }
                await decodeCurrent()
            }
            .confirmationDialog(
                "A program named “\(requestedName(for: pendingImport))” already exists.",
                isPresented: $showNameConflict,
                titleVisibility: .visible
            ) {
                Button("Replace Existing", role: .destructive) {
                    replaceAndImport()
                }
                Button("Keep Both") {
                    importKeepingBoth()
                }
                Button("Cancel", role: .cancel) {
                    clearPendingImport()
                }
            } message: {
                Text("Choose whether to replace the existing program or save this one with a unique name.")
            }
        }
    }

    @ViewBuilder
    private func previewSection(_ program: SharedProgram) -> some View {
        let unknown = unknownCount(program)
        Section {
            LabeledContent("Name", value: program.name ?? "Imported Program")
            LabeledContent("Blocks", value: "\(program.blocks.count)")
            LabeledContent("Exercises", value: "\(program.totalExercises)")
            if program.catalogVersion > CatalogInfo.version {
                Label("This program uses a newer exercise catalog. Some exercises may appear as placeholders.",
                      systemImage: "arrow.triangle.2.circlepath")
                    .font(.footnote)
                    .foregroundStyle(.orange)
            }
            if unknown > 0 {
                Label("\(unknown) exercise\(unknown == 1 ? "" : "s") not in your catalog — they'll import as placeholders.",
                      systemImage: "questionmark.circle")
                    .font(.footnote)
                    .foregroundStyle(.orange)
            }
        } header: {
            Text("Preview")
        }

        ForEach(Array(program.blocks.enumerated()), id: \.offset) { _, block in
            Section(blockHeader(block)) {
                ForEach(Array(block.items.enumerated()), id: \.offset) { _, item in
                    VStack(alignment: .leading, spacing: DS.xs) {
                        Text(resolved[item.catalogExerciseId]?.name
                             ?? "Unknown exercise (#\(item.catalogExerciseId))")
                        let summary = item.prescriptionSummary
                        if !summary.isEmpty {
                            Text(summary).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
    }

    private func blockHeader(_ block: SharedBlock) -> String {
        var title = block.label ?? "Block"
        if let wd = block.weekday, (0...6).contains(wd) {
            title += " · " + ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"][wd]
        }
        return title
    }

    private func decodeCurrent() async {
        let trimmed = codeText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { decoded = nil; errorMessage = nil; return }
        do {
            let program = try ShareCodec.decode(trimmed)
            let ids = Array(Set(program.blocks.flatMap { $0.items.map(\.catalogExerciseId) }))
            let names = await catalog?.exercises(ids: ids) ?? [:]
            guard !Task.isCancelled else { return }
            decoded = program
            errorMessage = nil
            resolved = names
        } catch let e as ShareCodecError {
            decoded = nil
            errorMessage = e.message
        } catch {
            decoded = nil
            errorMessage = "The code couldn't be read."
        }
    }

    private func unknownCount(_ program: SharedProgram) -> Int {
        program.blocks.flatMap { $0.items }.filter { resolved[$0.catalogExerciseId] == nil }.count
    }

    private func addProgram() {
        guard let decoded else { return }
        let requested = requestedName(for: decoded)
        let matches = existingPrograms.filter {
            $0.name.compare(
                requested,
                options: [.caseInsensitive, .diacriticInsensitive]
            ) == .orderedSame
        }
        guard !matches.isEmpty else {
            commit { decoded.insert(into: context, nameOverride: requested) }
            return
        }

        pendingImport = decoded
        conflictingPrograms = matches
        showNameConflict = true
    }

    private func replaceAndImport() {
        guard let pendingImport else { return }
        let name = requestedName(for: pendingImport)
        let doomed = conflictingPrograms
        clearPendingImport()
        commit {
            for program in doomed { context.delete(program) }
            pendingImport.insert(into: context, nameOverride: name)
        }
    }

    private func importKeepingBoth() {
        guard let pendingImport else { return }
        let name = uniqueImportedName(for: requestedName(for: pendingImport))
        clearPendingImport()
        commit { pendingImport.insert(into: context, nameOverride: name) }
    }

    /// Applies an import and commits it in one step. Replacing deletes the old
    /// program before inserting the new one, so a failed save must not leave
    /// the sheet dismissed and the original gone — roll back and say why.
    private func commit(_ work: () -> Void) {
        work()
        do {
            try context.save()
            dismiss()
        } catch {
            context.rollback()
            errorMessage = "The program couldn't be saved: \(error.localizedDescription)"
        }
    }

    private func requestedName(for program: SharedProgram?) -> String {
        let trimmed = program?.name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty ? "Imported Program" : trimmed
    }

    private func uniqueImportedName(for base: String) -> String {
        let names = Set(existingPrograms.map {
            $0.name.folding(
                options: [.caseInsensitive, .diacriticInsensitive],
                locale: .current
            )
        })
        var candidate = "\(base) (Imported)"
        var suffix = 2
        while names.contains(candidate.folding(
            options: [.caseInsensitive, .diacriticInsensitive],
            locale: .current
        )) {
            candidate = "\(base) (Imported \(suffix))"
            suffix += 1
        }
        return candidate
    }

    private func clearPendingImport() {
        pendingImport = nil
        conflictingPrograms = []
    }
}

extension SharedItem {
    /// Human summary for the import preview, e.g. "4 × 8–10 · 90s · RPE 8".
    var prescriptionSummary: String {
        var parts: [String] = []
        if let sets {
            if let lo = repsLow {
                let reps = (repsHigh != nil && repsHigh != lo) ? "\(lo)–\(repsHigh!)" : "\(lo)"
                parts.append("\(sets) × \(reps)")
            } else {
                parts.append("\(sets) sets")
            }
        }
        if let restSec { parts.append(restSec % 60 == 0 ? "\(restSec / 60)m" : "\(restSec)s") }
        if let rpeTimes10 {
            let v = Double(rpeTimes10) / 10
            parts.append("RPE \(v.truncatingRemainder(dividingBy: 1) == 0 ? String(Int(v)) : String(v))")
        }
        if groupType != .none { parts.append(groupType.label) }
        return parts.joined(separator: " · ")
    }
}
