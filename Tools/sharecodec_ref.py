#!/usr/bin/env python3
"""
Fit Numbers — share-code reference implementation & test oracle.

This mirrors, byte-for-byte, the Swift `ShareCodec`. It exists so the wire
format can be fully round-trip / corruption / boundary tested in CI without a
Mac. The Swift implementation must produce identical bytes.

Envelope:   FN1-<crockford-base32(payload + crc16)>

payload:
  u8   version = 1
  u8   flags            bit0 hasName, bit1 hasPrescription, bit2 compressed(=0)
  u16  catalogVersion   (big-endian)
  [name] u8 len + UTF-8  (if hasName; len <= 40)
  varint blockCount
  per block:
    u8   blockFlags      bit0 hasLabel, bit1 hasWeekday
    [label] u8 len + UTF-8   (if hasLabel; len <= 24)
    [weekday] u8 0..6        (if hasWeekday)
    varint itemCount
    per item:
      varint exerciseId      (1..4095)
      u8   group             high2 = groupType(0..3), low6 = groupId(0..63)
      [prescription] (if hasPrescription — uniform for all items):
        u8   sets            0 = none
        u8   repsLow         0 = none
        u8   repsHigh        0 = none
        u16  restSec         0xFFFF = none
        u8   rpeTimes10      0 = none
        u16  tempo           0xFFFF = none (4 nibbles ecc|pb|con|pt)
trailer:
  u16  crc16               (CRC-16/CCITT-FALSE over payload, big-endian)
"""
from __future__ import annotations
import struct
import zlib


# --- raw DEFLATE (matches Apple Compression COMPRESSION_ZLIB) ----------------

def deflate(data: bytes) -> bytes:
    co = zlib.compressobj(9, zlib.DEFLATED, -15)   # -15 = raw stream, no header
    return co.compress(data) + co.flush()


def inflate(data: bytes) -> bytes:
    do = zlib.decompressobj(-15)
    try:
        return do.decompress(data) + do.flush()
    except zlib.error as e:
        raise CodecError(f"inflate failed: {e}")

VERSION = 1
ALPHABET = "0123456789ABCDEFGHJKMNPQRSTVWXYZ"          # Crockford
DECODE_MAP = {c: i for i, c in enumerate(ALPHABET)}
DECODE_MAP.update({"O": 0, "I": 1, "L": 1})            # ambiguity normalisation

MAX_NAME = 40
MAX_LABEL = 24
NO_U16 = 0xFFFF


class CodecError(Exception):
    code = "corrupt"


class InvalidFormat(CodecError): code = "invalidFormat"
class InvalidChars(CodecError): code = "invalidCharacters"
class ChecksumMismatch(CodecError): code = "checksumMismatch"
class UnsupportedVersion(CodecError): code = "unsupportedVersion"


# --- CRC-16/CCITT-FALSE ------------------------------------------------------

def crc16(data: bytes) -> int:
    crc = 0xFFFF
    for b in data:
        crc ^= b << 8
        for _ in range(8):
            crc = ((crc << 1) ^ 0x1021) & 0xFFFF if (crc & 0x8000) else (crc << 1) & 0xFFFF
    return crc & 0xFFFF


# --- varint (unsigned LEB128) ------------------------------------------------

def put_varint(out: bytearray, value: int) -> None:
    if value < 0:
        raise ValueError("varint negative")
    while True:
        byte = value & 0x7F
        value >>= 7
        if value:
            out.append(byte | 0x80)
        else:
            out.append(byte)
            return


def get_varint(data: bytes, i: int) -> tuple[int, int]:
    result = 0
    shift = 0
    while True:
        if i >= len(data):
            raise CodecError("varint truncated")
        byte = data[i]; i += 1
        result |= (byte & 0x7F) << shift
        if not (byte & 0x80):
            return result, i
        shift += 7
        if shift > 35:
            raise CodecError("varint too long")


# --- Crockford Base32 --------------------------------------------------------

def base32_encode(data: bytes) -> str:
    bits = 0
    nbits = 0
    out = []
    for byte in data:
        bits = (bits << 8) | byte
        nbits += 8
        while nbits >= 5:
            nbits -= 5
            out.append(ALPHABET[(bits >> nbits) & 0x1F])
    if nbits:
        out.append(ALPHABET[(bits << (5 - nbits)) & 0x1F])
    return "".join(out)


def base32_decode(text: str) -> bytes:
    bits = 0
    nbits = 0
    out = bytearray()
    for ch in text:
        if ch not in DECODE_MAP:
            raise InvalidChars(f"bad char {ch!r}")
        bits = (bits << 5) | DECODE_MAP[ch]
        nbits += 5
        if nbits >= 8:
            nbits -= 8
            out.append((bits >> nbits) & 0xFF)
    return bytes(out)


# --- Model helpers -----------------------------------------------------------
# A program is a dict:
# { "catalogVersion": int, "name": str|None, "hasPrescription": bool,
#   "blocks": [ { "label": str|None, "weekday": int|None,
#                 "items": [ { "id": int, "groupType": 0..3, "groupId": 0..63,
#                              "sets","repsLow","repsHigh","restSec","rpe" (int|None),
#                              "tempo": [e,pb,c,pt]|None } ] } ] }


