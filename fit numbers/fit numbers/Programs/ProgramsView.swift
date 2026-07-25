//
//  ProgramsView.swift
//  fit numbers
//
//  Adaptive root screen. Compact devices use a push stack; iPad, macOS and
//  other wide layouts keep the program/library list beside the selected detail.
//
//  `sidebarSelection` is the single source of truth for what's open in both
//  layouts, and the compact stack is rebuilt from it when the size class
//  changes — otherwise entering Slide Over would drop the user back to the
//  root list and leaving it would show the welcome screen.
//

import SwiftUI
import SwiftData

struct ProgramsView: View {
    private enum ActiveSheet: String, Identifiable {
        case importProgram
        case settings

        var id: String { rawValue }
    }

    private enum SidebarSelection: Hashable {
        case library
        case program(PersistentIdentifier)
    }

    @Environment(\.modelContext) private var context
    @Query(sort: \Program.updatedAt, order: .reverse) private var programs: [Program]
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    #endif

    @State private var path = NavigationPath()
    @State private var activeSheet: ActiveSheet?
    @State private var sidebarSelection: SidebarSelection?

    var body: some View {
        Group {
            if usesSplitLayout {
                splitLayout
            } else {
                compactLayout
            }
        }
        // A single presentation source avoids competing sheet transitions and
        // UIKit's off-window large-title snapshot warning.
        .sheet(item: $activeSheet) { sheet in
            switch sheet {
            case .importProgram:
                ImportProgramView()
            case .settings:
                SettingsView()
            }
        }
        .onChange(of: usesSplitLayout) { rebuildCompactPath() }
        .onChange(of: path.isEmpty) {
            // Popped back to the root list: nothing is open any more.
            if path.isEmpty && !usesSplitLayout { sidebarSelection = nil }
        }
    }

    /// Puts the compact stack back in step with the selection after a size-class
    /// change. The split layout reads `sidebarSelection` directly, so it needs
    /// no path of its own and the path is left untouched there.
    private func rebuildCompactPath() {
        guard !usesSplitLayout else { return }
        var next = NavigationPath()
        if let sidebarSelection { next.append(sidebarSelection) }
        path = next
    }

    private func select(_ selection: SidebarSelection) {
        sidebarSelection = selection
        var next = NavigationPath()
        next.append(selection)
        path = next
    }

    private var usesSplitLayout: Bool {
        #if os(iOS)
        horizontalSizeClass == .regular
        #else
        true
        #endif
    }

    // MARK: - Compact

    private var compactLayout: some View {
        NavigationStack(path: $path) {
            List {
                Section {
                    pushRow(.library) {
                        Label("Exercise Library", systemImage: "figure.strengthtraining.traditional")
                    }
                    importButton
                }

                compactProgramSection
            }
            .navigationTitle("Fit Numbers")
            .inlineNavTitle()
            .navigationDestination(for: SidebarSelection.self) { selection in
                destination(for: selection)
            }
            .navigationDestination(for: CatalogExercise.self) { exercise in
                ExerciseDetailView(exercise: exercise)
            }
            .toolbar { rootToolbar }
        }
    }

    @ViewBuilder
    private var compactProgramSection: some View {
        Section("Your programs") {
            if programs.isEmpty {
                emptyProgramsRow
            } else {
                ForEach(programs) { program in
                    pushRow(.program(program.persistentModelID)) {
                        programLabel(program)
                    }
                }
                .onDelete(perform: delete)
            }
        }
    }

