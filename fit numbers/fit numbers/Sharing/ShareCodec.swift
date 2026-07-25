//
//  ShareCodec.swift
//  fit numbers
//
//  Encodes/decodes a program to a compact, self-contained share code:
//
//      FN1-<crockford-base32(payload)>
//
//  Pipeline: canonical byte serialisation -> optional raw DEFLATE (Apple
//  Compression, COMPRESSION_ZLIB) -> CRC-16 -> Crockford Base32. The content
//  bytes, the encoder's capacity limits and every decoder rejection rule are
//  mirrored by Tools/sharecodec_ref.py, which is the CI test oracle; any change
//  here needs the matching change there.
//
//  All decoding is bounds-checked and throws typed errors; it never traps.
//  Encoding refuses programs the decoder would reject, so the app can never
//  hand out a code it wouldn't accept back.
//

import Foundation
import Compression

// MARK: - Errors

enum ShareCodecError: Error, Equatable {
    case invalidFormat
    case invalidCharacters
    case checksumMismatch
    case unsupportedVersion
    case tooLarge
    case corrupt

    /// User-facing English message.
    var message: String {
        switch self {
        case .invalidFormat:      return "This doesn't look like a Fit Numbers code."
        case .invalidCharacters:  return "The code contains invalid characters."
        case .checksumMismatch:   return "The code seems incomplete or was copied incorrectly."
        case .unsupportedVersion: return "This code needs a newer version of Fit Numbers."
        case .tooLarge:           return "This program is too large to import safely."
        case .corrupt:            return "The code couldn't be read."
        }
    }
}

/// Why a program can't be turned into a share code. The decoder enforces these
/// same ceilings, so encoding past them would mint a code that no copy of Fit
/// Numbers — this one included — could import.
enum ShareCapacityError: Error, Equatable {
    case tooManyBlocks(count: Int, limit: Int)
    case tooManyItemsInBlock(count: Int, limit: Int)
    case tooManyItems(count: Int, limit: Int)

    /// User-facing English message.
    var message: String {
        switch self {
        case let .tooManyBlocks(count, limit):
            return "This program has \(count) blocks. A share code can carry \(limit)."
        case let .tooManyItemsInBlock(count, limit):
            return "One block has \(count) exercises. A share code can carry \(limit) in a single block."
        case let .tooManyItems(count, limit):
            return "This program has \(count) exercises. A share code can carry \(limit)."
        }
    }
}

// MARK: - Transport model (decoded preview)

struct SharedItem: Equatable {
    var catalogExerciseId: Int
    var groupType: GroupType
    var groupId: Int
    var sets: Int?
    var repsLow: Int?
    var repsHigh: Int?
    var restSec: Int?
    var rpeTimes10: Int?
    var tempo: Tempo?
}

struct SharedBlock: Equatable {
    var label: String?
    var weekday: Int?
    var items: [SharedItem]
}

struct SharedProgram: Equatable {
    var catalogVersion: Int
    var name: String?
    var hasPrescription: Bool
    var blocks: [SharedBlock]
}

// MARK: - Codec

enum ShareCodec {
    static let version: UInt8 = 1
    static let maxName = 40
    static let maxLabel = 24
    static let maxInputCharacters = 131_072
    static let maxInflatedBytes = 1 << 20
    static let maxBlocks = 128
    static let maxItemsPerBlock = 512
    static let maxTotalItems = 4_096
    static let maxCatalogExerciseId = 1_000_000
    /// Group ids travel in six bits, with 0 reserved for "not grouped".
    static let maxGroupId = 63
    private static let noU16: UInt16 = 0xFFFF
    private static let knownFlags: UInt8 = 0b0000_0111

    // MARK: Encode

    /// The reason `program` can't be encoded, or `nil` if it fits.
    static func capacityError(in program: SharedProgram) -> ShareCapacityError? {
        if program.blocks.count > maxBlocks {
            return .tooManyBlocks(count: program.blocks.count, limit: maxBlocks)
        }
        if let oversized = program.blocks.first(where: { $0.items.count > maxItemsPerBlock }) {
            return .tooManyItemsInBlock(count: oversized.items.count, limit: maxItemsPerBlock)
        }
        let total = program.blocks.reduce(0) { $0 + $1.items.count }
        if total > maxTotalItems {
            return .tooManyItems(count: total, limit: maxTotalItems)
        }
        return nil
    }

