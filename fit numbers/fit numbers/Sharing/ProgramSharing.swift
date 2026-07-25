//
//  ProgramSharing.swift
//  fit numbers
//
//  Bridges between the persisted SwiftData `Program` and the transport
//  `SharedProgram`, and materialises an imported program into the store.
//

import Foundation
import SwiftData

enum CatalogInfo {
    /// Bumped whenever the bundled catalog's id space changes. Travels in the
    /// share code so importers can flag exercises they don't yet have.
    static let version = 1
}

extension SharedProgram {
    /// Build a transport model from a persisted program.
    init(from program: Program) {
        let hasPrescription = program.blocks.contains { block in
            block.items.contains { $0.hasAnyPrescription }
        }
        self.init(
            catalogVersion: CatalogInfo.version,
            name: program.name.isEmpty ? nil : program.name,
            hasPrescription: hasPrescription,
            blocks: program.orderedBlocks.map { block in
                SharedBlock(
                    label: block.label,
                    weekday: block.weekday,
                    items: block.orderedItems.map { item in
                        SharedItem(
                            catalogExerciseId: item.catalogExerciseId,
                            groupType: item.groupType,
                            groupId: item.groupId ?? 0,
                            sets: item.sets,
                            repsLow: item.repsLow,
                            repsHigh: item.repsHigh,
                            restSec: item.restSec,
                            rpeTimes10: item.rpeTimes10,
                            tempo: item.tempo
                        )
                    }
                )
            }
        )
    }

    /// Insert this program into the store as a new `Program`. Returns it.
    @discardableResult
    func insert(into context: ModelContext, nameOverride: String? = nil) -> Program {
        let importedName = nameOverride ?? name ?? "Imported Program"
        let program = Program(name: importedName)
        for (bi, sb) in blocks.enumerated() {
            let block = Block(order: bi, label: sb.label, weekday: sb.weekday)
            block.program = program
            for (ii, si) in sb.items.enumerated() {
                let item = ProgrammedExercise(order: ii, catalogExerciseId: si.catalogExerciseId)
                item.groupType = si.groupType
                item.groupId = si.groupId == 0 ? nil : si.groupId
                item.sets = si.sets
                item.repsLow = si.repsLow
                item.repsHigh = si.repsHigh
                item.restSec = si.restSec
                item.rpeTimes10 = si.rpeTimes10
                item.tempo = si.tempo
                item.block = block
                block.items.append(item)
            }
            program.blocks.append(block)
        }
        context.insert(program)
        return program
    }

    var totalExercises: Int { blocks.reduce(0) { $0 + $1.items.count } }
}

extension ProgrammedExercise {
    var hasAnyPrescription: Bool {
        sets != nil || repsLow != nil || repsHigh != nil
            || restSec != nil || rpeTimes10 != nil || tempo != nil
    }
}

extension Program {
    /// The share code for this program. Throws `ShareCapacityError` when the
    /// program is bigger than a code can carry.
    var shareCode: String {
        get throws { try ShareCodec.encode(SharedProgram(from: self)) }
    }
}
