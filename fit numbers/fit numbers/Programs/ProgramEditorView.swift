//
//  ProgramEditorView.swift
//  fit numbers
//
//  Build and edit a program: rename, manage blocks (day/section), add, reorder
//  and remove exercises, edit prescriptions, and group into supersets/circuits.
//

import SwiftUI
import SwiftData

struct ProgramEditorView: View {
    @Bindable var program: Program
    @Environment(\.catalog) private var catalog
    @Environment(\.modelContext) private var context

    /// One presentation source. Three stacked `.sheet` modifiers can race each
    /// other and re-trigger the off-window large-title snapshot warning that
    /// `ProgramsView` was already restructured to avoid.
    private enum ActiveSheet: Identifiable {
        case share
        case addExercise(Block)
        case prescription(ProgrammedExercise)

        var id: String {
            switch self {
            case .share:                  return "share"
            case .addExercise(let block): return "add-\(block.id)"
            case .prescription(let item): return "prescription-\(item.id)"
            }
        }
    }

    @State private var activeSheet: ActiveSheet?
    @State private var blockPendingDeletion: Block?
    @State private var resolved: [Int: CatalogExercise] = [:]

    private static let weekdays = ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"]

    var body: some View {
        GlassEffectContainer(spacing: DS.glassSpacing) {
            List {
                Section {
                    TextField("Program name", text: $program.name)
                        .font(.title3.weight(.semibold))
                        .onChange(of: program.name) { program.updatedAt = .now }
                        .glassRowContent()
                }
                .glassListSection()

                ForEach(program.orderedBlocks) { block in
                    blockSection(block)
                }

                Section {
                    Button {
                        addBlock()
                    } label: {
                        Label("Add block", systemImage: "plus.rectangle.on.rectangle")
                            .glassRowContent()
                    }
                    .buttonStyle(.plain)
                }
                .glassListSection()
            }
            .glassList()
        }
        .navigationTitle(program.name.isEmpty ? "Program" : program.name)
        .inlineNavTitle()
        .appSurface()
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    activeSheet = .share
                } label: {
                    Label("Share", systemImage: "square.and.arrow.up")
                }
                .disabled(program.blocks.allSatisfy { $0.items.isEmpty })
            }
        }
        .sheet(item: $activeSheet) { sheet in
            switch sheet {
            case .share:
                ShareProgramView(program: program)
            case .addExercise(let block):
                AddExerciseSheet { picked in
                    addExercise(picked.id, to: block)
                }
            case .prescription(let item):
                PrescriptionEditorView(exercise: item)
            }
        }
        .confirmationDialog(
            "Delete “\(blockPendingDeletion?.displayTitle ?? "")”?",
            isPresented: Binding(
                get: { blockPendingDeletion != nil },
                set: { if !$0 { blockPendingDeletion = nil } }
            ),
            titleVisibility: .visible,
            presenting: blockPendingDeletion
        ) { block in
            Button("Delete Block", role: .destructive) { deleteBlock(block) }
            Button("Cancel", role: .cancel) { blockPendingDeletion = nil }
        } message: { block in
            let n = block.items.count
            Text("This also removes \(n) exercise\(n == 1 ? "" : "s").")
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
                activeSheet = .addExercise(block)
            } label: {
                Label("Add exercise", systemImage: "plus.circle")
                    .font(.subheadline)
                    .glassRowContent()
            }
            .buttonStyle(.plain)
        } header: {
            HStack(spacing: DS.s) {
                TextField("Block name", text: bindingForLabel(block))
                    .font(.subheadline.weight(.semibold))
                Spacer(minLength: DS.s)
                weekdayMenu(block)
                blockMenu(block)
            }
            .padding(.bottom, DS.xs)
        } footer: {
            if block.items.isEmpty {
                Text("No exercises yet.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .glassListSection()
    }

    @ViewBuilder
    private func exerciseRow(_ item: ProgrammedExercise, in block: Block) -> some View {
        let ex = resolved[item.catalogExerciseId]
        Button {
            activeSheet = .prescription(item)
        } label: {
            HStack(spacing: DS.m) {
                VStack(alignment: .leading, spacing: DS.xs) {
                    Text(ex?.name ?? "Exercise #\(item.catalogExerciseId)")
                        .foregroundStyle(.primary)
                    let detail = [item.groupType == .none ? nil : item.groupType.label,
                                  item.prescriptionSummary.isEmpty ? nil : item.prescriptionSummary]
                        .compactMap { $0 }.joined(separator: " · ")
                    if !detail.isEmpty {
                        Text(detail)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .dsNumeric()
                    }
                    // A note is only worth writing if you can see it without
                    // opening the exercise, so it sits right under the row.
                    if let note = item.note, !note.isEmpty {
                        Text(note)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .italic()
                            .lineLimit(3)
                            .multilineTextAlignment(.leading)
                    }
                }
                Spacer(minLength: DS.s)
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
            }
            .glassRowContent()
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
                .glassPill()
                .foregroundStyle(.secondary)
        }
    }

    private func blockMenu(_ block: Block) -> some View {
        let blocks = program.orderedBlocks
        let idx = blocks.firstIndex { $0.id == block.id }
        return Menu {
            if let idx, idx > 0 {
                Button {
                    moveBlock(block, by: -1)
                } label: { Label("Move up", systemImage: "arrow.up") }
            }
            if let idx, idx < blocks.count - 1 {
                Button {
                    moveBlock(block, by: 1)
                } label: { Label("Move down", systemImage: "arrow.down") }
            }
            Button(role: .destructive) {
                requestDeleteBlock(block)
            } label: { Label("Delete block", systemImage: "trash") }
        } label: {
            Image(systemName: "ellipsis.circle")
                .font(.body)
                .foregroundStyle(.secondary)
        }
        .accessibilityLabel("Actions for \(block.displayTitle)")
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
        resolved = await catalog?.exercises(ids: ids) ?? [:]
    }

    // MARK: Blocks

    private func addBlock() {
        let block = Block(order: program.nextBlockOrder,
                          label: "Day \(program.blocks.count + 1)")
        block.program = program
        program.blocks.append(block)
        touch()
    }

    private func moveBlock(_ block: Block, by delta: Int) {
        var blocks = program.orderedBlocks
        guard let idx = blocks.firstIndex(where: { $0.id == block.id }) else { return }
        let target = idx + delta
        guard blocks.indices.contains(target) else { return }
        blocks.swapAt(idx, target)
        for (i, b) in blocks.enumerated() { b.order = i }
        touch()
    }

    /// Deleting an empty block is trivially undoable by adding another, so only
    /// a block that would take exercises with it asks for confirmation.
    private func requestDeleteBlock(_ block: Block) {
        if block.items.isEmpty {
            deleteBlock(block)
        } else {
            blockPendingDeletion = block
        }
    }

    private func deleteBlock(_ block: Block) {
        let id = block.id
        context.delete(block)          // cascades to the block's exercises
        program.renumberBlocks(excluding: [id])
        blockPendingDeletion = nil
        touch()
    }

    // MARK: Exercises

    private func addExercise(_ catalogId: Int, to block: Block) {
        let item = ProgrammedExercise(order: block.nextItemOrder, catalogExerciseId: catalogId)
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
        delete(Set(offsets.map { items[$0].id }), from: block)
    }

    private func remove(_ item: ProgrammedExercise, from block: Block) {
        delete([item.id], from: block)
    }

    /// Deletes items and closes the gaps they leave in `order`.
    private func delete(_ ids: Set<PersistentIdentifier>, from block: Block) {
        for item in block.orderedItems where ids.contains(item.id) {
            context.delete(item)
        }
        block.renumberItems(excluding: ids)
        touch()
    }

    // MARK: Grouping

    private func group(_ item: ProgrammedExercise, with previous: ProgrammedExercise, as type: GroupType) {
        guard let gid = previous.groupId
                ?? program.nextGroupId(limit: ShareCodec.maxGroupId) else { return }
        previous.groupId = gid
        previous.groupType = type
        item.groupId = gid
        item.groupType = type
        touch()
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