    /// Throws `ShareCapacityError` for a program the decoder would reject.
    static func encode(_ program: SharedProgram) throws -> String {
        if let problem = capacityError(in: program) { throw problem }

        var content = [UInt8]()
        appendUInt16(&content, UInt16(truncatingIfNeeded: program.catalogVersion))

        let hasName = !(program.name?.isEmpty ?? true)
        if hasName {
            let nb = utf8Prefix(program.name!, maxBytes: maxName)
            content.append(UInt8(nb.count)); content += nb
        }

        putVarint(&content, UInt(program.blocks.count))
        for block in program.blocks {
            let hasLabel = !(block.label?.isEmpty ?? true)
            let hasWeekday = block.weekday != nil
            content.append((hasLabel ? 1 : 0) | (hasWeekday ? 2 : 0))
            if hasLabel {
                let lb = utf8Prefix(block.label!, maxBytes: maxLabel)
                content.append(UInt8(lb.count)); content += lb
            }
            if hasWeekday { content.append(UInt8(clamping: min(max(block.weekday!, 0), 6))) }

            putVarint(&content, UInt(block.items.count))
            for it in block.items {
                putVarint(&content, UInt(max(1, it.catalogExerciseId)))
                let gt = UInt8(it.groupType.rawValue & 0x03)
                let gid = UInt8(it.groupId & 0x3F)
                content.append((gt << 6) | gid)
                if program.hasPrescription {
                    content.append(UInt8(clamping: it.sets ?? 0))
                    content.append(UInt8(clamping: it.repsLow ?? 0))
                    content.append(UInt8(clamping: it.repsHigh ?? 0))
                    appendUInt16(&content, it.restSec.map { UInt16(clamping: $0) } ?? noU16)
                    content.append(UInt8(clamping: it.rpeTimes10 ?? 0))
                    if let t = it.tempo {
                        let packed = (UInt16(t.eccentric & 0xF) << 12)
                            | (UInt16(t.pauseBottom & 0xF) << 8)
                            | (UInt16(t.concentric & 0xF) << 4)
                            | UInt16(t.pauseTop & 0xF)
                        appendUInt16(&content, packed)
                    } else {
                        appendUInt16(&content, noU16)
                    }
                }
            }
        }

        // Optional compression (store whichever is smaller).
        var flags: UInt8 = (hasName ? 1 : 0) | (program.hasPrescription ? 2 : 0)
        var stored = content
        if let comp = rawDeflate(content), comp.count < content.count {
            stored = comp
            flags |= 4
        }

        var payload: [UInt8] = [version, flags] + stored
        appendUInt16(&payload, crc16(payload))
        return "FN1-" + Base32.encode(payload)
    }

    // MARK: Decode

    static func decode(_ code: String) throws -> SharedProgram {
        guard code.utf8.count <= maxInputCharacters else { throw ShareCodecError.tooLarge }
        let raw = normalise(code)
        guard raw.count >= 3, raw.hasPrefix("FN") else { throw ShareCodecError.invalidFormat }

        var vchar = raw[raw.index(raw.startIndex, offsetBy: 2)]
        if vchar == "I" || vchar == "L" { vchar = "1" }
        else if vchar == "O" { vchar = "0" }
        guard let envelopeVersion = vchar.wholeNumberValue, vchar.isNumber else {
            throw ShareCodecError.invalidFormat
        }

        let body = String(raw.dropFirst(3))
        let data = try Base32.decode(body)
        guard data.count >= 4 else { throw ShareCodecError.corrupt }

        let payload = Array(data[..<(data.count - 2)])
        let crcGiven = (UInt16(data[data.count - 2]) << 8) | UInt16(data[data.count - 1])
        guard crc16(payload) == crcGiven else { throw ShareCodecError.checksumMismatch }
        guard payload.count >= 2 else { throw ShareCodecError.corrupt }

        let ver = payload[0]
        guard ver == version, envelopeVersion == Int(version) else {
            throw ShareCodecError.unsupportedVersion
        }
        let flags = payload[1]
        guard flags & ~knownFlags == 0 else { throw ShareCodecError.corrupt }
        let hasName = flags & 1 != 0
        let hasPresc = flags & 2 != 0
        let compressed = flags & 4 != 0

        let storedBytes = Array(payload[2...])
        let content: [UInt8]
        if compressed {
            content = try rawInflate(storedBytes, maxOutput: maxInflatedBytes)
        } else {
            guard storedBytes.count <= maxInflatedBytes else { throw ShareCodecError.tooLarge }
            content = storedBytes
        }

        return try parseContent(content, hasName: hasName, hasPrescription: hasPresc)
    }

    // MARK: Content parsing

