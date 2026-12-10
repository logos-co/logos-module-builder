# nix/mkLogosUiLgxPackage.nix — Logos Basecamp UI App `.lgx` v1 Package Builder (Phase 1 / AD-4 / BC-C4).
#
# End-to-end pipeline for a Logos Basecamp UI app (`<app>_backend` + QML + icons + metadata):
#   1. `lcn-common describe`         -> `<moduleName>.lcnbd`, C headers
#   2. `logos-cpp-gen render`        -> `<moduleName>.hpp`, `<moduleName>_module.cpp`, `.map`, `.exp`
#   3. `mkLogosCppModule`            -> Qt-free C++20 `lib<libName>.{so,dylib}` + `logos-module-check` (+ `lcn-conform`)
#   4. `logos-qt-gen`                -> `<moduleName>.qmltypes` + `qmldir` (optional `qmllint`)
#   5. Deterministic CBOR encoder    -> `basecamp-app.cbor` (`lcn.basecamp_app_meta.v1`): its
#        `backend_module` is this package's module and its `app_id` the package's name, always (the
#        pairing rule logosd checks at install, Basecamp per-app plan §2.2)
#   6. `lcn-pkg pack` (+ `verify`)   -> canonical LGX v1 archive (or `--stage-only` tree) with:
#        - `kind: "module-binary"`   (`<libName>.{so,dylib}`)
#        - `kind: "schema"`          (UTF-8 `.cddl` contracts, in `contract_documents`)
#        - `kind: "data"`            (binary `<moduleName>.lcnbd` & `basecamp-app.cbor`)
#        - `kind: "resource"`        (QML views & icons)
#      all strictly ordered per [BC-C4].
#
# With a `configurationFile` (a CDDL document; its first rule is the configuration root, computed from the
# file, never typed by a caller), the backend declares a configuration (CONFIG §2):
#   - `lcn-common describe --configuration` computes its roots, and the generated factory takes the value;
#   - `share/logos-core/configuration-declaration.cbor` is the declaration a deployment writes, and
#     `lcn-pkg pack --config-decl` records it in the package (`config/schema.cddl`, the module's
#     `configuration`);
#   - `lcn-conform` inits the backend with `conformConfiguration` (a Nix value, encoded as deterministic
#     CBOR), and the build fails unless init passes. The value cannot hold a byte string (`det_cbor.py`
#     writes text, numbers, booleans, lists and maps), so an optional member whose type is bytes is left
#     out and is not decoded at conform; the backend's own tests decode it (Fable's fix-round review: the
#     PM UI's and App Manager's `catalog` locator).
# Without one, every output is what it was before these arguments existed.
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
  configurationFile ? null,
  conformConfiguration ? null,
}:
assert pkgs.lib.assertMsg ((appMeta.backend_module or moduleName) == moduleName)
  "mkLogosUiLgxPackage: appMeta.backend_module must be this package's module (${moduleName}): logosd pairs a view with the module the package creates, nothing else";
assert pkgs.lib.assertMsg ((appMeta.app_id or packageName) == packageName)
  "mkLogosUiLgxPackage: appMeta.app_id must be the package's name (${packageName}), byte for byte";
assert pkgs.lib.assertMsg (conformConfiguration == null || configurationFile != null)
  "mkLogosUiLgxPackage: conformConfiguration is a value for the configurationFile's schema, and there is none";
assert pkgs.lib.assertMsg (configurationFile == null || !runConform || conformConfiguration != null)
  "mkLogosUiLgxPackage: a backend with a configurationFile needs conformConfiguration for its lcn-conform run";
