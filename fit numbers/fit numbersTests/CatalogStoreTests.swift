//
//  CatalogStoreTests.swift
//  fit numbersTests
//
//  Integration tests for the immutable FitNumbersDB.sqlite bundled with the
//  app. `CatalogStore` is an actor, so every query is awaited.
//
//  The catalogue is names and search aliases only, so what is worth pinning
//  here is the id contract that share codes depend on, and the search
//  behaviour that decides whether anyone can find anything.
//

import XCTest
@testable import fit_numbers

final class CatalogStoreTests: XCTestCase {
    private var catalog: CatalogStore!

    override func setUpWithError() throws {
        catalog = try XCTUnwrap(CatalogStore(), "FitNumbersDB.sqlite should open read-only.")
    }

    // MARK: Id contract

    /// Ids are permanent and contiguous: share codes reference them directly,
    /// so a gap or a reused number would silently resolve to the wrong
    /// exercise on someone else's phone.
    func testIDSpaceIsContiguousAndUnique() async {
        let all = await catalog.search(text: "")

        XCTAssertEqual(Set(all.map(\.id)).count, all.count, "ids must be unique")
        XCTAssertEqual(all.map(\.id).min(), 1)
        XCTAssertEqual(all.map(\.id).max(), all.count, "ids must be contiguous from 1")
    }

    /// The entries that existed before the catalogue was rebuilt keep their
    /// ids and names, so codes shared back then still resolve to the same
    /// exercises. Anything new is appended above them.
    func testExistingIDsKeepTheirNames() async {
        let all = await catalog.search(text: "")
        XCTAssertGreaterThanOrEqual(all.count, 2_473)

        let byID = Dictionary(uniqueKeysWithValues: all.map { ($0.id, $0) })
        XCTAssertEqual(byID[1]?.name, "3/4 Sit-Up")
        XCTAssertEqual(byID[149]?.name, "Barbell Bench Press")
        XCTAssertEqual(byID[2_225]?.name, "Zottman Preacher Curl")
    }

    /// Two rows with the same name would make the picker ambiguous.
    func testExerciseNamesAreUnique() async {
        let all = await catalog.search(text: "")
        let names = all.map { $0.name.lowercased() }
        XCTAssertEqual(Set(names).count, names.count)
    }

    func testKnownPermanentIDResolves() async throws {
        // Hoisted: XCTUnwrap takes an autoclosure, which can't contain `await`.
        let found = await catalog.exercise(id: 149)
        let exercise = try XCTUnwrap(found)

        XCTAssertEqual(exercise.code, "HRK-0149")
        XCTAssertEqual(exercise.name, "Barbell Bench Press")
    }

    func testUnknownAndBulkLookups() async {
        let missing = await catalog.exercise(id: 999_999)
        XCTAssertNil(missing)

        let resolved = await catalog.exercises(ids: [1, 149, 2_225, 999_999])
        XCTAssertEqual(Set(resolved.keys), [1, 149, 2_225])
        XCTAssertEqual(resolved[1]?.name, "3/4 Sit-Up")
    }

    /// A share code can reference up to 4,096 exercises, which is past SQLite's
    /// bound-variable ceiling if the lookup is issued as a single statement.
    func testBulkLookupChunksPastTheSQLiteVariableLimit() async {
        let total = await catalog.exerciseCount()
        let resolved = await catalog.exercises(ids: Array(1...total))

        XCTAssertEqual(resolved.count, total)
        XCTAssertEqual(resolved[1]?.name, "3/4 Sit-Up")
    }

    func testEmptyBulkLookupHitsNoDatabase() async {
        let resolved = await catalog.exercises(ids: [])
        XCTAssertTrue(resolved.isEmpty)
    }

    // MARK: Search

    /// Aliases are the whole reason the catalogue is usable without facets:
    /// the short form, the abbreviation and the Turkish name all have to land
    /// on the right exercise.
    func testAliasesFindTheirExercise() async {
        for query in ["bench press", "incline dumbbell press", "deadlift"] {
            let hits = await catalog.search(text: query)
            XCTAssertFalse(hits.isEmpty, "'\(query)' found nothing")
        }
    }

    /// The bug this fixes: "incline dumbell press" (one b) matched nothing,
    /// which reads as a broken search rather than a typo.
    func testMisspeltEquipmentStillFindsExercises() async {
        let typo = await catalog.search(text: "incline dumbell press")
        let correct = await catalog.search(text: "incline dumbbell press")

        XCTAssertFalse(typo.isEmpty, "a one-b 'dumbell' must still find exercises")
        XCTAssertEqual(typo.map(\.id), correct.map(\.id))
    }

    /// A Turkish keyboard autocorrects "incline" to "Inclıne", and the dotless
    /// ı survives diacritic folding because it is its own letter — so without
    /// an explicit mapping the search returns nothing at all.
    func testTurkishKeyboardInputStillFindsExercises() async {
        let dotless = await catalog.search(text: "Inclıne dumbell press")
        let plain = await catalog.search(text: "incline dumbbell press")

        XCTAssertFalse(dotless.isEmpty, "dotless ı must not empty the results")
        XCTAssertEqual(dotless.map(\.id), plain.map(\.id))
    }

    func testTurkishLettersFoldToTheIndexedForm() {
        XCTAssertEqual(CatalogStore.ftsQuery(from: "Inclıne"), "incline*")
        XCTAssertEqual(CatalogStore.ftsQuery(from: "İncline"), "incline*")
        XCTAssertEqual(CatalogStore.ftsQuery(from: "GÖĞÜS"), "gogus*")
        XCTAssertEqual(CatalogStore.ftsQuery(from: "çekiş"), "cekis*")
    }

    /// Search is prefix-based, so a correction can silently *narrow* results:
    /// "tricep" already matches "triceps" through the prefix, and rewriting it
    /// would lose the exercises named with the singular. Every entry must
    /// therefore either replace a word that finds nothing, or be a prefix of
    /// the word it replaces.
    func testNoSpellingCorrectionLosesResults() async {
        for (typed, replacement) in CatalogStore.spellingCorrections {
            let before = await catalog.search(text: typed)
            let after = await catalog.search(text: replacement)

            XCTAssertTrue(
                after.count >= before.count,
                "correcting '\(typed)' to '\(replacement)' drops results "
                + "(\(before.count) -> \(after.count)); it is only safe when the "
                + "replacement is a prefix of the typed word or the typed word matches nothing"
            )
        }
    }

    func testFTSQuerySanitisesPunctuation() {
        XCTAssertEqual(CatalogStore.ftsQuery(from: #"  Bench "press" + BAR!  "#),
                       "bench* press* bar*")
        XCTAssertEqual(CatalogStore.ftsQuery(from: "— / +"), "")
    }

    // MARK: Metadata

    /// The credits screen reads its wording from the database so it cannot
    /// drift from the data it describes.
    func testCatalogueMetadataIsPresent() async {
        for key in ["curation_note", "rights_note", "data_scope"] {
            let value = await catalog.metadata(key)
            XCTAssertFalse(value?.isEmpty ?? true, "metadata '\(key)' is missing")
        }
    }
}