    private static func parseContent(_ content: [UInt8],
                                     hasName: Bool,
                                     hasPrescription: Bool) throws -> SharedProgram {
        var r = ByteReader(content)
        let catalogVersion = Int(try r.uint16())

        var name: String? = nil
        if hasName {
            let n = Int(try r.uint8())
            guard n <= maxName else { throw ShareCodecError.corrupt }
            name = try r.utf8(n)
        }

        let blockCount = try r.varint()
        guard blockCount <= maxBlocks else { throw ShareCodecError.tooLarge }
        var blocks: [SharedBlock] = []
        blocks.reserveCapacity(blockCount)
        var totalItems = 0
        for _ in 0..<blockCount {
            let bf = try r.uint8()
            guard bf & ~0b0000_0011 == 0 else { throw ShareCodecError.corrupt }
            var label: String? = nil
            var weekday: Int? = nil
            if bf & 1 != 0 {
                let n = Int(try r.uint8())
                guard n <= maxLabel else { throw ShareCodecError.corrupt }
                label = try r.utf8(n)
            }
            if bf & 2 != 0 {
                let value = Int(try r.uint8())
                guard (0...6).contains(value) else { throw ShareCodecError.corrupt }
                weekday = value
            }

            let itemCount = try r.varint()
            guard itemCount <= maxItemsPerBlock else { throw ShareCodecError.tooLarge }
            totalItems += itemCount
            guard totalItems <= maxTotalItems else { throw ShareCodecError.tooLarge }
            var items: [SharedItem] = []
            items.reserveCapacity(itemCount)
            for _ in 0..<itemCount {
                let eid = try r.varint()
                guard (1...maxCatalogExerciseId).contains(eid) else {
                    throw ShareCodecError.corrupt
                }
                let g = try r.uint8()
                var item = SharedItem(
                    catalogExerciseId: eid,
                    groupType: GroupType(rawValue: Int((g >> 6) & 0x03)) ?? .none,
                    groupId: Int(g & 0x3F)
                )
                if hasPrescription {
                    let s = try r.uint8(); let rl = try r.uint8(); let rh = try r.uint8()
                    let rest = try r.uint16()
                    let rpe = try r.uint8()
                    let tp = try r.uint16()
                    item.sets = s == 0 ? nil : Int(s)
                    item.repsLow = rl == 0 ? nil : Int(rl)
                    item.repsHigh = rh == 0 ? nil : Int(rh)
                    item.restSec = rest == noU16 ? nil : Int(rest)
                    item.rpeTimes10 = rpe == 0 ? nil : Int(rpe)
                    item.tempo = tp == noU16 ? nil : Tempo(
                        eccentric: Int((tp >> 12) & 0xF), pauseBottom: Int((tp >> 8) & 0xF),
                        concentric: Int((tp >> 4) & 0xF), pauseTop: Int(tp & 0xF))
                }
                items.append(item)
            }
            blocks.append(SharedBlock(label: label, weekday: weekday, items: items))
        }
        guard r.isAtEnd else { throw ShareCodecError.corrupt }
        return SharedProgram(catalogVersion: catalogVersion, name: name,
                             hasPrescription: hasPrescription, blocks: blocks)
    }

    // MARK: Helpers

    private static func normalise(_ code: String) -> String {
        code.uppercased().filter { $0 != "-" && !$0.isWhitespace }
    }

    /// Returns the longest valid UTF-8 prefix that fits in `maxBytes`, without
    /// splitting a user-perceived character or producing invalid UTF-8.
    private static func utf8Prefix(_ string: String, maxBytes: Int) -> [UInt8] {
        var out: [UInt8] = []
        out.reserveCapacity(min(string.utf8.count, maxBytes))
        for character in string {
            let bytes = Array(String(character).utf8)
            guard out.count + bytes.count <= maxBytes else { break }
            out += bytes
        }
        return out
    }

    private static func appendUInt16(_ out: inout [UInt8], _ v: UInt16) {
        out.append(UInt8(v >> 8)); out.append(UInt8(v & 0xFF))
    }

    private static func putVarint(_ out: inout [UInt8], _ value: UInt) {
        var v = value
        while true {
            let byte = UInt8(v & 0x7F)
            v >>= 7
            if v != 0 { out.append(byte | 0x80) } else { out.append(byte); return }
        }
    }
}

// MARK: - Bounds-checked reader

private struct ByteReader {
    let bytes: [UInt8]
    var i = 0
    init(_ bytes: [UInt8]) { self.bytes = bytes }
    var isAtEnd: Bool { i == bytes.count }

