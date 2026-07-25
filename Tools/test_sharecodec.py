#!/usr/bin/env python3
"""Round-trip, corruption and boundary tests for the share-code format."""
import random
import struct
import sharecodec_ref as sc


def forge(content: bytes, flags: int = 0) -> str:
    """A well-formed envelope (valid CRC) around arbitrary, uncompressed content."""
    payload = bytearray([sc.VERSION, flags]) + content
    payload += struct.pack(">H", sc.crc16(bytes(payload)))
    return "FN1-" + sc.base32_encode(bytes(payload))


def varint(value: int) -> bytes:
    out = bytearray()
    sc.put_varint(out, value)
    return bytes(out)


HEADER = b"\x00\x01"          # catalogVersion = 1


def expect(exc, fn, *args, what="", code=None):
    """Assert `fn(*args)` raises exactly `exc` (and, when given, `.code`)."""
    try:
        fn(*args)
    except exc as e:
        if code is not None and getattr(e, "code", None) != code:
            raise AssertionError(f"{what}: expected code {code!r}, got {e.code!r}")
        if type(e) is not exc:
            raise AssertionError(f"{what}: expected {exc.__name__}, got {type(e).__name__}")
        return
    except Exception as e:                                   # noqa: BLE001
        raise AssertionError(f"{what}: wrong error {type(e).__name__}: {e}")
    raise AssertionError(f"{what}: should have been rejected")


def norm(program: dict) -> dict:
    """Canonical form for equality: drop prescription fields when the program
    has no prescription (decoder yields None for all of them)."""
    out = {"catalogVersion": program.get("catalogVersion", 0),
           "name": program.get("name") or None,
           "hasPrescription": bool(program.get("hasPrescription")),
           "blocks": []}
    for b in program["blocks"]:
        items = []
        for it in b["items"]:
            base = {"id": it["id"], "groupType": it.get("groupType", 0),
                    "groupId": it.get("groupId", 0)}
            if out["hasPrescription"]:
                for k in ("sets", "repsLow", "repsHigh", "restSec", "rpe"):
                    base[k] = it.get(k)
                base["tempo"] = it.get("tempo")
            else:
                base.update(sets=None, repsLow=None, repsHigh=None,
                            restSec=None, rpe=None, tempo=None)
            items.append(base)
        out["blocks"].append({"label": b.get("label") or None,
                              "weekday": b.get("weekday"), "items": items})
    return out


def random_program(rng: random.Random) -> dict:
    has_presc = rng.random() < 0.7
    nblocks = rng.randint(1, 6)
    blocks = []
    gid = 0
    for _ in range(nblocks):
        nitems = rng.randint(0, 12)
        items = []
        for _ in range(nitems):
            it = {"id": rng.randint(1, 2225),
                  "groupType": rng.choice([0, 0, 0, 1, 2, 3]),
                  "groupId": rng.randint(0, 63)}
            if has_presc and rng.random() < 0.8:
                it["sets"] = rng.randint(1, 8)
                it["repsLow"] = rng.randint(1, 20)
                it["repsHigh"] = it["repsLow"] + rng.randint(0, 6)
                it["restSec"] = rng.choice([None, 30, 60, 90, 120, 180])
                it["rpe"] = rng.choice([None, 50, 65, 80, 90, 100])
                it["tempo"] = rng.choice([None, [3, 1, 2, 0], [4, 0, 1, 0]])
            items.append(it)
        label = rng.choice([None, "Push", "Pull", "Legs", "Day A", "Gün 1 çÖĞ"])
        weekday = rng.choice([None, 0, 3, 6])
        blocks.append({"label": label, "weekday": weekday, "items": items})
    return {"catalogVersion": rng.randint(0, 5), "name":
            rng.choice([None, "PPL", "My Program", "Hipertrofi 💪"]),
            "hasPrescription": has_presc, "blocks": blocks}


def test_round_trip():
    rng = random.Random(42)
    for _ in range(5000):
        prog = random_program(rng)
        code = sc.encode(prog)
        back = sc.decode(code)
        assert norm(prog) == norm(back), f"round-trip mismatch:\n{norm(prog)}\n{norm(back)}"
    print("round-trip: 5000 random programs OK")


