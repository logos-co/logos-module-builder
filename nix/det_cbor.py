"""A JSON value as Logos deterministic CBOR (map keys in bytewise order of their encodings; shortest heads).

The same encoding `mkLogosUiLgxPackage` gives `basecamp-app.cbor`. Text, whole numbers, booleans, lists and
maps; no byte strings, no floats, no null.

Usage: det_cbor.py VALUE.json OUT.cbor
"""
import json
import sys


def head(major, n):
    m = major << 5
    if n < 24:
        return bytes([m | n])
    if n <= 0xFF:
        return bytes([m | 24, n])
    if n <= 0xFFFF:
        return bytes([m | 25]) + n.to_bytes(2, "big")
    if n <= 0xFFFFFFFF:
        return bytes([m | 26]) + n.to_bytes(4, "big")
    return bytes([m | 27]) + n.to_bytes(8, "big")


def enc(v):
    if isinstance(v, bool):
        return b"\xf5" if v else b"\xf4"
    if isinstance(v, int):
        return head(0, v) if v >= 0 else head(1, -1 - v)
    if isinstance(v, str):
        b = v.encode("utf-8")
        return head(3, len(b)) + b
    if isinstance(v, list):
        return head(4, len(v)) + b"".join(enc(x) for x in v)
    if isinstance(v, dict):
        items = sorted((enc(str(k)), enc(x)) for k, x in v.items())
        return head(5, len(items)) + b"".join(k + x for k, x in items)
    raise SystemExit(f"det_cbor: unsupported value {v!r}")


with open(sys.argv[1], encoding="utf-8") as f:
    value = json.load(f)
with open(sys.argv[2], "wb") as f:
    f.write(enc(value))
