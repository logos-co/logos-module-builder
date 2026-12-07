# nix/mkLogosUiLgxPackage.nix — Logos Basecamp UI App `.lgx` v1 Package Builder (Phase 1 / AD-4 / BC-C4).
#
# End-to-end pipeline for a Logos Basecamp UI app (`<app>_backend` + QML + icons + metadata):
#   1. `lcn-common describe`         -> `<moduleName>.lcnbd`, C headers
#   2. `logos-cpp-gen render`        -> `<moduleName>.hpp`, `<moduleName>_module.cpp`, `.map`, `.exp`
#   3. `mkLogosCppModule`            -> Qt-free C++20 `lib<libName>.{so,dylib}` + `logos-module-check` (+ `lcn-conform`)
#   4. `logos-qt-gen`                -> `<moduleName>.qmltypes` + `qmldir` (optional `qmllint`)
#   5. Deterministic CBOR encoder    -> `basecamp-app.cbor` (`lcn.basecamp_app_meta.v1`)
#   6. `lcn-pkg pack` (+ `verify`)   -> canonical LGX v1 archive (or `--stage-only` tree) with:
#        - `kind: "module-binary"`   (`<libName>.{so,dylib}`)
#        - `kind: "schema"`          (UTF-8 `.cddl` contracts, in `contract_documents`)
#        - `kind: "data"`            (binary `<moduleName>.lcnbd` & `basecamp-app.cbor`)
#        - `kind: "resource"`        (QML views & icons)
#      all strictly ordered per [BC-C4].
{
  pkgs,
  logosSdkCpp,
  mkLogosCppModule,
  lcnCommon,
  lcnConform,
  lcnPkg,
  logosQtGen,
  logosViewModule ? null,
}:
{
  packageName,
  version ? "0.1.0",
  src,
  moduleName,
  libName ? moduleName,
  contractFile,
  supportFiles ? [ ],
  implementsFiles ? [ ],
  extendsFiles ? [ ],
  qmlDir,
  iconsDir ? null,
  appMeta ? { },
  permissionsFile ? null,
  placement ? "direct",
  sharedRuntime ? false,
  cmakeFlags ? [ ],
  extraNativeBuildInputs ? [ ],
  signingKey ? null,
  signingKid ? "dev-key",
  devSign ? false,
  runQmlLint ? false,
  runConform ? true,
}:
let
  inherit (pkgs) lib;
  isDarwin = pkgs.stdenv.hostPlatform.isDarwin;
  dylib = pkgs.stdenv.hostPlatform.extensions.sharedLibrary;

  supportArgs = lib.concatMapStringsSep " " (f: "--supporting:${f}") supportFiles;
  implementsArgs = lib.concatMapStringsSep " " (f: "--interface:${f}") implementsFiles;
  extendsArgs = lib.concatMapStringsSep " " (f: "--extends:${f}") extendsFiles;

  # 1 & 2. Describe CDDL -> .lcnbd and render C++20 bindings + export lists.
  generated = pkgs.runCommand "${packageName}-generated" {
    nativeBuildInputs = [ lcnCommon logosSdkCpp ];
  } ''
    mkdir -p $out
    lcn-common describe ${supportArgs} ${implementsArgs} ${extendsArgs} --out:$out ${contractFile}
    logos-cpp-gen render "$out/${moduleName}.lcnbd" --out:$out
    test -s "$out/${moduleName}.lcnbd"
    test -s "$out/${moduleName}.hpp"
    test -s "$out/${moduleName}_module.cpp"
  '';

  # 3. Build Qt-free C++20 `<app>_backend` and enforce logos-module-check.py (+ lcn-conform).
  extraInputs =
    extraNativeBuildInputs
    ++ lib.optional (logosViewModule != null) logosViewModule;

  prefixPath = lib.concatStringsSep ";" (
    [ "${logosSdkCpp}" ] ++ lib.optional (logosViewModule != null) "${logosViewModule}"
  );

  backendModule = mkLogosCppModule {
    pname = "${packageName}-backend";
    inherit version src moduleName libName placement sharedRuntime runConform;
    exportsFile =
      if isDarwin
      then "${generated}/${moduleName}.exp"
      else "${generated}/${moduleName}.map";
    descFile = "${generated}/${moduleName}.lcnbd";
    extraNativeBuildInputs = extraInputs;
    cmakeFlags = [
      "-DCMAKE_PREFIX_PATH=${prefixPath}"
      "-DLOGOS_GENERATED_DIR=${generated}"
    ] ++ cmakeFlags;
  };

  # 4. Generate `.qmltypes` + `qmldir` from `.lcnbd` via `logos-qt-gen` (and optional `qmllint`).
  qmlTypes = pkgs.runCommand "${packageName}-qmltypes" {
    nativeBuildInputs = [ logosQtGen ] ++ lib.optional runQmlLint pkgs.qt6.qtdeclarative;
  } ''
    mkdir -p $out
    logos-qt-gen "${generated}/${moduleName}.lcnbd" --out-dir $out
    test -s "$out/${moduleName}.qmltypes"
    test -s "$out/qmldir"
    ${lib.optionalString runQmlLint ''
      qmllint -I "$out" -I "${pkgs.qt6.qtdeclarative}/lib/qt-6/qml" ${qmlDir}/*.qml
    ''}
  '';

  # 5. Encode `basecamp-app.cbor` (`lcn.basecamp_app_meta.v1`) in Logos deterministic CBOR.
  mergedAppMeta = {
    schema = "lcn.basecamp_app_meta.v1";
    display_name = packageName;
    description = "";
    category = "general";
    main_qml = "Main.qml";
    icon = "";
    backend_module = moduleName;
    intent_actions = [ ];
    min_basecamp_version = "2.0.0";
  } // appMeta;

  appMetaJson = pkgs.writeText "${packageName}-app-meta.json" (builtins.toJSON mergedAppMeta);

  basecampAppCbor = pkgs.runCommand "${packageName}-app-meta-cbor" {
    nativeBuildInputs = [ pkgs.python3 ];
  } ''
    mkdir -p $out
    python3 - "${appMetaJson}" "$out/basecamp-app.cbor" <<'PY'
import json, sys

def enc_head(major, n):
    m = major << 5
    if n < 24:
        return bytes([m | n])
    if n <= 0xff:
        return bytes([m | 24, n])
    if n <= 0xffff:
        return bytes([m | 25]) + n.to_bytes(2, "big")
    if n <= 0xffffffff:
        return bytes([m | 26]) + n.to_bytes(4, "big")
    return bytes([m | 27]) + n.to_bytes(8, "big")

def enc_cbor(v):
    if isinstance(v, bool):
        return b"\xf5" if v else b"\xf4"
    if isinstance(v, int):
        if v >= 0:
            return enc_head(0, v)
        return enc_head(1, -1 - v)
    if isinstance(v, str):
        b = v.encode("utf-8")
        return enc_head(3, len(b)) + b
    if isinstance(v, list):
        return enc_head(4, len(v)) + b"".join(enc_cbor(x) for x in v)
    if isinstance(v, dict):
        items = [(enc_cbor(str(k)), enc_cbor(val)) for k, val in v.items() if val is not None]
        items.sort(key=lambda kv: kv[0])
        return enc_head(5, len(items)) + b"".join(k + val for k, val in items)
    raise TypeError(f"unsupported CBOR value: {type(v)}")

with open(sys.argv[1], "r", encoding="utf-8") as f:
    meta = json.load(f)
data = enc_cbor(meta)
with open(sys.argv[2], "wb") as f:
    f.write(data)
PY
    test -s "$out/basecamp-app.cbor"
  '';

  # 6. Pack canonical `.lgx` v1 archive (or unsigned staged tree) via `lcn-pkg pack`.
  packSupportArgs = lib.concatMapStringsSep " " (f: "--support:${f}") supportFiles;
  packImplArgs = lib.concatMapStringsSep " " (f: "--implements:${f}") implementsFiles;
  packExtArgs = lib.concatMapStringsSep " " (f: "--extends:${f}") extendsFiles;
  packSupportSchemaArgs = lib.concatStringsSep " " (
    lib.imap0 (i: f: "--schema:support-${toString i}=${f}") supportFiles
  );
  packPermArg = lib.optionalString (permissionsFile != null) "--permissions:${permissionsFile}";

  uiLgxPkg = pkgs.runCommand "${packageName}-ui-lgx-${version}" {
    nativeBuildInputs = [ lcnPkg pkgs.python3 ];
  } ''
    set -euo pipefail
    mkdir -p $out/lib $out/qmltypes
    cp "${backendModule}/lib/lib${libName}${dylib}" "$out/lib/"
    cp "${qmlTypes}/${moduleName}.qmltypes" "$out/qmltypes/"
    cp "${qmlTypes}/qmldir" "$out/qmltypes/"
    ${lib.optionalString runConform ''
      cp "${backendModule.conformCheck}/report.txt" "$out/conform-report.txt"
    ''}

    # Collect QML and icon resource flags deterministically
    res_flags=()
    while IFS= read -r f; do
      base="$(basename "$f")"
      san="$(printf '%s' "$base" | tr '[:upper:]./' '[:lower:]--' | tr -cd 'a-z0-9_-')"
      res_flags+=("--resource:qml-$san=$f")
    done < <(find "${qmlDir}" -type f | sort)

    ${lib.optionalString (iconsDir != null) ''
      while IFS= read -r f; do
        base="$(basename "$f")"
        san="$(printf '%s' "$base" | tr '[:upper:]./' '[:lower:]--' | tr -cd 'a-z0-9_-')"
        res_flags+=("--resource:ui-icon-$san=$f")
      done < <(find "${iconsDir}" -type f | sort)
    ''}

    # Copy primary contract to a clean filename (stripping any /nix/store/<hash>- prefix)
    mkdir -p work-contracts
    cp "${contractFile}" "work-contracts/${moduleName}.cddl"

    common_flags=(
      --package:${packageName}
      --version:${version}
      --module:${moduleName}
      --binary:${backendModule}/lib/lib${libName}${dylib}
      --contract:work-contracts/${moduleName}.cddl
      ${packSupportArgs}
      ${packImplArgs}
      ${packExtArgs}
      --schema:backend-cddl=work-contracts/${moduleName}.cddl
      ${packSupportSchemaArgs}
      --data:backend-lcnbd=${generated}/${moduleName}.lcnbd
      --data:basecamp-app-meta=${basecampAppCbor}/basecamp-app.cbor
      ${packPermArg}
      "''${res_flags[@]}"
    )

    # Always emit an unsigned staged manifest + variants tree for multi-platform merge-stages
    lcn-pkg pack "''${common_flags[@]}" --stage-only:$out/staged

    ${if signingKey != null then ''
      lcn-pkg pack "''${common_flags[@]}" \
        --kid:${signingKid} \
        --key:${signingKey} \
        --out:$out/${packageName}-${version}.lgx
    '' else if devSign then ''
      mkdir -p dev-keys
      pub_hex="$(lcn-pkg keygen --out:dev-keys/dev.key | tail -n 1 | awk '{print $NF}')"
      lcn-pkg pack "''${common_flags[@]}" \
        --kid:${signingKid} \
        --key:dev-keys/dev.key \
        --out:$out/${packageName}-${version}.lgx
      cat > dev-keys/trust.json <<EOF
      {"anchors":[{"kid":"${signingKid}","public_key":"$pub_hex","packages":["${packageName}"]}]}
      EOF
      lcn-pkg verify "$out/${packageName}-${version}.lgx" --trust:dev-keys/trust.json \
        | tee "$out/verify-report.txt"
    '' else ""}
  '';
in
uiLgxPkg.overrideAttrs (old: {
  passthru = (old.passthru or { }) // {
    inherit generated backendModule qmlTypes basecampAppCbor;
  };
})
