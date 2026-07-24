//
//  PersistenceTests.swift
//  fit numbersTests
//
//  Smoke tests for the versioned SwiftData container and import materialisation.
//

import XCTest
import SwiftData
@testable import fit_numbers

final class PersistenceTests: XCTestCase {
    func testVersionedContainerPersistsProgramGraph() throws {
        let container = try FitNumbersPersistence.makeContainer(inMemory: true)
        let context = ModelContext(container)
        let program = Program(name: "Strength")
        let block = Block(order: 0, label: "Day 1", weekday: 0)
        let exercise = ProgrammedExercise(order: 0, catalogExerciseId: 149)
        exercise.sets = 4
        exercise.repsLow = 8
        exercise.repsHigh = 10
        exercise.block = block
        block.items.append(exercise)
        block.program = program
        program.blocks.append(block)
        context.insert(program)
        try context.save()

        let fetched = try context.fetch(FetchDescriptor<Program>())
        XCTAssertEqual(fetched.count, 1)
        XCTAssertEqual(fetched[0].orderedBlocks.first?.orderedItems.first?.catalogExerciseId, 149)
        XCTAssertEqual(fetched[0].orderedBlocks.first?.orderedItems.first?.sets, 4)
    }

    func testSharedProgramCanImportWithNameOverride() throws {
        let container = try FitNumbersPersistence.makeContainer(inMemory: true)
        let context = ModelContext(container)
        let shared = SharedProgram(
            catalogVersion: 1,
            name: "Original",
            hasPrescription: false,
            blocks: [
                SharedBlock(
                    label: "A",
                    weekday: 2,
                    items: [
                        SharedItem(
                            catalogExerciseId: 149,
                            groupType: .none,
                            groupId: 0
                        )
                    ]
                )
            ]
        )

        shared.insert(into: context, nameOverride: "Original (Imported)")
        try context.save()

        let fetched = try context.fetch(FetchDescriptor<Program>())
        XCTAssertEqual(fetched.first?.name, "Original (Imported)")
        XCTAssertEqual(fetched.first?.orderedBlocks.first?.weekday, 2)
        XCTAssertEqual(fetched.first?.orderedBlocks.first?.orderedItems.first?.catalogExerciseId, 149)
    }
}
