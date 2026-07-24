//
//  ProgramEditorView.swift
//  fit numbers
//
//  Build and edit a program: rename, manage blocks (day/section), add and
//  reorder exercises, edit prescriptions, and group into supersets/circuits.
//

import SwiftUI
import SwiftData

struct ProgramEditorView: View {
    @Bindable var program: Program
    @Environment(\.catalog) private var catalog
    @Environment(\.modelContext) private var context

    @State private var addingTo: Block?
    @State private var editing: ProgrammedExercise?
    @State private var resolved: [Int: CatalogExercise] = [:]
    @State private var showShare = false

    private static let weekdays = ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"]

    var body: some View {
        List {
            Section {
                TextField("Program name", text: $program.name)
                    .font(.headline)
                    .onChange(of: program.name) { program.updatedAt = .now }
            }

            ForEach(program.orderedBlocks) { block in
                blockSection(block)
            }

            Section {
                Button {
                    addBlock()
                } label: {
                    Label("Add block", systemImage: "plus.rectangle.on.rectangle")
                }
            }
        }
        .navigationTitle(program.name.isEmpty ? "Program" : program.name)
        .inlineNavTitle()
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    showShare = true
                } label: {
                    Label("Share", systemImage: "square.and.arrow.up")
                }
                .disabled(program.blocks.allSatisfy { $0.items.isEmpty })
            }
        }
        .sheet(isPresented: $showShare) {
            ShareProgramView(program: program)
        }
        .sheet(item: $addingTo) { block in
            AddExerciseSheet { picked in
                addExercise(picked.id, to: block)
            }
        }
        .sheet(item: $editing) { ex in
            PrescriptionEditorView(exercise: ex)
        }
        .task(id: allIDs) { await resolveNames() }
    }

    // MARK: - Block section

    @ViewBuilder
    private func blockSection(_ block: Block) -> some View {
        Section {
            ForEach(block.orderedItems) { item in
                exerciseRow(item, in: block)
            }
            .onMove { moveItems(in: block, from: $0, to: $1) }
            .onDelete { deleteItems(in: block, at: $0) }

            Button {
                addingTo = block
            } label: {
                Label("Add exercise", systemImage: "plus.circle")
            }
        } header: {
            HStack(spacing: DS.s) {
                TextField("Block name", text: bindingForLabel(block))
                Spacer()
                weekdayMenu(block)
            }
        } footer: {
            if block.items.isEmpty {
                Text("No exercises yet.")
            }
        }
    }

    @ViewBuilder
    private func exerciseRow(_ item: ProgrammedExercise, in block: Block) -> some View {
        let ex = resolved[item.catalogExerciseId]
        Button {
            editing = item
        } label: {
            HStack(spacing: DS.m) {
                VStack(alignment: .leading, spacing: DS.xs) {
                    Text(ex?.name ?? "Exercise #\(item.catalogExerciseId)")
                        .foregroundStyle(.primary)
                    let detail = [item.groupType == .none ? nil : item.groupType.label,
                                  item.prescriptionSummary.isEmpty ? nil : item.prescriptionSummary]
                        .compactMap { $0 }.joined(separator: " · ")
                    if !detail.isEmpty {
                        Text(detail).font(.caption).foregroundStyle(.secondary)
                    }
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.caption).foregroundStyle(.tertiary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu {
            groupMenu(item, in: block)
            Button(role: .destructive) {
                remove(item, from: block)
            } label: { Label("Remove", systemImage: "trash") }
        }
        .accessibilityActions {
            let items = block.orderedItems
            let idx = items.firstIndex { $0.id == item.id } ?? 0
            if idx > 0 { Button("Move up") { move(item, in: block, by: -1) } }
            if idx < items.count - 1 { Button("Move down") { move(item, in: block, by: 1) } }
            Button("Remove", role: .destructive) { remove(item, from: block) }
        }
        .accessibilityHint("Double-tap to edit sets and reps")
    }

    @ViewBuilder
    private func groupMenu(_ item: ProgrammedExercise, in block: Block) -> some View {
        let items = block.orderedItems
        if let idx = items.firstIndex(where: { $0.id == item.id }), idx > 0 {
            Menu {
                ForEach([GroupType.superset, .circuit, .dropset]) { type in
                    Button(type.label) { group(item, with: items[idx - 1], as: type) }
                }
            } label: { Label("Group with previous", systemImage: "link") }
        }
        if item.groupType != .none {
            Button {
                item.groupType = .none
                item.groupId = nil
                touch()
            } label: { Label("Ungroup", systemImage: "link.badge.plus") }
        }
    }

    private func weekdayMenu(_ block: Block) -> some View {
        Menu {
            Button("None") { block.weekday = nil; touch() }
            ForEach(Array(Self.weekdays.enumerated()), id: \.offset) { idx, name in
                Button(name) { block.weekday = idx; touch() }
            }
        } label: {
            Text(block.weekday.map { Self.weekdays[$0] } ?? "Day")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    // MARK: - Bindings & mutations

    private func bindingForLabel(_ block: Block) -> Binding<String> {
        Binding(
            get: { block.label ?? "" },
            set: { block.label = $0.isEmpty ? nil : $0; touch() }
        )
    }

    private var allIDs: [Int] {
        program.blocks.flatMap { $0.items.map(\.catalogExerciseId) }.sorted()
    }

    private func resolveNames() async {
        let ids = Array(Set(allIDs))
        resolved = catalog?.exercises(ids: ids) ?? [:]
    }

    private func addBlock() {
        let block = Block(order: program.blocks.count, label: "Day \(program.blocks.count + 1)")
        block.program = program
        program.blocks.append(block)
        touch()
    }

    private func addExercise(_ catalogId: Int, to block: Block) {
        let item = ProgrammedExercise(order: block.items.count, catalogExerciseId: catalogId)
        item.block = block
        block.items.append(item)
        touch()
    }

    /// VoiceOver-friendly single-step move.
    private func move(_ item: ProgrammedExercise, in block: Block, by delta: Int) {
        var items = block.orderedItems
        guard let idx = items.firstIndex(where: { $0.id == item.id }) else { return }
        let target = idx + delta
        guard items.indices.contains(target) else { return }
        items.swapAt(idx, target)
        for (i, it) in items.enumerated() { it.order = i }
        touch()
    }

    private func moveItems(in block: Block, from: IndexSet, to: Int) {
        var items = block.orderedItems
        items.move(fromOffsets: from, toOffset: to)
        for (i, item) in items.enumerated() { item.order = i }
        touch()
    }

    private func deleteItems(in block: Block, at offsets: IndexSet) {
        let items = block.orderedItems
        for i in offsets { context.delete(items[i]) }
        touch()
    }

    private func remove(_ item: ProgrammedExercise, from block: Block) {
        context.delete(item)
        touch()
    }

    private func group(_ item: ProgrammedExercise, with previous: ProgrammedExercise, as type: GroupType) {
        let gid = previous.groupId ?? nextGroupId()
        previous.groupId = gid
        previous.groupType = type
        item.groupId = gid
        item.groupType = type
        touch()
    }

    private func nextGroupId() -> Int {
        let existing = program.blocks.flatMap { $0.items.compactMap(\.groupId) }
        return (existing.max() ?? 0) + 1
    }

    private func touch() { program.updatedAt = .now }
}

// MARK: - Add-exercise sheet

private struct AddExerciseSheet: View {
    let onPick: (CatalogExercise) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ExercisePickerView(onPick: { picked in
                onPick(picked)
                dismiss()
            })
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
    }
}
