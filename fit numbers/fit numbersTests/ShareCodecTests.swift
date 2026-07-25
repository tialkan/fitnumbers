//
//  ShareCodecTests.swift
//  fit numbersTests
//
//  Round-trip, corruption, versioning and boundary tests for the share code.
//  These verify Swift encode<->decode consistency (the real guarantee for
//  app-to-app sharing) including the Apple Compression DEFLATE path.
//
//  Runs in the fit numbersTests Unit Testing Bundle target.
//

import XCTest
@testable import fit_numbers

final class ShareCodecTests: XCTestCase {

    private func sampleItem(_ id: Int, presc: Bool = true) -> SharedItem {
        SharedItem(
            catalogExerciseId: id,
            groupType: .none, groupId: 0,
            sets: presc ? 4 : nil,
            repsLow: presc ? 8 : nil,
            repsHigh: presc ? 12 : nil,
            restSec: presc ? 90 : nil,
            rpeTimes10: presc ? 80 : nil,
            tempo: presc ? Tempo(eccentric: 3, pauseBottom: 1, concentric: 2, pauseTop: 0) : nil
        )
    }

    private func forgedCode(flags: UInt8 = 0, content: [UInt8]) -> String {
        var payload = [ShareCodec.version, flags] + content
        let crc = ShareCodec.crc16(payload)
        payload += [UInt8(crc >> 8), UInt8(crc & 0xFF)]
        return "FN1-" + Base32.encode(payload)
    }

    private func varint(_ value: Int) -> [UInt8] {
        var value = UInt(value)
        var bytes: [UInt8] = []
        repeat {
            var byte = UInt8(value & 0x7F)
            value >>= 7
            if value != 0 { byte |= 0x80 }
            bytes.append(byte)
        } while value != 0
        return bytes
    }

    func testRoundTripSimple() throws {
        let program = SharedProgram(
            catalogVersion: 1, name: "PPL", hasPrescription: false,
            blocks: [SharedBlock(label: "Push", weekday: 0,
                                 items: [sampleItem(149, presc: false),
                                         sampleItem(2225, presc: false)])]
        )
        let code = try ShareCodec.encode(program)
        XCTAssertTrue(code.hasPrefix("FN1-"))
        XCTAssertEqual(try ShareCodec.decode(code), program)
    }

    func testRoundTripPrescriptionAndGroups() throws {
        var a = sampleItem(45); a.groupType = .superset; a.groupId = 1
        var b = sampleItem(1200); b.groupType = .superset; b.groupId = 1
        let program = SharedProgram(
            catalogVersion: 3, name: "Hypertrophy 💪", hasPrescription: true,
            blocks: [
                SharedBlock(label: "Day A", weekday: nil, items: [a, b]),
                SharedBlock(label: nil, weekday: 6, items: [sampleItem(900)])
            ]
        )
        let code = try ShareCodec.encode(program)
        XCTAssertEqual(try ShareCodec.decode(code), program)
    }

    func testEmptyProgram() throws {
        let program = SharedProgram(catalogVersion: 1, name: nil,
                                    hasPrescription: false, blocks: [])
        XCTAssertEqual(try ShareCodec.decode(ShareCodec.encode(program)), program)
    }

    func testNameTruncatedToLimit() throws {
        let long = String(repeating: "X", count: 100)
        let program = SharedProgram(catalogVersion: 1, name: long,
                                    hasPrescription: false,
                                    blocks: [SharedBlock(label: nil, weekday: nil,
                                                         items: [sampleItem(1, presc: false)])])
        let decoded = try ShareCodec.decode(ShareCodec.encode(program))
        XCTAssertEqual(decoded.name?.count, ShareCodec.maxName)
    }

    func testUnicodeTruncationAlwaysProducesValidUTF8() throws {
        let program = SharedProgram(
            catalogVersion: 1,
            name: String(repeating: "💪", count: 20),
            hasPrescription: false,
            blocks: [
                SharedBlock(
                    label: String(repeating: "🏋️", count: 20),
                    weekday: nil,
                    items: [sampleItem(1, presc: false)]
                )
            ]
        )

        let decoded = try ShareCodec.decode(ShareCodec.encode(program))
        XCTAssertNotNil(decoded.name)
        XCTAssertLessThanOrEqual(decoded.name!.utf8.count, ShareCodec.maxName)
        XCTAssertNotNil(decoded.blocks.first?.label)
        XCTAssertLessThanOrEqual(decoded.blocks[0].label!.utf8.count, ShareCodec.maxLabel)
    }

    func testChecksumRejectsCorruption() throws {
        let program = SharedProgram(catalogVersion: 1, name: "Test", hasPrescription: true,
                                    blocks: [SharedBlock(label: "A", weekday: 1,
                                                         items: [sampleItem(500), sampleItem(600)])])
        let code = try ShareCodec.encode(program)
        // Flip one payload character.
        var chars = Array(code)
        let idx = 6
        chars[idx] = chars[idx] == "A" ? "B" : "A"
        let corrupted = String(chars)
        XCTAssertThrowsError(try ShareCodec.decode(corrupted)) { error in
            XCTAssertEqual(error as? ShareCodecError, .checksumMismatch)
        }
    }

