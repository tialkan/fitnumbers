//
//  CatalogStoreTests.swift
//  fit numbersTests
//
//  Integration tests for the immutable SQLite catalog bundled with the app.
//

import XCTest
@testable import fit_numbers

final class CatalogStoreTests: XCTestCase {
    private var catalog: CatalogStore!

    override func setUpWithError() throws {
        catalog = try XCTUnwrap(CatalogStore(), "The bundled catalog.sqlite should open read-only.")
    }

    func testBundledCatalogHasStableIDSpace() {
        let all = catalog.search(text: "", filter: ExerciseFilter())

        XCTAssertEqual(all.count, 2_225)
        XCTAssertEqual(Set(all.map(\.id)).count, 2_225)
        XCTAssertEqual(all.map(\.id).min(), 1)
        XCTAssertEqual(all.map(\.id).max(), 2_225)
    }

    func testKnownPermanentIDResolves() throws {
        let exercise = try XCTUnwrap(catalog.exercise(id: 149))

        XCTAssertEqual(exercise.code, "HRK-0149")
        XCTAssertEqual(exercise.name, "Barbell Bench Press")
        XCTAssertEqual(exercise.region, .chest)
        XCTAssertEqual(exercise.equipmentClass, .freeWeights)
    }

    func testFTSPrefixSearchFindsKnownExercise() {
        let results = catalog.search(text: "barb ben", filter: ExerciseFilter())

        XCTAssertTrue(results.contains { $0.id == 149 })
    }

    func testCombinedFacetsAreAppliedTogether() {
        let filter = ExerciseFilter(
            regions: [.chest],
            classes: [.freeWeights],
            environments: [.depends]
        )
        let results = catalog.search(text: "", filter: filter)

        XCTAssertFalse(results.isEmpty)
        XCTAssertTrue(results.allSatisfy {
            $0.region == .chest &&
                $0.equipmentClass == .freeWeights &&
                $0.environments.contains(.depends)
        })
    }

    func testUnknownAndBulkLookups() {
        XCTAssertNil(catalog.exercise(id: 999_999))

        let resolved = catalog.exercises(ids: [1, 149, 2_225, 999_999])
        XCTAssertEqual(Set(resolved.keys), [1, 149, 2_225])
        XCTAssertEqual(resolved[1]?.name, "3/4 Sit-Up")
        XCTAssertEqual(resolved[2_225]?.name, "Zottman Preacher Curl")
    }

    func testFTSQuerySanitisesPunctuation() {
        XCTAssertEqual(CatalogStore.ftsQuery(from: #"  Bench "press" + BAR!  "#),
                       "bench* press* bar*")
        XCTAssertEqual(CatalogStore.ftsQuery(from: "— / +"), "")
    }
}