let
  inherit (pkgs) lib;
  isDarwin = pkgs.stdenv.hostPlatform.isDarwin;
  dylib = pkgs.stdenv.hostPlatform.extensions.sharedLibrary;
  configured = configurationFile != null;

  supportArgs = lib.concatMapStringsSep " " (f: "--supporting:${f}") supportFiles;
  implementsArgs = lib.concatMapStringsSep " " (f: "--interface:${f}") implementsFiles;
  extendsArgs = lib.concatMapStringsSep " " (f: "--extends:${f}") extendsFiles;

  # 1 & 2. Describe CDDL -> .lcnbd and render C++20 bindings + export lists.
  configPrelude = lib.optionalString configured "\npython3 ${./cddl_first_rule.py} ${configurationFile} > $out/configuration.root";
  configArgs = lib.optionalString configured
    " --configuration:${configurationFile} --configuration-root:\"$(cat $out/configuration.root)\"";

  generated = pkgs.runCommand "${packageName}-generated" {
    nativeBuildInputs = [ lcnCommon logosSdkCpp ] ++ lib.optional configured pkgs.python3;
  } ''
    mkdir -p $out${configPrelude}
    lcn-common describe ${supportArgs} ${implementsArgs} ${extendsArgs}${configArgs} --out:$out ${contractFile}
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
    inherit version src moduleName libName placement sharedRuntime;
    # A configured backend's lcn-conform run needs a configuration: `configuredConform` below runs it.
    runConform = runConform && !configured;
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

  # 3b. The configuration: the declaration (its roots from the generated header), and lcn-conform with a value.
  cxxStdenv = if isDarwin then pkgs.llvmPackages_21.stdenv else pkgs.gcc15Stdenv;
  configTool = cxxStdenv.mkDerivation {
    name = "${packageName}-config-tool";
    dontUnpack = true;
    buildPhase = ''
      $CXX -std=c++20 -O2 -Wall -Wextra -Wpedantic -Werror \
        -I${logosSdkCpp}/include -I${generated} \
        ${lib.optionalString (logosViewModule != null) "-I${logosViewModule}/include"} \
        -include ${moduleName}.hpp \
        -DLOGOS_CONFIGURATION_ROOTS=::logos::sdk::gen::desc_${moduleName}::configuration_roots \
        -o logos-ui-config-tool ${./config_declaration.cpp}
    '';
    installPhase = ''
      install -Dm755 logos-ui-config-tool $out/bin/logos-ui-config-tool
    '';
  };

  configDeclaration = pkgs.runCommand "${packageName}-configuration-declaration" { } ''
    set -euo pipefail
    mkdir -p $out/share/logos-core
    ${configTool}/bin/logos-ui-config-tool declaration ${configurationFile} \
      "$(cat ${generated}/configuration.root)" $out/share/logos-core/configuration-declaration.cbor
    test -s $out/share/logos-core/configuration-declaration.cbor
  '';

  conformConfigurationJson = pkgs.writeText "${packageName}-conform-configuration.json"
    (builtins.toJSON conformConfiguration);

  # `init` with the value must pass, and no row may fail.
  configuredConform = pkgs.runCommand "${packageName}-conform" {
    nativeBuildInputs = [ pkgs.python3 ];
  } ''
    set -euo pipefail
    python3 ${./det_cbor.py} ${conformConfigurationJson} value.cbor
    cfg=$(${configTool}/bin/logos-ui-config-tool input value.cbor 1)
    test -n "$cfg"
    ${lcnConform}/bin/lcn-conform check "${backendModule}/lib/lib${libName}${dylib}" \
      --module:${moduleName} \
      --desc:${generated}/${moduleName}.lcnbd \
      --config:$cfg | tee report.txt
    ! grep -q '^\[FAIL\]' report.txt
    grep -q '^\[PASS\] init' report.txt
    mkdir -p $out
    cp report.txt $out/
  '';

  conformReport =
    if configured then "${configuredConform}/report.txt" else "${backendModule.conformCheck}/report.txt";
  configCopy = lib.optionalString configured
    "\nmkdir -p $out/share/logos-core\ncp ${configDeclaration}/share/logos-core/configuration-declaration.cbor $out/share/logos-core/";
  packConfigArg = lib.optionalString configured
    " --config-decl:${configDeclaration}/share/logos-core/configuration-declaration.cbor";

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
  } // appMeta // {
    # [Basecamp per-app plan §2.2, F2] The pairing: the backend is the module this package creates, and the
    # app is the package, as the Package Manager records its name.
    backend_module = moduleName;
    app_id = packageName;
  };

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
    cp "${qmlTypes}/qmldir" "$out/qmltypes/"${configCopy}
    ${lib.optionalString runConform ''
      cp "${conformReport}" "$out/conform-report.txt"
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

    # [Basecamp per-app plan §2.5] No native code in a UI resource: logosd's rule, at build time.
    python3 ${./ui_resource_check.py} "${qmlDir}"${lib.optionalString (iconsDir != null) '' "${iconsDir}"''}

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
      ${packPermArg}${packConfigArg}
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
    # The lcn-conform run this package's report comes from: with a configuration, the one that inits
    # the backend with `conformConfiguration`.
    conformCheck = if configured then configuredConform else backendModule.conformCheck;
  } // lib.optionalAttrs configured {
    inherit configTool configDeclaration configuredConform;
  };
})