def _build_content(program: dict) -> tuple[bytes, bool, bool]:
    """Serialise everything after the version+flags header."""
    has_name = bool(program.get("name"))
    has_presc = bool(program.get("hasPrescription"))
    c = bytearray()
    c += struct.pack(">H", program.get("catalogVersion", 0) & 0xFFFF)

    if has_name:
        nb = program["name"].encode("utf-8")[:MAX_NAME]
        c.append(len(nb)); c += nb

    blocks = program["blocks"]
    put_varint(c, len(blocks))
    for block in blocks:
        has_label = bool(block.get("label"))
        has_wd = block.get("weekday") is not None
        c.append((1 if has_label else 0) | (2 if has_wd else 0))
        if has_label:
            lb = block["label"].encode("utf-8")[:MAX_LABEL]
            c.append(len(lb)); c += lb
        if has_wd:
            c.append(block["weekday"] & 0xFF)
        items = block["items"]
        put_varint(c, len(items))
        for it in items:
            put_varint(c, it["id"])
            gt = it.get("groupType", 0) & 0x03
            gid = it.get("groupId", 0) & 0x3F
            c.append((gt << 6) | gid)
            if has_presc:
                c.append((it.get("sets") or 0) & 0xFF)
                c.append((it.get("repsLow") or 0) & 0xFF)
                c.append((it.get("repsHigh") or 0) & 0xFF)
                rest = it.get("restSec")
                c += struct.pack(">H", NO_U16 if rest is None else rest & 0xFFFF)
                c.append((it.get("rpe") or 0) & 0xFF)
                t = it.get("tempo")
                if t is None:
                    c += struct.pack(">H", NO_U16)
                else:
                    packed = (t[0] << 12) | (t[1] << 8) | (t[2] << 4) | t[3]
                    c += struct.pack(">H", packed)
    return bytes(c), has_name, has_presc


def encode(program: dict) -> str:
    content, has_name, has_presc = _build_content(program)
    comp = deflate(content)
    if len(comp) < len(content):
        stored, compressed = comp, True
    else:
        stored, compressed = content, False

    flags = (1 if has_name else 0) | (2 if has_presc else 0) | (4 if compressed else 0)
    payload = bytearray([VERSION, flags]) + stored
    payload += struct.pack(">H", crc16(bytes(payload)))
    return "FN1-" + base32_encode(bytes(payload))


def normalise(code: str) -> str:
    return code.strip().upper().replace("-", "").replace(" ", "")


def decode(code: str) -> dict:
    raw = normalise(code)
    if not raw.startswith("FN"):
        raise InvalidFormat("missing FN prefix")
    if len(raw) < 3:
        raise InvalidFormat("missing version digit")
    vch = raw[2]
    if vch in ("I", "L"):
        vch = "1"
    elif vch == "O":
        vch = "0"
    if not vch.isdigit():
        raise InvalidFormat("missing version digit")
    envelope_version = int(vch)
    body_b32 = raw[3:]
    data = base32_decode(body_b32)
    if len(data) < 4:
        raise CodecError("too short")

    payload, crc_bytes = data[:-2], data[-2:]
    if len(payload) < 2:
        raise CodecError("too short")
    if crc16(payload) != struct.unpack(">H", crc_bytes)[0]:
        raise ChecksumMismatch("crc mismatch")

    version = payload[0]
    if version != VERSION or envelope_version != VERSION:
        raise UnsupportedVersion(f"version {version}/{envelope_version}")
    flags = payload[1]
    has_name = bool(flags & 1)
    has_presc = bool(flags & 2)
    compressed = bool(flags & 4)

    stored = payload[2:]
    content = inflate(stored) if compressed else stored
    try:
        return _parse_content(content, has_name, has_presc)
    except (IndexError, struct.error, UnicodeDecodeError) as e:
        raise CodecError(f"malformed content: {e}")


def _parse_content(content: bytes, has_name: bool, has_presc: bool) -> dict:
    i = 0
    catalog_version = struct.unpack(">H", content[i:i+2])[0]; i += 2

    name = None
    if has_name:
        n = content[i]; i += 1
        name = content[i:i+n].decode("utf-8"); i += n

    block_count, i = get_varint(content, i)
    blocks = []
    for _ in range(block_count):
        bf = content[i]; i += 1
        label = None
        weekday = None
        if bf & 1:
            ln = content[i]; i += 1
            label = content[i:i+ln].decode("utf-8"); i += ln
        if bf & 2:
            weekday = content[i]; i += 1
        item_count, i = get_varint(content, i)
        items = []
        for _ in range(item_count):
            eid, i = get_varint(content, i)
            g = content[i]; i += 1
            it = {"id": eid, "groupType": (g >> 6) & 0x03, "groupId": g & 0x3F,
                  "sets": None, "repsLow": None, "repsHigh": None,
                  "restSec": None, "rpe": None, "tempo": None}
            if has_presc:
                s = content[i]; i += 1
                rl = content[i]; i += 1
                rh = content[i]; i += 1
                rest = struct.unpack(">H", content[i:i+2])[0]; i += 2
                rpe = content[i]; i += 1
                tp = struct.unpack(">H", content[i:i+2])[0]; i += 2
                it["sets"] = s or None
                it["repsLow"] = rl or None
                it["repsHigh"] = rh or None
                it["restSec"] = None if rest == NO_U16 else rest
                it["rpe"] = rpe or None
                it["tempo"] = None if tp == NO_U16 else [
                    (tp >> 12) & 0xF, (tp >> 8) & 0xF, (tp >> 4) & 0xF, tp & 0xF]
            items.append(it)
        blocks.append({"label": label, "weekday": weekday, "items": items})

    return {"catalogVersion": catalog_version, "name": name,
            "hasPrescription": has_presc, "blocks": blocks}


if __name__ == "__main__":
    import test_sharecodec  # noqa: F401
