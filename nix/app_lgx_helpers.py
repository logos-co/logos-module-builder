"""Helpers for mkLogosAppLgxPackage.nix (Phase 5 B2 Wave 0b, [G1280], B2-C1, B2-C5).

Stdlib-only deterministic CBOR (RFC 8949 §4.2.1) utilities:
  app_lgx_helpers.py extract-primary-contract MANIFEST.cbor
      Prints the deterministic CBOR hex of modules[0].primary_contract (4-key logos.schema_commitment).
  app_lgx_helpers.py inject-requires MANIFEST.cbor REQUIRES.json
      Injects PM §4 provider_requirement entries into modules[0].requires in MANIFEST.cbor,
      reading commitment_model/hash_profile/hash_suite from modules[0].primary_contract
      (never hand-typed).
  app_lgx_helpers.py hex-to-schema-cbor HEX_FILE OUT.cbor
      Converts `logos-cpp-gen schema` hex output to binary logos.schema_response CBOR, failing closed
      if the backend has no routable primary contract (`-`) or the CBOR is not a valid schema_response.
  app_lgx_helpers.py verify-merged-manifest MANIFEST.cbor BACKEND_MODULE VIEW_MODULE BACKEND_REQUIRES.json
      Validates the final built manifest.cbor against B2-C1, PM §4, and PRESENTATION-PROFILE.md §2.3.
"""

from __future__ import annotations

import json
import sys
from typing import Any


# ── Strict RFC 8949 §4.2.1 Deterministic CBOR Codec ───────────────────────────

def enc_head(major: int, n: int) -> bytes:
    if n < 0:
        raise ValueError(f"negative CBOR arg: {n}")
    m = major << 5
    if n < 24:
        return bytes([m | n])
    if n <= 0xFF:
        return bytes([m | 24, n])
    if n <= 0xFFFF:
        return bytes([m | 25]) + n.to_bytes(2, "big")
    if n <= 0xFFFFFFFF:
        return bytes([m | 26]) + n.to_bytes(4, "big")
    if n <= 0xFFFFFFFFFFFFFFFF:
        return bytes([m | 27]) + n.to_bytes(8, "big")
    raise ValueError(f"CBOR integer overflow: {n}")


def enc_cbor(v: Any) -> bytes:
    if v is None:
        return b"\xf6"
    if isinstance(v, bool):
        return b"\xf5" if v else b"\xf4"
    if isinstance(v, int):
        if v >= 0:
            return enc_head(0, v)
        return enc_head(1, -1 - v)
    if isinstance(v, (bytes, bytearray)):
        b = bytes(v)
        return enc_head(2, len(b)) + b
    if isinstance(v, str):
        b = v.encode("utf-8")
        return enc_head(3, len(b)) + b
    if isinstance(v, list):
        return enc_head(4, len(v)) + b"".join(enc_cbor(x) for x in v)
    if isinstance(v, dict):
        items = [(enc_cbor(k), enc_cbor(val)) for k, val in v.items()]
        items.sort(key=lambda kv: kv[0])
        for i in range(1, len(items)):
            if items[i][0] == items[i - 1][0]:
                raise ValueError("duplicate CBOR map key")
        return enc_head(5, len(items)) + b"".join(k + val for k, val in items)
    raise TypeError(f"unsupported CBOR value type: {type(v)!r}")


def _dec_head(b: bytes, i: int) -> tuple[int, int, int]:
    if i >= len(b):
        raise ValueError("unexpected end of CBOR")
    ib = b[i]
    major, ai = ib >> 5, ib & 0x1F
    i += 1
    if ai < 24:
        return major, ai, i
    if ai == 24:
        if i + 1 > len(b):
            raise ValueError("truncated 1-byte CBOR arg")
        val = b[i]
        if val < 24:
            raise ValueError("non-minimal 1-byte CBOR arg")
        return major, val, i + 1
    if ai == 25:
        if i + 2 > len(b):
            raise ValueError("truncated 2-byte CBOR arg")
        val = int.from_bytes(b[i : i + 2], "big")
        if val <= 0xFF:
            raise ValueError("non-minimal 2-byte CBOR arg")
        return major, val, i + 2
    if ai == 26:
        if i + 4 > len(b):
            raise ValueError("truncated 4-byte CBOR arg")
        val = int.from_bytes(b[i : i + 4], "big")
        if val <= 0xFFFF:
            raise ValueError("non-minimal 4-byte CBOR arg")
        return major, val, i + 4
    if ai == 27:
        if i + 8 > len(b):
            raise ValueError("truncated 8-byte CBOR arg")
        val = int.from_bytes(b[i : i + 8], "big")
        if val <= 0xFFFFFFFF:
            raise ValueError("non-minimal 8-byte CBOR arg")
        return major, val, i + 8
    raise ValueError(f"unsupported CBOR additional info: {ai}")


