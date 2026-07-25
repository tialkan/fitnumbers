//
//  CatalogStoreTests.swift
//  fit numbersTests
//
//  Integration tests for the immutable SQLite catalog bundled with the app.
//  `CatalogStore` is an actor, so every query is awaited.
//

import XCTest
@testable import fit_numbers

final class CatalogStoreTests: XCTestCase {
    private var catalog: CatalogStore!

    override func setUpWithError() throws {
        catalog = try XCTUnwrap(CatalogStore(), "The bundled catalog.sqlite should open read-only.")
    }

    func testBundledCatalogHasStableIDSpace() async {
        let all = await catalog.search(text: "", filter: ExerciseFilter())

        XCTAssertEqual(all.count, 2_225)
        XCTAssertEqual(Set(all.map(\.id)).count, 2_225)
        XCTAssertEqual(all.map(\.id).min(), 1)
        XCTAssertEqual(all.map(\.id).max(), 2_225)
    }

    func testKnownPermanentIDResolves() async throws {
        // Hoisted: XCTUnwrap takes an autoclosure, which can't contain `await`.
        let found = await catalog.exercise(id: 149)
        let exercise = try XCTUnwrap(found)

        XCTAssertEqual(exercise.code, "HRK-0149")
        XCTAssertEqual(exercise.name, "Barbell Bench Press")
        XCTAssertEqual(exercise.region, .chest)
        XCTAssertEqual(exercise.equipmentClass, .freeWeights)
    }

    func testFTSPrefixSearchFindsKnownExercise() async {
        let results = await catalog.search(text: "barb ben", filter: ExerciseFilter())

        XCTAssertTrue(results.contains { $0.id == 149 })
    }

    func testCombinedFacetsAreAppliedTogether() async {
        let filter = ExerciseFilter(
            regions: [.chest],
            classes: [.freeWeights],
            environments: [.depends]
        )
        let results = await catalog.search(text: "", filter: filter)

        XCTAssertFalse(results.isEmpty)
        XCTAssertTrue(results.allSatisfy {
            $0.region == .chest &&
                $0.equipmentClass == .freeWeights &&
                $0.environments.contains(.depends)
        })
    }

    func testUnknownAndBulkLookups() async {
        let missing = await catalog.exercise(id: 999_999)
        XCTAssertNil(missing)

        let resolved = await catalog.exercises(ids: [1, 149, 2_225, 999_999])
        XCTAssertEqual(Set(resolved.keys), [1, 149, 2_225])
        XCTAssertEqual(resolved[1]?.name, "3/4 Sit-Up")
        XCTAssertEqual(resolved[2_225]?.name, "Zottman Preacher Curl")
    }

    /// A share code can reference up to 4,096 exercises, which is past SQLite's
    /// bound-variable ceiling if the lookup is issued as a single statement.
    func testBulkLookupChunksPastTheSQLiteVariableLimit() async {
        let ids = Array(1...2_225)
        let resolved = await catalog.exercises(ids: ids)

        XCTAssertEqual(resolved.count, 2_225)
        XCTAssertEqual(resolved[1]?.name, "3/4 Sit-Up")
        XCTAssertEqual(resolved[2_225]?.name, "Zottman Preacher Curl")
    }

    func testEmptyBulkLookupHitsNoDatabase() async {
        let resolved = await catalog.exercises(ids: [])
        XCTAssertTrue(resolved.isEmpty)
    }

    // MARK: Data quality

    /// A third of the catalog used to carry no body region, which both showed
    /// as "Unspecified" on every row and hid those exercises from the
    /// muscle-group filter. Region is now derived from the primary muscle.
    func testEveryExerciseHasARealRegion() async {
        let all = await catalog.search(text: "", filter: ExerciseFilter())

        let unspecified = all.filter { $0.region == .unspecified }
        XCTAssertTrue(unspecified.isEmpty,
                      "\(unspecified.count) exercises still have no region, e.g. "
                      + unspecified.prefix(3).map(\.name).joined(separator: ", "))
    }

    /// Every filterable region must actually return something, otherwise the
    /// filter offers a facet that can only ever show an empty list.
    func testEveryFilterableRegionMatchesExercises() async {
        for region in MuscleRegion.filterable {
            let hits = await catalog.search(text: "", filter: ExerciseFilter(regions: [region]))
            XCTAssertFalse(hits.isEmpty, "no exercises in region \(region.rawValue)")
        }
    }

    /// Five names carried "45в°" — a degree sign encoded as UTF-8 and read back
    /// as CP1251. These are English names; Cyrillic means fresh encoding damage.
    func testNamesAreFreeOfEncodingDamage() async {
        let all = await catalog.search(text: "", filter: ExerciseFilter())
        let cyrillic = CharacterSet(charactersIn: "\u{0400}"..."\u{04FF}")

        let damaged = all.filter { exercise in
            [exercise.name, exercise.altNames.joined()]
                .contains { $0.rangeOfCharacter(from: cyrillic) != nil }
        }
        XCTAssertTrue(damaged.isEmpty,
                      "mojibake in: " + damaged.prefix(3).map(\.name).joined(separator: ", "))
    }

    func testFTSQuerySanitisesPunctuation() {
        XCTAssertEqual(CatalogStore.ftsQuery(from: #"  Bench "press" + BAR!  "#),
                       "bench* press* bar*")
        XCTAssertEqual(CatalogStore.ftsQuery(from: "— / +"), "")
    }
}
