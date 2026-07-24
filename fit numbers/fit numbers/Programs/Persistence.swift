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
}