    mutating func uint8() throws -> UInt8 {
        guard i < bytes.count else { throw ShareCodecError.corrupt }
        defer { i += 1 }
        return bytes[i]
    }

    mutating func uint16() throws -> UInt16 {
        let hi = try uint8(); let lo = try uint8()
        return (UInt16(hi) << 8) | UInt16(lo)
    }

    mutating func varint() throws -> Int {
        var result: UInt = 0, shift: UInt = 0
        while true {
            let byte = try uint8()
            result |= UInt(byte & 0x7F) << shift
            if byte & 0x80 == 0 { return Int(result) }
            shift += 7
            if shift > 35 { throw ShareCodecError.corrupt }
        }
    }

    mutating func utf8(_ n: Int) throws -> String {
        guard n >= 0, i + n <= bytes.count else { throw ShareCodecError.corrupt }
        defer { i += n }
        guard let s = String(bytes: bytes[i..<(i + n)], encoding: .utf8) else {
            throw ShareCodecError.corrupt
        }
        return s
    }
}

// MARK: - CRC-16/CCITT-FALSE

extension ShareCodec {
    static func crc16(_ data: [UInt8]) -> UInt16 {
        var crc: UInt16 = 0xFFFF
        for b in data {
            crc ^= UInt16(b) << 8
            for _ in 0..<8 {
                crc = (crc & 0x8000) != 0 ? (crc << 1) ^ 0x1021 : (crc << 1)
            }
        }
        return crc
    }
}

// MARK: - Crockford Base32

enum Base32 {
    private static let alphabet = Array("0123456789ABCDEFGHJKMNPQRSTVWXYZ")
    private static let decodeMap: [Character: UInt8] = {
        var m: [Character: UInt8] = [:]
        for (i, c) in alphabet.enumerated() { m[c] = UInt8(i) }
        m["O"] = 0; m["I"] = 1; m["L"] = 1
        return m
    }()

    static func encode(_ data: [UInt8]) -> String {
        var bits: UInt32 = 0, nbits = 0
        var out = ""
        for byte in data {
            bits = (bits << 8) | UInt32(byte)
            nbits += 8
            while nbits >= 5 {
                nbits -= 5
                out.append(alphabet[Int((bits >> UInt32(nbits)) & 0x1F)])
            }
        }
        if nbits > 0 {
            out.append(alphabet[Int((bits << UInt32(5 - nbits)) & 0x1F)])
        }
        return out
    }

    static func decode(_ text: String) throws -> [UInt8] {
        var bits: UInt32 = 0, nbits = 0
        var out: [UInt8] = []
        for ch in text {
            guard let v = decodeMap[ch] else { throw ShareCodecError.invalidCharacters }
            bits = (bits << 5) | UInt32(v)
            nbits += 5
            if nbits >= 8 {
                nbits -= 8
                out.append(UInt8((bits >> UInt32(nbits)) & 0xFF))
            }
        }
        if nbits > 0 {
            let paddingMask = UInt32((1 << nbits) - 1)
            guard bits & paddingMask == 0 else { throw ShareCodecError.invalidCharacters }
        }
        return out
    }
}

// MARK: - Raw DEFLATE via Apple Compression

private func rawDeflate(_ input: [UInt8]) -> [UInt8]? {
    guard !input.isEmpty else { return nil }
    let cap = input.count + 64
    var dst = [UInt8](repeating: 0, count: cap)
    let written = dst.withUnsafeMutableBufferPointer { d in
        input.withUnsafeBufferPointer { s in
            compression_encode_buffer(d.baseAddress!, cap,
                                      s.baseAddress!, input.count,
                                      nil, COMPRESSION_ZLIB)
        }
    }
    guard written > 0 else { return nil }
    return Array(dst.prefix(written))
}

private func rawInflate(_ input: [UInt8], maxOutput: Int) throws -> [UInt8] {
    guard !input.isEmpty else { return [] }
    var cap = max(64, input.count * 4)
    while cap <= maxOutput {
        var dst = [UInt8](repeating: 0, count: cap)
        let written = dst.withUnsafeMutableBufferPointer { d in
            input.withUnsafeBufferPointer { s in
                compression_decode_buffer(d.baseAddress!, cap,
                                          s.baseAddress!, input.count,
                                          nil, COMPRESSION_ZLIB)
            }
        }
        if written == 0 { throw ShareCodecError.corrupt }
        if written < cap { return Array(dst.prefix(written)) }
        cap *= 2   // output may have been truncated; grow and retry
    }
    throw ShareCodecError.tooLarge
}