    /// A row that pushes onto the compact stack. Written as a Button rather
    /// than a NavigationLink so the choice also lands in `sidebarSelection`
    /// and survives a size-class change.
    private func pushRow<Content: View>(
        _ selection: SidebarSelection,
        @ViewBuilder label: () -> Content
    ) -> some View {
        Button {
            select(selection)
        } label: {
            HStack {
                label()
                    .foregroundStyle(.primary)
                Spacer(minLength: DS.s)
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: - Wide / iPad

    private var splitLayout: some View {
        NavigationSplitView {
            List(selection: $sidebarSelection) {
                Section {
                    NavigationLink(value: SidebarSelection.library) {
                        Label("Exercise Library", systemImage: "figure.strengthtraining.traditional")
                    }
                    importButton
                }

                Section("Your programs") {
                    if programs.isEmpty {
                        emptyProgramsRow
                    } else {
                        ForEach(programs) { program in
                            NavigationLink(value: SidebarSelection.program(program.persistentModelID)) {
                                programLabel(program)
                            }
                        }
                        .onDelete(perform: delete)
                    }
                }
            }
            .navigationTitle("Fit Numbers")
            .inlineNavTitle()
            .toolbar { rootToolbar }
        } detail: {
            NavigationStack {
                splitDetail
                    .navigationDestination(for: CatalogExercise.self) { exercise in
                        ExerciseDetailView(exercise: exercise)
                    }
            }
        }
    }

    @ViewBuilder
    private var splitDetail: some View {
        if let sidebarSelection {
            destination(for: sidebarSelection)
        } else {
            welcomeDetail
        }
    }

    /// What a selection shows — the same view in both layouts.
    @ViewBuilder
    private func destination(for selection: SidebarSelection) -> some View {
        switch selection {
        case .library:
            ExercisePickerView()
        case .program(let id):
            if let program = programs.first(where: { $0.persistentModelID == id }) {
                ProgramEditorView(program: program)
            } else {
                welcomeDetail
            }
        }
    }

    private var welcomeDetail: some View {
        ContentUnavailableView(
            "Build your program",
            systemImage: "list.bullet.rectangle",
            description: Text("Select a program or create a new one.")
        )
    }

    // MARK: - Shared UI

    private var importButton: some View {
        Button {
            activeSheet = .importProgram
        } label: {
            Label("Import a shared program", systemImage: "square.and.arrow.down")
        }
    }

    private var emptyProgramsRow: some View {
        ContentUnavailableView(
            "No programs yet",
            systemImage: "list.bullet.rectangle",
            description: Text("Tap + to build your first program.")
        )
        .listRowBackground(Color.clear)
    }

    private func programLabel(_ program: Program) -> some View {
        VStack(alignment: .leading, spacing: DS.xs) {
            Text(program.name).font(.body)
            Text(subtitle(for: program))
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    @ToolbarContentBuilder
    private var rootToolbar: some ToolbarContent {
        ToolbarItem(placement: .primaryAction) {
            Button(action: newProgram) {
                Label("New program", systemImage: "plus")
            }
        }
        ToolbarItem(placement: .cancellationAction) {
            Button {
                activeSheet = .settings
            } label: {
                Label("Settings", systemImage: "gearshape")
            }
        }
    }

    private func subtitle(for program: Program) -> String {
        let blocks = program.blocks.count
        let exercises = program.blocks.reduce(0) { $0 + $1.items.count }
        let blockText = blocks == 1 ? "1 block" : "\(blocks) blocks"
        let exerciseText = exercises == 1 ? "1 exercise" : "\(exercises) exercises"
        return "\(blockText) · \(exerciseText)"
    }

    private func newProgram() {
        let program = Program(name: "New Program")
        let block = Block(order: 0, label: "Day 1")
        block.program = program
        program.blocks.append(block)
        context.insert(program)
        // Save first: an unsaved model's identifier is temporary, and the
        // selection is resolved by looking the identifier up in `programs`.
        try? context.save()
        select(.program(program.persistentModelID))
    }

    private func delete(_ offsets: IndexSet) {
        for index in offsets {
            let program = programs[index]
            if sidebarSelection == .program(program.persistentModelID) {
                sidebarSelection = nil
                path = NavigationPath()
            }
            context.delete(program)
        }
    }
}
