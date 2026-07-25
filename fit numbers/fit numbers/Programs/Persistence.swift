//
//  Persistence.swift
//  fit numbers
//
//  Explicit SwiftData schema versioning. Future model changes should add a
//  new VersionedSchema and a MigrationStage instead of silently changing the
//  on-disk store.
//

import SwiftData

enum FitNumbersSchemaV1: VersionedSchema {
    static let versionIdentifier = Schema.Version(1, 0, 0)

    static var models: [any PersistentModel.Type] {
        [Program.self, Block.self, ProgrammedExercise.self]
    }
}

enum FitNumbersMigrationPlan: SchemaMigrationPlan {
    static var schemas: [any VersionedSchema.Type] {
        [FitNumbersSchemaV1.self]
    }

    static var stages: [MigrationStage] {
        []
    }
}

/// How the app's data store opened. Opening can fail for reasons the user can
/// act on — a full disk, a damaged store file — so a failure must never be
/// fatal: an app that traps on launch leaves deleting it as the only way out,
/// which destroys exactly the data the store was protecting.
enum StoreOpenOutcome {
    /// The on-disk store opened; changes are persisted.
    case ready(ModelContainer)
    /// The on-disk store failed but a throwaway in-memory store is available.
    case temporary(ModelContainer, underlyingError: Error)
    /// Nothing could be opened at all.
    case unavailable(Error)
}

enum FitNumbersPersistence {
    static func makeContainer(inMemory: Bool = false) throws -> ModelContainer {
        let schema = Schema(versionedSchema: FitNumbersSchemaV1.self)
        let configuration = ModelConfiguration(
            schema: schema,
            isStoredInMemoryOnly: inMemory
        )
        return try ModelContainer(
            for: schema,
            migrationPlan: FitNumbersMigrationPlan.self,
            configurations: [configuration]
        )
    }

    /// Opens the on-disk store, falling back to a temporary in-memory one.
    /// Never throws — the caller decides what to show for each outcome.
    static func open() -> StoreOpenOutcome {
        let diskError: Error
        do {
            return .ready(try makeContainer())
        } catch {
            diskError = error
        }
        if let fallback = try? makeContainer(inMemory: true) {
            return .temporary(fallback, underlyingError: diskError)
        }
        return .unavailable(diskError)
    }
}
