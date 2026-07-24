#!/usr/bin/env python3
"""Round-trip, corruption and boundary tests for the share-code format."""
import random
import sharecodec_ref as sc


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
    print_sizes()
    print("\nALL TESTS PASSED")
