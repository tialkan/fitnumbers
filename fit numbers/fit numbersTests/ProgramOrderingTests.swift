//
//  ProgramOrderingTests.swift
//  fit numbersTests
//
//  Invariants the share code depends on and that nothing else enforces:
//
//  * `order` stays unique and contiguous across delete/add cycles, for blocks
//    and exercises alike. `orderedItems`/`orderedBlocks` sort on `order` and
//    `sorted(by:)` is not stable, so a duplicate makes the sequence
//    non-deterministic — in the editor and in the emitted code.
//  * group ids stay inside the six bits the format carries them in.
//

import XCTest
import SwiftData
@testable import fit_numbers

final class ProgramOrderingTests: XCTestCase {
    private func makeBlock(itemCount: Int, in context: ModelContext) -> Block {
        let program = Program(name: "Ordering")
        let block = Block(order: 0, label: "Day 1")
        block.program = program
        for i in 0..<itemCount {
            let item = ProgrammedExercise(order: i, catalogExerciseId: 100 + i)
            item.block = block
            block.items.append(item)
        }
        program.blocks.append(block)
        context.insert(program)
        return block
    }

    func testDeletingMiddleItemKeepsOrdersContiguous() throws {
        let context = ModelContext(try FitNumbersPersistence.makeContainer(inMemory: true))
        let block = makeBlock(itemCount: 3, in: context)

        let middle = block.orderedItems[1]
        context.delete(middle)
        block.renumberItems(excluding: [middle.id])

        let orders = block.orderedItems
            .filter { $0.id != middle.id }
            .map(\.order)
        XCTAssertEqual(orders, [0, 1])
    }

    /// The original defect: delete the middle item, then add a new one. With
    /// `items.count` as the next order the new item collided with the survivor.
    func testAddingAfterDeletionDoesNotReuseAnExistingOrder() throws {
        let context = ModelContext(try FitNumbersPersistence.makeContainer(inMemory: true))
        let block = makeBlock(itemCount: 3, in: context)

        let middle = block.orderedItems[1]
        context.delete(middle)
        block.renumberItems(excluding: [middle.id])
        try context.save()

        let added = ProgrammedExercise(order: block.nextItemOrder, catalogExerciseId: 999)
        added.block = block
        block.items.append(added)
        try context.save()

        let orders = block.orderedItems.map(\.order)
        XCTAssertEqual(orders, [0, 1, 2])
        XCTAssertEqual(Set(orders).count, orders.count, "orders must stay unique")
        XCTAssertEqual(block.orderedItems.last?.catalogExerciseId, 999,
                       "the newly added exercise must sort last")
    }

    func testRenumberingRepairsAPreExistingCollision() throws {
        let context = ModelContext(try FitNumbersPersistence.makeContainer(inMemory: true))
        let block = makeBlock(itemCount: 3, in: context)

        // A store written before the fix can already hold duplicate orders.
        block.orderedItems[2].order = 1
        block.renumberItems()

        XCTAssertEqual(block.orderedItems.map(\.order), [0, 1, 2])
    }

    // MARK: Blocks

    func testDeletingABlockKeepsRemainingBlockOrdersContiguous() throws {
        let context = ModelContext(try FitNumbersPersistence.makeContainer(inMemory: true))
        let program = Program(name: "Split")
        for i in 0..<3 {
            let block = Block(order: i, label: "Day \(i + 1)")
            block.program = program
            program.blocks.append(block)
        }
        context.insert(program)

        let middle = program.orderedBlocks[1]
        context.delete(middle)
        program.renumberBlocks(excluding: [middle.id])
        try context.save()

        let added = Block(order: program.nextBlockOrder, label: "Day 3")
        added.program = program
        program.blocks.append(added)
        try context.save()

        let orders = program.orderedBlocks.map(\.order)
        XCTAssertEqual(orders, [0, 1, 2])
        XCTAssertEqual(Set(orders).count, orders.count, "block orders must stay unique")
        XCTAssertEqual(program.orderedBlocks.last?.label, "Day 3")
    }

    // MARK: Group ids

    /// The share format carries a group id in six bits with 0 meaning "not
    /// grouped", so ids must never leave 1...63 — past that the encoder's mask
    /// would wrap one to 0 and the superset would vanish from the code.
    func testGroupIdsStayInsideTheSixBitsTheShareFormatHas() throws {
        let context = ModelContext(try FitNumbersPersistence.makeContainer(inMemory: true))
        let block = makeBlock(itemCount: 0, in: context)
        let program = try XCTUnwrap(block.program)

        var assigned: [Int] = []
        for i in 0..<ShareCodec.maxGroupId {
            let id = try XCTUnwrap(program.nextGroupId(limit: ShareCodec.maxGroupId),
                                   "id \(i + 1) should still be available")
            let item = ProgrammedExercise(order: block.nextItemOrder, catalogExerciseId: 100)
            item.block = block
            item.groupId = id
            item.groupType = .superset
            block.items.append(item)
            assigned.append(id)
        }

        XCTAssertEqual(assigned, Array(1...ShareCodec.maxGroupId))
        XCTAssertNil(program.nextGroupId(limit: ShareCodec.maxGroupId),
                     "with every id taken the allocator must refuse, not wrap to 0")
    }

    func testGroupIdAllocatorReusesIdsFreedByUngrouping() throws {
        let context = ModelContext(try FitNumbersPersistence.makeContainer(inMemory: true))
        let block = makeBlock(itemCount: 3, in: context)
        let program = try XCTUnwrap(block.program)

        let items = block.orderedItems
        items[0].groupId = 1
        items[1].groupId = 2
        items[2].groupId = 3
        XCTAssertEqual(program.nextGroupId(limit: ShareCodec.maxGroupId), 4)

        items[1].groupId = nil          // ungrouped
        XCTAssertEqual(program.nextGroupId(limit: ShareCodec.maxGroupId), 2)
    }

    func testShareCodeItemOrderSurvivesADeletion() throws {
        let context = ModelContext(try FitNumbersPersistence.makeContainer(inMemory: true))
        let block = makeBlock(itemCount: 3, in: context)
        let program = try XCTUnwrap(block.program)

        let middle = block.orderedItems[1]
        context.delete(middle)
        block.renumberItems(excluding: [middle.id])
        let added = ProgrammedExercise(order: block.nextItemOrder, catalogExerciseId: 999)
        added.block = block
        block.items.append(added)
        try context.save()

        let decoded = try ShareCodec.decode(ShareCodec.encode(SharedProgram(from: program)))
        XCTAssertEqual(decoded.blocks.first?.items.map(\.catalogExerciseId),
                       [100, 102, 999])
    }
}