    func testInvalidFormat() {
        for bad in ["", "hello", "XX1-ABC", "FN"] {
            XCTAssertThrowsError(try ShareCodec.decode(bad))
        }
    }

    // MARK: Encoder-side capacity

    private func capacityProgram(blocks: Int, itemsPerBlock: Int) -> SharedProgram {
        SharedProgram(
            catalogVersion: 1, name: "Cap", hasPrescription: false,
            blocks: (0..<blocks).map { _ in
                SharedBlock(label: nil, weekday: nil,
                            items: (0..<itemsPerBlock).map { sampleItem($0 % 2225 + 1, presc: false) })
            }
        )
    }

    /// The decoder refuses more than `maxBlocks`, so the encoder must refuse to
    /// mint such a code rather than hand the user one nobody can import.
    func testEncodeRejectsTooManyBlocks() {
        let over = capacityProgram(blocks: ShareCodec.maxBlocks + 1, itemsPerBlock: 1)
        XCTAssertEqual(ShareCodec.capacityError(in: over),
                       .tooManyBlocks(count: ShareCodec.maxBlocks + 1, limit: ShareCodec.maxBlocks))
        XCTAssertThrowsError(try ShareCodec.encode(over)) { error in
            XCTAssertEqual(error as? ShareCapacityError,
                           .tooManyBlocks(count: ShareCodec.maxBlocks + 1,
                                          limit: ShareCodec.maxBlocks))
        }
    }

    func testEncodeRejectsTooManyItemsInOneBlock() {
        let over = capacityProgram(blocks: 1, itemsPerBlock: ShareCodec.maxItemsPerBlock + 1)
        XCTAssertThrowsError(try ShareCodec.encode(over)) { error in
            XCTAssertEqual(error as? ShareCapacityError,
                           .tooManyItemsInBlock(count: ShareCodec.maxItemsPerBlock + 1,
                                                limit: ShareCodec.maxItemsPerBlock))
        }
    }

    func testEncodeRejectsTooManyItemsOverall() {
        // Each block is within its own limit; only the total breaches.
        let blocks = ShareCodec.maxTotalItems / ShareCodec.maxItemsPerBlock + 1
        let over = capacityProgram(blocks: blocks, itemsPerBlock: ShareCodec.maxItemsPerBlock)
        XCTAssertThrowsError(try ShareCodec.encode(over)) { error in
            XCTAssertEqual(error as? ShareCapacityError,
                           .tooManyItems(count: blocks * ShareCodec.maxItemsPerBlock,
                                         limit: ShareCodec.maxTotalItems))
        }
    }

    /// Anything the encoder does produce must survive its own decoder — the
    /// asymmetry this guards against is what let the app emit unimportable codes.
    func testEncodeAcceptsExactlyTheDecoderLimits() throws {
        let atLimit = capacityProgram(blocks: ShareCodec.maxBlocks, itemsPerBlock: 1)
        XCTAssertNil(ShareCodec.capacityError(in: atLimit))
        XCTAssertEqual(try ShareCodec.decode(ShareCodec.encode(atLimit)).blocks.count,
                       ShareCodec.maxBlocks)

        let fullBlock = capacityProgram(blocks: 1, itemsPerBlock: ShareCodec.maxItemsPerBlock)
        XCTAssertEqual(try ShareCodec.decode(ShareCodec.encode(fullBlock)).blocks[0].items.count,
                       ShareCodec.maxItemsPerBlock)
    }

    func testRejectsOversizedInputBeforeDecoding() {
        let oversized = "FN1-" + String(repeating: "0", count: ShareCodec.maxInputCharacters)
        XCTAssertThrowsError(try ShareCodec.decode(oversized)) { error in
            XCTAssertEqual(error as? ShareCodecError, .tooLarge)
        }
    }

    func testRejectsUnknownEnvelopeFlags() {
        let code = forgedCode(flags: 0x80, content: [0, 1, 0])
        XCTAssertThrowsError(try ShareCodec.decode(code)) { error in
            XCTAssertEqual(error as? ShareCodecError, .corrupt)
        }
    }

    func testRejectsTooManyBlocksBeforeAllocating() {
        let content: [UInt8] = [0, 1] + varint(ShareCodec.maxBlocks + 1)
        XCTAssertThrowsError(try ShareCodec.decode(forgedCode(content: content))) { error in
            XCTAssertEqual(error as? ShareCodecError, .tooLarge)
        }
    }

    func testRejectsTooManyItemsBeforeAllocating() {
        let content: [UInt8] = [0, 1] + varint(1) + [0] +
            varint(ShareCodec.maxItemsPerBlock + 1)
        XCTAssertThrowsError(try ShareCodec.decode(forgedCode(content: content))) { error in
            XCTAssertEqual(error as? ShareCodecError, .tooLarge)
        }
    }

