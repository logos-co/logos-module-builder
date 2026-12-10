"""Checks what mkLogosUiLgxPackage writes as CBOR.

Usage:
  ui-lgx-cbor-check.py declaration DECLARATION.cbor CONFIG.cddl ROOT
      The configuration declaration (`configurationFile`) is one deterministic-CBOR map {schema: {document,
      root, schema_commitment}}; its document is the schema file byte for byte and its root the rule named
      ROOT; the commitment carries 32-byte roots.
  ui-lgx-cbor-check.py app-meta basecamp-app.cbor MODULE PACKAGE
      `lcn.basecamp_app_meta.v1` names MODULE as its backend_module and PACKAGE as its app_id (the pairing
      logosd checks, Basecamp per-app plan §2.2).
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


def one_value(path):
    data = open(path, "rb").read()
    v, end = decode(data)
    assert end == len(data), f"{path}: trailing bytes"
    return v


def check_declaration(path, schema_file, root):
    decl = one_value(path)
    document = open(schema_file, encoding="utf-8").read()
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


def check_app_meta(path, module, package):
    meta = one_value(path)
    assert meta.get("schema") == "lcn.basecamp_app_meta.v1", meta.get("schema")
    assert meta.get("backend_module") == module, f"backend_module {meta.get('backend_module')!r}, not {module!r}"
    assert meta.get("app_id") == package, f"app_id {meta.get('app_id')!r}, not {package!r}"
    print(f"app meta OK: backend_module {module}, app_id {package}")


if sys.argv[1] == "declaration":
    check_declaration(*sys.argv[2:5])
elif sys.argv[1] == "app-meta":
    check_app_meta(*sys.argv[2:5])
else:
    raise SystemExit("usage: ui-lgx-cbor-check.py declaration|app-meta ...")