def test_boundaries():
    # empty program (no blocks)
    p = {"blocks": []}
    assert sc.decode(sc.encode(p))["blocks"] == []
    # single block, single exercise, no prescription
    p = {"blocks": [{"items": [{"id": 1}]}]}
    assert norm(sc.decode(sc.encode(p))) == norm(p)
    # max exercise id and long name/label
    p = {"name": "X" * 100, "hasPrescription": True,
         "blocks": [{"label": "Y" * 100,
                     "items": [{"id": 2225, "sets": 5, "repsLow": 5, "repsHigh": 5,
                                "restSec": 900, "rpe": 100, "tempo": [9, 9, 9, 9]}]}]}
    back = sc.decode(sc.encode(p))
    assert back["name"] == "X" * sc.MAX_NAME
    assert back["blocks"][0]["label"] == "Y" * sc.MAX_LABEL
    assert back["blocks"][0]["items"][0]["restSec"] == 900
    # 100-exercise block
    big = {"hasPrescription": True, "blocks": [{"items": [
        {"id": i % 2225 + 1, "sets": 4, "repsLow": 8, "repsHigh": 12} for i in range(100)]}]}
    assert len(sc.decode(sc.encode(big))["blocks"][0]["items"]) == 100
    print("boundaries: OK")


def test_corruption():
    rng = random.Random(7)
    base = random_program(rng)
    code = sc.encode(base)
    good = sc.decode(code)
    rejected = 0
    harmless = 0        # only altered discarded trailing padding bits
    silent = 0          # DANGER: decoded to a *different* program w/o error
    trials = 4000
    done = 0
    for _ in range(trials):
        chars = list(code[4:])                       # corrupt inside the payload
        pos = rng.randrange(len(chars))
        newc = rng.choice(sc.ALPHABET)
        if newc == chars[pos]:
            continue
        chars[pos] = newc
        bad = code[:4] + "".join(chars)
        done += 1
        try:
            out = sc.decode(bad)
            if out == good:
                harmless += 1
            else:
                silent += 1
        except sc.CodecError:
            rejected += 1
    print(f"corruption: {rejected} rejected, {harmless} harmless(padding), "
          f"{silent} SILENT of {done}")
    assert silent == 0, "a corrupted code decoded to a different program!"


def test_truncation():
    code = sc.encode(random_program(random.Random(1)))
    for cut in range(4, len(code)):
        try:
            sc.decode(code[:cut])
        except sc.CodecError:
            pass  # must never raise a non-CodecError / never hang
    print("truncation: no crashes, all handled")


def test_bad_prefix_and_version():
    for bad in ["", "XX1-ABC", "FN", "hello", "FN-ABC"]:
        try:
            sc.decode(bad); assert False, f"should fail: {bad!r}"
        except sc.CodecError:
            pass
    # forge a future version byte (version=2) with valid CRC
    p = bytearray([2, 0, 0, 0, 0]); p += __import__("struct").pack(">H", sc.crc16(bytes(p)))
    forged = "FN2-" + sc.base32_encode(bytes(p))
    try:
        sc.decode(forged); assert False
    except sc.UnsupportedVersion:
        print("version guard: future version rejected OK")


def test_ambiguity_normalisation():
    code = sc.encode(random_program(random.Random(3)))
    # user retypes with O/I/L and lowercase and spaces
    messy = code.lower().replace("0", "o").replace("1", "l")
    messy = " ".join(messy[i:i+4] for i in range(0, len(messy), 4))
    assert sc.decode(messy) == sc.decode(code)
    print("ambiguity: O/I/L + lowercase + spaces decode identically")


def test_encoder_respects_decoder_limits():
    """The encoder must never mint a code its own decoder would refuse."""
    def prog(nblocks, per_block):
        return {"blocks": [{"items": [{"id": 1} for _ in range(per_block)]}
                           for _ in range(nblocks)]}

    expect(sc.CapacityError, sc.encode, prog(sc.MAX_BLOCKS + 1, 1),
           what="129 blocks")
    expect(sc.CapacityError, sc.encode, prog(1, sc.MAX_ITEMS_PER_BLOCK + 1),
           what="513 items in a block")
    over_total = sc.MAX_TOTAL_ITEMS // sc.MAX_ITEMS_PER_BLOCK + 1
    expect(sc.CapacityError, sc.encode, prog(over_total, sc.MAX_ITEMS_PER_BLOCK),
           what="4608 items overall")

    # Exactly at each limit must still round-trip.
    at_blocks = sc.decode(sc.encode(prog(sc.MAX_BLOCKS, 1)))
    assert len(at_blocks["blocks"]) == sc.MAX_BLOCKS
    full_block = sc.decode(sc.encode(prog(1, sc.MAX_ITEMS_PER_BLOCK)))
    assert len(full_block["blocks"][0]["items"]) == sc.MAX_ITEMS_PER_BLOCK
    print("encoder limits: over-capacity refused, at-capacity round-trips")