    func testRejectsOverlongNameAndLabel() {
        let longName = forgedCode(
            flags: 1,
            content: [0, 1, UInt8(ShareCodec.maxName + 1)] +
                Array(repeating: 65, count: ShareCodec.maxName + 1) + [0]
        )
        XCTAssertThrowsError(try ShareCodec.decode(longName)) { error in
            XCTAssertEqual(error as? ShareCodecError, .corrupt)
        }

        let longLabel = forgedCode(
            content: [0, 1, 1, 1, UInt8(ShareCodec.maxLabel + 1)] +
                Array(repeating: 65, count: ShareCodec.maxLabel + 1) + [0]
        )
        XCTAssertThrowsError(try ShareCodec.decode(longLabel)) { error in
            XCTAssertEqual(error as? ShareCodecError, .corrupt)
        }
    }

    func testRejectsInvalidWeekdayAndTrailingBytes() {
        let invalidWeekday = forgedCode(content: [0, 1, 1, 2, 7, 0])
        XCTAssertThrowsError(try ShareCodec.decode(invalidWeekday)) { error in
            XCTAssertEqual(error as? ShareCodecError, .corrupt)
        }

        let trailing = forgedCode(content: [0, 1, 0, 99])
        XCTAssertThrowsError(try ShareCodec.decode(trailing)) { error in
            XCTAssertEqual(error as? ShareCodecError, .corrupt)
        }
    }

    func testRejectsNonCanonicalBase32Padding() {
        XCTAssertThrowsError(try Base32.decode("01")) { error in
            XCTAssertEqual(error as? ShareCodecError, .invalidCharacters)
        }
    }

    func testUnsupportedVersion() {
        var payload: [UInt8] = [2, 0, 0, 0]           // version = 2
        let crc = ShareCodec.crc16(payload)
        payload.append(UInt8(crc >> 8)); payload.append(UInt8(crc & 0xFF))
        let forged = "FN2-" + Base32.encode(payload)
        XCTAssertThrowsError(try ShareCodec.decode(forged)) { error in
            XCTAssertEqual(error as? ShareCodecError, .unsupportedVersion)
        }
    }

    func testAmbiguityNormalisation() throws {
        let program = SharedProgram(catalogVersion: 1, name: "Zero One", hasPrescription: true,
                                    blocks: [SharedBlock(label: "L0", weekday: 2,
                                                         items: [sampleItem(1234)])])
        let code = try ShareCodec.encode(program)
        // User retypes with lowercase and spaces (keeps the FN1 prefix intact).
        let body = code.dropFirst(4).lowercased()
        let spaced = stride(from: 0, to: body.count, by: 4).map { i -> String in
            let start = body.index(body.startIndex, offsetBy: i)
            let end = body.index(start, offsetBy: 4, limitedBy: body.endIndex) ?? body.endIndex
            return String(body[start..<end])
        }.joined(separator: " ")
        let messy = "fn1-" + spaced
        XCTAssertEqual(try ShareCodec.decode(messy), program)
    }

    func testLargeProgramStaysCompact() throws {
        let items = (0..<40).map { sampleItem($0 % 2225 + 1) }
        let program = SharedProgram(catalogVersion: 1, name: "Big", hasPrescription: true,
                                    blocks: [SharedBlock(label: "All", weekday: nil, items: items)])
        let code = try ShareCodec.encode(program)
        // Compression should keep 40 fully-prescribed exercises well under 400 chars.
        XCTAssertLessThan(code.count, 400)
    }

    func testFuzzRoundTrip() throws {
        var rng = SystemRandomNumberGenerator()
        for _ in 0..<500 {
            let hasPresc = Bool.random(using: &rng)
            let nBlocks = Int.random(in: 0...5, using: &rng)
            var blocks: [SharedBlock] = []
            for _ in 0..<nBlocks {
                let nItems = Int.random(in: 0...10, using: &rng)
                var items: [SharedItem] = []
                for _ in 0..<nItems {
                    var it = sampleItem(Int.random(in: 1...2225, using: &rng), presc: hasPresc)
                    it.groupType = [.none, .superset, .circuit, .dropset].randomElement(using: &rng)!
                    it.groupId = Int.random(in: 0...63, using: &rng)
                    items.append(it)
                }
                blocks.append(SharedBlock(label: Bool.random() ? "Blk" : nil,
                                          weekday: Bool.random() ? Int.random(in: 0...6) : nil,
                                          items: items))
            }
            let program = SharedProgram(catalogVersion: Int.random(in: 0...5, using: &rng),
                                        name: Bool.random() ? "P" : nil,
                                        hasPrescription: hasPresc, blocks: blocks)
            XCTAssertEqual(try ShareCodec.decode(ShareCodec.encode(program)), program)
        }
    }
}
