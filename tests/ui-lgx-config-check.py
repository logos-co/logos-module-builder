"""Checks a configured UI package's configuration declaration (mkLogosUiLgxPackage `configurationFile`).

Usage: ui-lgx-config-check.py DECLARATION.cbor CONFIG.cddl ROOT
The declaration is one deterministic-CBOR map {schema: {document, root, schema_commitment}}; its document is
the schema file byte for byte and its root the rule named ROOT; the commitment carries 32-byte roots.
"""
import sys


def decode(b, i=0):
    ib = b[i]
    major, low = ib >> 5, ib & 31
    i += 1
    if low < 24:
        n = low
    elif low in (24, 25, 26, 27):
        size = 1 << (low - 24)
        n = int.from_bytes(b[i:i + size], "big")
        i += size
    else:
        raise SystemExit(f"unsupported CBOR head {ib:#x}")
    if major == 0:
        return n, i
    if major == 2:
        return bytes(b[i:i + n]), i + n
    if major == 3:
        return b[i:i + n].decode("utf-8"), i + n
    if major == 4:
        out = []
        for _ in range(n):
            v, i = decode(b, i)
            out.append(v)
        return out, i
    if major == 5:
        out = {}
        for _ in range(n):
            k, i = decode(b, i)
            v, i = decode(b, i)
            out[k] = v
        return out, i
    if major == 7 and low in (20, 21):
        return low == 21, i
    raise SystemExit(f"unsupported CBOR major type {major}")


decl_bytes = open(sys.argv[1], "rb").read()
document = open(sys.argv[2], encoding="utf-8").read()
root = sys.argv[3]
decl, end = decode(decl_bytes)
assert end == len(decl_bytes), "trailing bytes after the declaration"
assert list(decl) == ["schema"], f"declaration keys {list(decl)}"
schema = decl["schema"]
assert sorted(schema) == ["document", "root", "schema_commitment"], f"schema keys {sorted(schema)}"
assert schema["document"] == document, "the declaration's document is not the schema file"
assert schema["root"] == root, f"root {schema['root']!r}, not {root!r}"
c = schema["schema_commitment"]
assert sorted(c) == ["commitment_model", "hash_profile", "hash_suite", "schema_root", "schema_subtree_root"], sorted(c)
assert len(c["schema_root"]) == 32 and len(c["schema_subtree_root"]) == 32
assert c["schema_root"] != c["schema_subtree_root"]
print(f"declaration OK: root {root}, schema_root {c['schema_root'].hex()}")