def _dec_cbor(b: bytes, i: int = 0) -> tuple[Any, int]:
    major, n, i = _dec_head(b, i)
    if major == 0:
        return n, i
    if major == 1:
        return -1 - n, i
    if major == 2:
        if i + n > len(b):
            raise ValueError("truncated CBOR bstr")
        return bytes(b[i : i + n]), i + n
    if major == 3:
        if i + n > len(b):
            raise ValueError("truncated CBOR tstr")
        return b[i : i + n].decode("utf-8"), i + n
    if major == 4:
        out = []
        for _ in range(n):
            v, i = _dec_cbor(b, i)
            out.append(v)
        return out, i
    if major == 5:
        out = {}
        for _ in range(n):
            k, i = _dec_cbor(b, i)
            v, i = _dec_cbor(b, i)
            if k in out:
                raise ValueError(f"duplicate CBOR map key: {k!r}")
            out[k] = v
        return out, i
    if major == 7:
        if n == 20:
            return False, i
        if n == 21:
            return True, i
        if n == 22:
            return None, i
    raise ValueError(f"unsupported CBOR major={major} arg={n}")


def decode_one(data: bytes, label: str) -> Any:
    v, end = _dec_cbor(data, 0)
    if end != len(data):
        raise ValueError(f"{label}: trailing bytes ({len(data) - end})")
    return v


# ── Domain Helpers ───────────────────────────────────────────────────────────

COMMITMENT_KEYS = frozenset(
    {"commitment_model", "hash_profile", "hash_suite", "schema_root"}
)
VALID_CARDINALITIES = frozenset({"single", "all-runtime-visible"})


def validate_commitment(c: Any, label: str) -> dict[str, Any]:
    if not isinstance(c, dict) or frozenset(c.keys()) != COMMITMENT_KEYS:
        raise ValueError(
            f"{label}: expected 4-key logos.schema_commitment, got {type(c).__name__}"
        )
    for k in ("commitment_model", "hash_profile", "hash_suite"):
        if not isinstance(c[k], str) or not c[k]:
            raise ValueError(f"{label}: invalid {k}")
    if not isinstance(c["schema_root"], bytes) or len(c["schema_root"]) != 32:
        raise ValueError(f"{label}: schema_root must be 32 bytes")
    return c


def parse_requires_spec(
    raw_specs: list[Any], base_commitment: dict[str, Any]
) -> list[dict[str, Any]]:
    result: list[dict[str, Any]] = []
    for idx, entry in enumerate(raw_specs):
        if not isinstance(entry, dict):
            raise ValueError(f"backendRequires[{idx}]: expected object")
        cardinality = entry.get("cardinality", "single")
        if cardinality not in VALID_CARDINALITIES:
            raise ValueError(
                f"backendRequires[{idx}]: invalid cardinality {cardinality!r} "
                "(allowed: 'single', 'all-runtime-visible')"
            )
        has_root = "schemaRootHex" in entry and entry["schemaRootHex"] is not None
        has_cbor = "contractCborHex" in entry and entry["contractCborHex"] is not None
        if has_root == has_cbor:
            raise ValueError(
                f"backendRequires[{idx}]: set exactly one of schemaRootHex or contractCborHex"
            )
        if has_root:
            hex_str = str(entry["schemaRootHex"]).strip()
            if len(hex_str) != 64:
                raise ValueError(
                    f"backendRequires[{idx}]: schemaRootHex must be 64 hex chars (32 bytes)"
                )
            root_bytes = bytes.fromhex(hex_str)
            contract = {
                "commitment_model": base_commitment["commitment_model"],
                "hash_profile": base_commitment["hash_profile"],
                "hash_suite": base_commitment["hash_suite"],
                "schema_root": root_bytes,
            }
        else:
            raw_bytes = bytes.fromhex(str(entry["contractCborHex"]).strip())
            contract = validate_commitment(
                decode_one(raw_bytes, f"backendRequires[{idx}]"),
                f"backendRequires[{idx}]",
            )
        result.append({"contract": contract, "cardinality": cardinality})
    return result


# ── Subcommands ──────────────────────────────────────────────────────────────

def cmd_extract_primary_contract(manifest_path: str) -> int:
    with open(manifest_path, "rb") as f:
        manifest = decode_one(f.read(), manifest_path)
    if not isinstance(manifest, dict):
        raise ValueError("manifest.cbor is not a map")
    modules = manifest.get("modules")
    if not isinstance(modules, list) or not modules:
        raise ValueError("manifest.cbor has no modules")
    primary = validate_commitment(
        modules[0].get("primary_contract"), "modules[0].primary_contract"
    )
    print(enc_cbor(primary).hex())
    return 0