def test_decoder_rejection_rules():
    """Every hardening rule the Swift decoder enforces, on forged envelopes."""
    expect(sc.CodecError, sc.decode, forge(HEADER + varint(0), flags=0x80),
           what="unknown envelope flag")
    expect(sc.CodecError, sc.decode, forge(HEADER + varint(1) + b"\x04"),
           what="unknown block flag")
    expect(sc.CodecError, sc.decode, forge(HEADER + varint(0) + b"\x63"),
           what="trailing byte")
    expect(sc.CodecError, sc.decode,
           forge(HEADER + varint(1) + bytes([2, 7]) + varint(0)),
           what="weekday 7")
    expect(sc.CodecError, sc.decode,
           forge(HEADER + varint(1) + b"\x00" + varint(1) + varint(0) + b"\x00"),
           what="exercise id 0")
    expect(sc.CodecError, sc.decode,
           forge(HEADER + b"\x01" + bytes([sc.MAX_LABEL + 1]) +
                 b"A" * (sc.MAX_LABEL + 1), flags=0),
           what="over-long label")
    expect(sc.CodecError, sc.decode,
           forge(HEADER + bytes([sc.MAX_NAME + 1]) + b"A" * (sc.MAX_NAME + 1) +
                 varint(0), flags=1),
           what="over-long name")

    expect(sc.TooLarge, sc.decode, forge(HEADER + varint(sc.MAX_BLOCKS + 1)),
           what="129 blocks declared")
    expect(sc.TooLarge, sc.decode,
           forge(HEADER + varint(1) + b"\x00" + varint(sc.MAX_ITEMS_PER_BLOCK + 1)),
           what="513 items declared")
    expect(sc.TooLarge, sc.decode, "FN1-" + "0" * (sc.MAX_INPUT_CHARACTERS + 1),
           what="oversized input")

    expect(sc.InvalidChars, sc.base32_decode, "01",
           what="non-canonical base32 padding")
    print("decoder rules: unknown flags, trailing bytes, ranges and ceilings all rejected")


def test_declared_counts_are_checked_before_allocating():
    """A 6-byte code must not be able to ask for a 4-billion-item allocation."""
    code = forge(HEADER + varint(1) + b"\x00" + varint(2 ** 32))
    expect(sc.TooLarge, sc.decode, code, what="huge declared item count")
    print("allocation guard: absurd declared counts rejected without allocating")


def test_utf8_truncation_never_splits_a_character():
    for text, limit, key in (("💪" * 30, sc.MAX_NAME, "name"),
                             ("Gün çÖĞüş " * 8, sc.MAX_LABEL, "label")):
        p = {"name": text, "blocks": [{"label": text, "items": [{"id": 1}]}]}
        back = sc.decode(sc.encode(p))
        value = back["name"] if key == "name" else back["blocks"][0]["label"]
        assert value is not None
        assert len(value.encode("utf-8")) <= limit, f"{key} over limit"
        assert text.startswith(value), f"{key} is not a prefix of the original"
    print("truncation: multi-byte names/labels stay valid UTF-8 within the limit")


def print_sizes():
    rng = random.Random(99)
    print("\n--- example code lengths (Crockford Base32) ---")
    for n in (6, 12, 24, 40):
        prog = {"name": "Hypertrophy", "hasPrescription": True, "blocks": [
            {"label": "Day 1", "weekday": 0, "items": [
                {"id": rng.randint(1, 2225), "sets": 4, "repsLow": 8, "repsHigh": 12,
                 "restSec": 90, "rpe": 80, "tempo": [3, 1, 2, 0]} for _ in range(n)]}]}
        code = sc.encode(prog)
        print(f"{n:>3} exercises (full prescription): {len(code):>4} chars  e.g. {code[:28]}...")


if __name__ == "__main__":
    test_round_trip()
    test_boundaries()
    test_corruption()
    test_truncation()
    test_bad_prefix_and_version()
    test_ambiguity_normalisation()
    test_encoder_respects_decoder_limits()
    test_decoder_rejection_rules()
    test_declared_counts_are_checked_before_allocating()
    test_utf8_truncation_never_splits_a_character()
    print_sizes()
    print("\nALL TESTS PASSED")
