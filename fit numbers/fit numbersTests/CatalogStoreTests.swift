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

    /// Ids are permanent and contiguous: share codes reference them directly,
    /// so a gap or a reused number would silently resolve to the wrong
    /// exercise on someone else's phone.
    func testBundledCatalogHasStableIDSpace() async {
        let all = await catalog.search(text: "", filter: ExerciseFilter())

        XCTAssertEqual(Set(all.map(\.id)).count, all.count, "ids must be unique")
        XCTAssertEqual(all.map(\.id).min(), 1)
        XCTAssertEqual(all.map(\.id).max(), all.count, "ids must be contiguous from 1")
    }

    /// The original 2,225 entries keep their ids and names for ever. Anything
    /// added later is appended above them, so codes shared before the addition
    /// still resolve to the same exercises.
    func testOriginalIDSpaceIsUnchanged() async {
        let all = await catalog.search(text: "", filter: ExerciseFilter())
        XCTAssertGreaterThanOrEqual(all.count, 2_225)

        let byID = Dictionary(uniqueKeysWithValues: all.map { ($0.id, $0) })
        XCTAssertEqual(byID[1]?.name, "3/4 Sit-Up")
        XCTAssertEqual(byID[149]?.name, "Barbell Bench Press")
        XCTAssertEqual(byID[2_225]?.name, "Zottman Preacher Curl")
    }

    /// Two rows with the same name would look like a bug in the list and make
    /// the picker ambiguous.
    func testExerciseNamesAreUnique() async {
        let all = await catalog.search(text: "", filter: ExerciseFilter())
        let names = all.map { $0.name.lowercased() }
        XCTAssertEqual(Set(names).count, names.count)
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
        let total = await catalog.exerciseCount()
        let resolved = await catalog.exercises(ids: Array(1...total))

        XCTAssertEqual(resolved.count, total)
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

    // MARK: Search spelling

    /// The bug this fixes: "incline dumbell press" (one b) matched nothing,
    /// which reads as a broken search rather than a typo.
    func testMisspeltEquipmentStillFindsExercises() async {
        let typo = await catalog.search(text: "incline dumbell press", filter: ExerciseFilter())
        let correct = await catalog.search(text: "incline dumbbell press", filter: ExerciseFilter())

        XCTAssertFalse(typo.isEmpty, "a one-b 'dumbell' must still find exercises")
        XCTAssertEqual(typo.map(\.id), correct.map(\.id),
                       "the typo should behave exactly like the correct spelling")
    }

    /// Search is prefix-based, so a correction can silently *narrow* results:
    /// "tricep" already matches "triceps" through the prefix, and rewriting it
    /// would lose the exercises named with the singular. Every entry must
    /// therefore either replace a word that finds nothing, or be a prefix of
    /// the word it replaces.
    func testNoSpellingCorrectionLosesResults() async {
        for (typed, replacement) in CatalogStore.spellingCorrections {
            let before = await catalog.search(text: typed, filter: ExerciseFilter())
            let after = await catalog.search(text: replacement, filter: ExerciseFilter())

            XCTAssertTrue(
                after.count >= before.count,
                "correcting '\(typed)' to '\(replacement)' drops results "
                + "(\(before.count) -> \(after.count)); it is only safe when the "
                + "replacement is a prefix of the typed word or the typed word matches nothing"
            )
        }
    }

    /// A Turkish keyboard autocorrects "incline" to "Inclıne", and the dotless
    /// ı survives diacritic folding because it is its own letter — so without
    /// an explicit mapping the search returns nothing at all.
    func testTurkishKeyboardInputStillFindsExercises() async {
        let dotless = await catalog.search(text: "Inclıne dumbell press",
                                           filter: ExerciseFilter())
        let plain = await catalog.search(text: "incline dumbbell press",
                                         filter: ExerciseFilter())

        XCTAssertFalse(dotless.isEmpty, "dotless ı must not empty the results")
        XCTAssertEqual(dotless.map(\.id), plain.map(\.id))
    }

    func testTurkishLettersFoldToTheIndexedForm() {
        XCTAssertEqual(CatalogStore.ftsQuery(from: "Inclıne"), "incline*")
        XCTAssertEqual(CatalogStore.ftsQuery(from: "İncline"), "incline*")
        XCTAssertEqual(CatalogStore.ftsQuery(from: "GÖĞÜS"), "gogus*")
        XCTAssertEqual(CatalogStore.ftsQuery(from: "çekiş"), "cekis*")
    }

    func testFTSQuerySanitisesPunctuation() {
        XCTAssertEqual(CatalogStore.ftsQuery(from: #"  Bench "press" + BAR!  "#),
                       "bench* press* bar*")
        XCTAssertEqual(CatalogStore.ftsQuery(from: "— / +"), "")
    }
}