def cmd_inject_requires(manifest_path: str, requires_json_path: str) -> int:
    with open(manifest_path, "rb") as f:
        manifest = decode_one(f.read(), manifest_path)
    with open(requires_json_path, "r", encoding="utf-8") as f:
        raw_specs = json.load(f)
    if not isinstance(raw_specs, list):
        raise ValueError("REQUIRES.json must be a JSON list")
    if not raw_specs:
        return 0
    modules = manifest.get("modules")
    if not isinstance(modules, list) or not modules:
        raise ValueError("manifest.cbor has no modules")
    mod0 = modules[0]
    base_commitment = validate_commitment(
        mod0.get("primary_contract"), "modules[0].primary_contract"
    )
    incoming = parse_requires_spec(raw_specs, base_commitment)

    by_contract: dict[bytes, dict[str, Any]] = {}
    for existing in mod0.get("requires", []):
        c = validate_commitment(existing.get("contract"), "existing requires.contract")
        card = existing.get("cardinality")
        if card not in VALID_CARDINALITIES:
            raise ValueError(f"existing requires has invalid cardinality {card!r}")
        key = enc_cbor(c)
        by_contract[key] = {"contract": c, "cardinality": card}

    for item in incoming:
        key = enc_cbor(item["contract"])
        if key in by_contract:
            if by_contract[key]["cardinality"] != item["cardinality"]:
                raise ValueError(
                    "conflicting cardinality for duplicate backendRequires contract"
                )
        else:
            by_contract[key] = item

    mod0["requires"] = [by_contract[k] for k in sorted(by_contract.keys())]
    with open(manifest_path, "wb") as f:
        f.write(enc_cbor(manifest))
    return 0


def cmd_hex_to_schema_cbor(hex_path: str, out_path: str) -> int:
    with open(hex_path, "r", encoding="utf-8") as f:
        hex_text = f.read().strip()
    if not hex_text or hex_text == "-":
        raise ValueError(
            "backend contract has no routable primary contract (`logos-cpp-gen schema` returned '-'); "
            "a paired view requires backend.schema.cbor (B2-C1)"
        )
    raw = bytes.fromhex(hex_text)
    decoded = decode_one(raw, "backend.schema.cbor")
    if not isinstance(decoded, dict):
        raise ValueError("backend.schema.cbor is not a CBOR map")
    if not isinstance(decoded.get("schema"), str) or not decoded["schema"]:
        raise ValueError("backend.schema.cbor missing non-empty 'schema'")
    if not isinstance(decoded.get("interface_schemas"), list):
        raise ValueError("backend.schema.cbor missing 'interface_schemas' array")
    if not isinstance(decoded.get("supporting_schemas"), list):
        raise ValueError("backend.schema.cbor missing 'supporting_schemas' array")
    with open(out_path, "wb") as f:
        f.write(raw)
    return 0


