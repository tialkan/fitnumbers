//
//  ProgramsView.swift
//  fit numbers
//
//  Adaptive root screen. Compact devices use a push stack; iPad, macOS and
//  other wide layouts keep the program/library list beside the selected detail.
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
                    NavigationLink {
                        ExercisePickerView()
                    } label: {
                        Label("Exercise Library", systemImage: "figure.strengthtraining.traditional")
                    }
                    importButton
                }

                compactProgramSection
            }
            .navigationTitle("Fit Numbers")
            .inlineNavTitle()
            .navigationDestination(for: Program.self) { program in
                ProgramEditorView(program: program)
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
                    NavigationLink(value: program) {
                        programLabel(program)
                    }
                }
                .onDelete(perform: delete)
            }
        }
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
        switch sidebarSelection {
        case .library:
            ExercisePickerView()
        case .program(let id):
            if let program = programs.first(where: { $0.persistentModelID == id }) {
                ProgramEditorView(program: program)
            } else {
                welcomeDetail
            }
        case nil:
            welcomeDetail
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
        if usesSplitLayout {
            sidebarSelection = .program(program.persistentModelID)
        } else {
            path.append(program)
        }
    }

    private func delete(_ offsets: IndexSet) {
        for index in offsets {
            let program = programs[index]
            if sidebarSelection == .program(program.persistentModelID) {
                sidebarSelection = nil
            }
            context.delete(program)
        }
    }
}