def cmd_verify_merged_manifest(
    manifest_path: str,
    backend_module: str,
    view_module: str,
    backend_requires_json_path: str,
) -> int:
    with open(manifest_path, "rb") as f:
        manifest = decode_one(f.read(), manifest_path)
    if not isinstance(manifest, dict):
        raise ValueError("merged manifest.cbor is not a map")
    modules = manifest.get("modules")
    variants = manifest.get("variants")
    if not isinstance(modules, list) or not isinstance(variants, list) or not variants:
        raise ValueError("merged manifest.cbor missing modules or variants")

    mods_by_name: dict[str, dict[str, Any]] = {}
    for m in modules:
        name = m.get("module")
        if not isinstance(name, str) or name in mods_by_name:
            raise ValueError(f"invalid or duplicate module entry: {name!r}")
        mods_by_name[name] = m

    if view_module not in mods_by_name:
        raise ValueError(f"view module {view_module!r} missing from merged manifest")
    vmod = mods_by_name[view_module]

    # View module must be consumer-only [PRESENTATION-PROFILE.md §2.3]
    for forbidden in ("primary_contract", "implements", "extends"):
        if forbidden in vmod:
            raise ValueError(
                f"view module {view_module!r} must be consumer-only, but declares {forbidden!r}"
            )

    # View configuration must be qt_view.config with NO default_artifact and NO live_reconfiguration
    vcfg = vmod.get("configuration")
    if not isinstance(vcfg, dict) or vcfg.get("root") != "qt_view.config":
        raise ValueError(f"view module {view_module!r} missing qt_view.config declaration")
    if "default_artifact" in vcfg:
        raise ValueError(
            f"view module {view_module!r} must NOT declare default_artifact (PRESENTATION-PROFILE.md §2.3)"
        )
    if vcfg.get("live_reconfiguration", False) is not False or "live_reconfiguration" in vcfg:
        raise ValueError(
            f"view module {view_module!r} must NOT declare live_reconfiguration (STUB-FORMAT.md §1)"
        )

    view_prefix = view_module + "/"
    has_backend = bool(backend_module)

    if has_backend:
        if len(modules) != 2 or backend_module not in mods_by_name:
            raise ValueError(
                f"expected exactly 2 modules ({backend_module!r}, {view_module!r}), got {list(mods_by_name)}"
            )
        bmod = mods_by_name[backend_module]
        b_primary = validate_commitment(
            bmod.get("primary_contract"), f"{backend_module}.primary_contract"
        )
        b_primary_bytes = enc_cbor(b_primary)

        # View must require its paired backend primary contract with cardinality == "single"
        v_reqs = vmod.get("requires", [])
        if not any(
            isinstance(r, dict)
            and r.get("cardinality") == "single"
            and enc_cbor(validate_commitment(r.get("contract"), "view.requires.contract"))
            == b_primary_bytes
            for r in v_reqs
        ):
            raise ValueError(
                f"view module {view_module!r} does not declare single-cardinality requires on {backend_module!r}"
            )

        # Verify all declared backendRequires are present with exact cardinality
        with open(backend_requires_json_path, "r", encoding="utf-8") as f:
            raw_breqs = json.load(f)
        expected_breqs = parse_requires_spec(raw_breqs, b_primary)
        actual_breqs = {
            enc_cbor(validate_commitment(r.get("contract"), "backend.requires.contract")): r.get(
                "cardinality"
            )
            for r in bmod.get("requires", [])
        }
        for exp in expected_breqs:
            k = enc_cbor(exp["contract"])
            if actual_breqs.get(k) != exp["cardinality"]:
                raise ValueError(
                    f"backend module {backend_module!r} missing expected requires entry (cardinality={exp['cardinality']!r})"
                )
    else:
        if len(modules) != 1:
            raise ValueError(
                f"standalone view expected 1 module ({view_module!r}), got {list(mods_by_name)}"
            )

    # Variant artifact invariants
    req_lcnbd = f"{view_module}/backend.lcnbd"
    req_schema = f"{view_module}/backend.schema.cbor"
    req_meta = f"{view_module}/view.cbor"

    for var in variants:
        vid = var.get("id", "<unknown>")
        arts = var.get("artifacts", [])
        by_path: dict[str, dict[str, Any]] = {}
        for a in arts:
            p = a.get("path")
            k = a.get("kind")
            if k == "module-binary" and (p == view_module or p.startswith(view_prefix)):
                raise ValueError(
                    f"variant {vid}: module-binary artifact {p!r} cannot live inside {view_prefix!r}"
                )
            by_path[p] = a

        if req_meta not in by_path or by_path[req_meta].get("kind") != "resource":
            raise ValueError(f"variant {vid}: missing resource artifact {req_meta!r}")

        if has_backend:
            for mandatory in (req_lcnbd, req_schema):
                if mandatory not in by_path or by_path[mandatory].get("kind") != "resource":
                    raise ValueError(
                        f"variant {vid}: missing mandatory B2-C1 resource artifact {mandatory!r}"
                    )
        else:
            for forbidden_res in (req_lcnbd, req_schema):
                if forbidden_res in by_path:
                    raise ValueError(
                        f"variant {vid}: standalone view must not bundle {forbidden_res!r} (B2-C1)"
                    )

    print(
        f"verified merged manifest: modules={list(mods_by_name.keys())}, "
        f"variants={[v.get('id') for v in variants]}"
    )
    return 0


def main() -> int:
    if len(sys.argv) < 2:
        print("usage: app_lgx_helpers.py <subcommand> ...", file=sys.stderr)
        return 2
    cmd = sys.argv[1]
    try:
        if cmd == "extract-primary-contract" and len(sys.argv) == 3:
            return cmd_extract_primary_contract(sys.argv[2])
        if cmd == "inject-requires" and len(sys.argv) == 4:
            return cmd_inject_requires(sys.argv[2], sys.argv[3])
        if cmd == "hex-to-schema-cbor" and len(sys.argv) == 4:
            return cmd_hex_to_schema_cbor(sys.argv[2], sys.argv[3])
        if cmd == "verify-merged-manifest" and len(sys.argv) == 6:
            return cmd_verify_merged_manifest(
                sys.argv[2], sys.argv[3], sys.argv[4], sys.argv[5]
            )
    except Exception as exc:
        print(f"app_lgx_helpers.py {cmd}: FAIL: {exc}", file=sys.stderr)
        return 1
    print(f"app_lgx_helpers.py: bad arguments for {cmd!r}", file=sys.stderr)
    return 2


if __name__ == "__main__":
    sys.exit(main())
