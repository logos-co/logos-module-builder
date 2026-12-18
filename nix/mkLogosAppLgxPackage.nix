# nix/mkLogosAppLgxPackage.nix — Qt6-free Multi-Module Logos App `.lgx` Builder
# (Phase 5 B2 Wave 0b, [G1280], B2-C1, B2-C5).
#
# Builds a `qt-host.presentation.1` multi-module `.lgx` package containing:
#   - `<app>_backend` (optional native C++20 Qt6-free module built via `mkLogosCppModule` + `lcn-conform`)
#   - `<app>_view`    (consumer-only presentation module with untouched deterministic format-1 stub,
#                      isolated `<app>_view/` QML/asset folder, `qt_view.config` without
#                      `default_artifact` or `live_reconfiguration`, and `logos-qml-check --view-dir`)
#
# Critical invariants enforced fail-closed:
#   - 100% Qt6-free build and runtime closure ([G1213], [G1280]).
#   - Symlink-preserving staging (`cp -RP`, NEVER `cp -rL`) so any symlink inside `qmlDir` or `iconsDir`
#     remains intact and is refused by `lcn-view-kit`'s `O_NOFOLLOW` check (`B2-C5`, `NC-B2-2(d)`).
#   - Unconditional staging of `<viewModuleName>/backend.lcnbd` and `<viewModuleName>/backend.schema.cbor`
#     for every view paired with a backend (`B2-C1`), and omission for standalone backend-less views.
#   - Untouched deterministic format-1 stubs (`dontStrip`, `dontPatchELF`, `dontFixup`,
#     `dontFixDarwinDylibNames`) verified byte-for-byte against `lcn-viewstub digest` (`STUB-FORMAT.md` §6.1,
#     `NC-B2-1`).
#   - `lcn-view-kit stage` (PM §4 `--requires` with `cardinality`) + `lcn-view-kit merge-manifest` +
#     `lcn-pkg manifest build` / `sign` / `lgx pack` / `verify`.
#   - Legacy `mkLogosUiLgxPackage.nix` stays 100% untouched until Phase 6 (`[D32]`).
{
  pkgs,
  logosSdkCpp,
  mkLogosCppModule,
  lcnCommon,
  lcnConform,
  lcnPkg,
  lcnViewKit,
  lcnViewStub,
  logosViewModule ? null,
}:
{
  packageName,
  version ? "0.1.0",
  # Backend arguments (`moduleName = null` builds a standalone backend-less view package).
  src ? null,
  moduleName ? null,
  libName ? moduleName,
  contractFile ? null,
  supportFiles ? [ ],
  implementsFiles ? [ ],
  extendsFiles ? [ ],
  permissionsFile ? null,
  backendRequires ? [ ],
  placement ? "direct",
  sharedRuntime ? false,
  cmakeFlags ? [ ],
  extraNativeBuildInputs ? [ ],
  runConform ? true,
  configurationFile ? null,
  conformConfiguration ? null,
  # View arguments (`qt-host.presentation.1`).
  viewModuleName,
  qmlDir,
  iconsDir ? null,
  entry ? "Main.qml",
  title ? packageName,
  icon ? null,
  viewPermissions ? [
    "display"
    "host-ambient"
  ],
  viewRequires ? [ ],
  extraQmlModules ? [ ],
  viewPlatforms ? null,
  # Signing options.
  signingKey ? null,
  signingKid ? "dev-key",
  devSign ? false,
}:
let
  inherit (pkgs) lib;
  hasBackend = moduleName != null;
  configured = configurationFile != null;
  isDarwin = pkgs.stdenv.hostPlatform.isDarwin;
  dylib = pkgs.stdenv.hostPlatform.extensions.sharedLibrary;

  platformTable = {
    "linux-x86_64" = {
      stubPlat = "linux-x86_64";
      variantId = "linux-x86_64";
      stubExt = "so";
      verifyPlatform = "linux/x86_64";
    };
    "linux-aarch64" = {
      stubPlat = "linux-aarch64";
      variantId = "linux-aarch64";
      stubExt = "so";
      verifyPlatform = "linux/aarch64";
    };
    "darwin-arm64" = {
      stubPlat = "darwin-arm64";
      variantId = "darwin-aarch64";
      stubExt = "dylib";
      verifyPlatform = "darwin/aarch64";
    };
    "darwin-aarch64" = {
      stubPlat = "darwin-arm64";
      variantId = "darwin-aarch64";
      stubExt = "dylib";
      verifyPlatform = "darwin/aarch64";
    };
    "windows-x86_64" = {
      stubPlat = "windows-x86_64";
      variantId = "windows-x86_64";
      stubExt = "dll";
      verifyPlatform = "windows/x86_64";
    };
  };

  hostStubPlatform =
    if pkgs.stdenv.hostPlatform.system == "x86_64-linux" then
      "linux-x86_64"
    else if pkgs.stdenv.hostPlatform.system == "aarch64-linux" then
      "linux-aarch64"
    else if pkgs.stdenv.hostPlatform.system == "aarch64-darwin" then
      "darwin-arm64"
    else
      throw "mkLogosAppLgxPackage: unsupported host system ${pkgs.stdenv.hostPlatform.system}";

  targetPlatforms =
    if viewPlatforms == null then [ hostStubPlatform ] else viewPlatforms;

  resolvedPlatforms = map (
    p:
    platformTable.${p}
      or (throw "mkLogosAppLgxPackage: unsupported viewPlatform '${p}' (supported: linux-x86_64, linux-aarch64, darwin-arm64, windows-x86_64)")
  ) targetPlatforms;

  # ── Eval-time invariant checks ───────────────────────────────────────────
  evalChecks =
    assert lib.assertMsg (viewModuleName != "")
      "mkLogosAppLgxPackage: viewModuleName must be non-empty";
    assert lib.assertMsg (targetPlatforms != [ ])
      "mkLogosAppLgxPackage: viewPlatforms must be non-empty";
    assert lib.assertMsg (!hasBackend || src != null)
      "mkLogosAppLgxPackage: src is required when moduleName is set";
    assert lib.assertMsg (!hasBackend || contractFile != null)
      "mkLogosAppLgxPackage: contractFile is required when moduleName is set";
    assert lib.assertMsg (!hasBackend || viewModuleName != moduleName)
      "mkLogosAppLgxPackage: viewModuleName (${viewModuleName}) must differ from backend moduleName (${moduleName})";
    assert lib.assertMsg (
      !hasBackend
      || (builtins.length resolvedPlatforms == 1
        && (builtins.head resolvedPlatforms).stubPlat == hostStubPlatform)
    ) "mkLogosAppLgxPackage: paired backend+view builds stage the host platform (${hostStubPlatform}); merge per-platform $out/staged trees for universal .lgx";
    assert lib.assertMsg (hasBackend || backendRequires == [ ])
      "mkLogosAppLgxPackage: backendRequires requires moduleName to be set";
    assert lib.assertMsg (hasBackend || permissionsFile == null)
      "mkLogosAppLgxPackage: permissionsFile is for backend modules and requires moduleName";
    assert lib.assertMsg (hasBackend || configurationFile == null)
      "mkLogosAppLgxPackage: configurationFile is for backend modules and requires moduleName";
    assert lib.assertMsg (conformConfiguration == null || configurationFile != null)
      "mkLogosAppLgxPackage: conformConfiguration is a value for configurationFile's schema, and there is none";
    assert lib.assertMsg (configurationFile == null || !runConform || conformConfiguration != null)
      "mkLogosAppLgxPackage: a backend with configurationFile needs conformConfiguration for lcn-conform";
    true;

  # ── Stage 1: Backend build & lcn-conform (100% Qt6-free) ────────────────
  supportArgs = lib.concatMapStringsSep " " (f: "--supporting:${f}") supportFiles;
  implementsArgs = lib.concatMapStringsSep " " (f: "--interface:${f}") implementsFiles;
  extendsArgs = lib.concatMapStringsSep " " (f: "--extends:${f}") extendsFiles;

  configPrelude = lib.optionalString configured
    "\npython3 -I ${./cddl_first_rule.py} ${configurationFile} > $out/configuration.root";
  configArgs = lib.optionalString configured
    " --configuration:${configurationFile} --configuration-root:\"$(cat $out/configuration.root)\"";

  generated =
    if hasBackend then
      pkgs.runCommand "${packageName}-generated" {
        nativeBuildInputs = [
          lcnCommon
          logosSdkCpp
          pkgs.python3
        ];
      } ''
        set -euo pipefail
        mkdir -p $out${configPrelude}
        lcn-common describe ${supportArgs} ${implementsArgs} ${extendsArgs}${configArgs} --out:$out ${contractFile}
        logos-cpp-gen render "$out/${moduleName}.lcnbd" --out:$out
        test -s "$out/${moduleName}.lcnbd"
        test -s "$out/${moduleName}.hpp"
        test -s "$out/${moduleName}_module.cpp"
        # [B2-C1] Emit canonical logos.schema_response CBOR from the backend description.
        logos-cpp-gen schema "$out/${moduleName}.lcnbd" > schema.hex
        python3 -I ${./app_lgx_helpers.py} hex-to-schema-cbor schema.hex "$out/${moduleName}.schema.cbor"
        test -s "$out/${moduleName}.schema.cbor"
      ''
    else
      null;

  extraInputs =
    extraNativeBuildInputs ++ lib.optional (logosViewModule != null) logosViewModule;

  prefixPath = lib.concatStringsSep ";" (
    [ "${logosSdkCpp}" ] ++ lib.optional (logosViewModule != null) "${logosViewModule}"
  );

  backendModule =
    if hasBackend then
      mkLogosCppModule {
        pname = "${packageName}-backend";
        inherit version src moduleName libName placement sharedRuntime;
        runConform = runConform && !configured;
        exportsFile =
          if isDarwin then
            "${generated}/${moduleName}.exp"
          else
            "${generated}/${moduleName}.map";
        descFile = "${generated}/${moduleName}.lcnbd";
        extraNativeBuildInputs = extraInputs;
        cmakeFlags = [
          "-DCMAKE_PREFIX_PATH=${prefixPath}"
          "-DLOGOS_GENERATED_DIR=${generated}"
        ] ++ cmakeFlags;
      }
    else
      null;

  cxxStdenv = if isDarwin then pkgs.llvmPackages_21.stdenv else pkgs.gcc15Stdenv;

  configTool =
    if hasBackend && configured then
      cxxStdenv.mkDerivation {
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
      }
    else
      null;

  configDeclaration =
    if hasBackend && configured then
      pkgs.runCommand "${packageName}-configuration-declaration" { } ''
        set -euo pipefail
        mkdir -p $out/share/logos-core
        ${configTool}/bin/logos-ui-config-tool declaration ${configurationFile} \
          "$(cat ${generated}/configuration.root)" $out/share/logos-core/configuration-declaration.cbor
        test -s $out/share/logos-core/configuration-declaration.cbor
      ''
    else
      null;

  conformConfigurationJson =
    if hasBackend && configured then
      pkgs.writeText "${packageName}-conform-configuration.json" (builtins.toJSON conformConfiguration)
    else
      null;

  configuredConform =
    if hasBackend && configured && runConform then
      pkgs.runCommand "${packageName}-conform" {
        nativeBuildInputs = [ pkgs.python3 ];
      } ''
        set -euo pipefail
        python3 -I ${./det_cbor.py} ${conformConfigurationJson} value.cbor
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
      ''
    else
      null;

  conformReport =
    if !hasBackend || !runConform then
      null
    else if configured then
      "${configuredConform}/report.txt"
    else
      "${backendModule.conformCheck}/report.txt";

  packSupportArgs = lib.concatMapStringsSep " " (f: "--support:${f}") supportFiles;
  packImplArgs = lib.concatMapStringsSep " " (f: "--implements:${f}") implementsFiles;
  packExtArgs = lib.concatMapStringsSep " " (f: "--extends:${f}") extendsFiles;
  packSupportSchemaArgs = lib.concatStringsSep " " (
    lib.imap0 (i: f: "--schema:support-${toString i}=${f}") supportFiles
  );
  packPermArg = lib.optionalString (permissionsFile != null) "--permissions:${permissionsFile}";
  packConfigArg = lib.optionalString configured
    "--config-decl:${configDeclaration}/share/logos-core/configuration-declaration.cbor";

  backendRequiresJson = pkgs.writeText "${packageName}-backend-requires.json"
    (builtins.toJSON backendRequires);

  # ── Stage 2 & Stage 3: View staging, merge, manifest build, sign, pack, verify ──
  stubDigestChecks = lib.concatMapStringsSep "\n" (
    p: ''
      check_stub_digest \
        ${lib.escapeShellArg p.stubPlat} \
        ${lib.escapeShellArg p.variantId} \
        ${lib.escapeShellArg p.stubExt} \
        "$1"
    ''
  ) resolvedPlatforms;

  viewDirChecks = lib.concatMapStringsSep "\n" (
    p: ''
      verify_staged_view_dir ${lib.escapeShellArg p.variantId} "$1"
    ''
  ) resolvedPlatforms;

  verifyPlatformCalls = lib.concatMapStringsSep "\n" (
    p: ''
      lcn-pkg verify "$out/${packageName}-${version}.lgx" \
        --trust:dev-keys/trust.json \
        --platform:${lib.escapeShellArg p.verifyPlatform} | tee -a "$out/verify-report.txt"
    ''
  ) resolvedPlatforms;

  appLgxPkg =
    assert evalChecks;
    pkgs.stdenvNoCC.mkDerivation {
      pname = "${packageName}-app-lgx";
      inherit version;
      dontUnpack = true;
      # [STUB-FORMAT.md §6.1] Never strip, patch, or re-sign deterministic format-1 view stubs.
      dontStrip = true;
      dontPatchELF = true;
      dontFixup = true;
      dontFixDarwinDylibNames = true;

      nativeBuildInputs = [
        lcnPkg
        lcnViewKit
        lcnViewStub
        pkgs.b3sum
        pkgs.python3
      ];

      buildPhase = ''
        set -euo pipefail
        mkdir -p work/view-src work/view-stage work/merged "$out/staged"

        check_stub_digest() {
          local stubPlat="$1" vid="$2" ext="$3" rootDir="$4"
          local stubPath="$rootDir/variants/$vid/lib/lib${viewModuleName}.view.$ext"
          if [ ! -f "$stubPath" ] || [ -L "$stubPath" ]; then
            echo "FAIL: missing or symlinked format-1 view stub: $stubPath" >&2
            exit 1
          fi
          local want got
          want="$(lcn-viewstub digest --format 1 --platform "$stubPlat" ${lib.escapeShellArg viewModuleName})"
          got="$(b3sum --no-names "$stubPath")"
          if [ "$want" != "$got" ]; then
            echo "FAIL: stub digest mismatch for ${viewModuleName} ($stubPlat): got $got, want $want" >&2
            exit 1
          fi
        }

        verify_staged_view_dir() {
          local vid="$1" rootDir="$2"
          local vdir="$rootDir/variants/$vid/${viewModuleName}"
          logos-qml-check \
            ${lib.concatMapStringsSep " " (m: "--module ${lib.escapeShellArg m}") extraQmlModules} \
            --view-dir "$vdir"
          ${lib.optionalString hasBackend ''
            for pair in "backend.lcnbd:${generated}/${moduleName}.lcnbd" "backend.schema.cbor:${generated}/${moduleName}.schema.cbor"; do
              rel="''${pair%%:*}"
              ref="''${pair#*:}"
              if [ ! -f "$vdir/$rel" ] || [ -L "$vdir/$rel" ] || [ ! -s "$vdir/$rel" ]; then
                echo "FAIL: missing mandatory B2-C1 file $vdir/$rel" >&2
                exit 1
              fi
              if ! cmp -s "$vdir/$rel" "$ref"; then
                echo "FAIL: staged $vdir/$rel differs from generated backend artifact $ref" >&2
                exit 1
              fi
            done
          ''}
        }

        run_stub_checks() {
          ${stubDigestChecks}
        }

        run_view_dir_checks() {
          ${viewDirChecks}
        }

        # ── Stage 1b: Backend staging (when paired with a backend) ──────────
        view_requires_args=(
          ${lib.concatMapStringsSep "\n  " (r: "--requires ${lib.escapeShellArg r}") viewRequires}
        )

        ${lib.optionalString hasBackend ''
          mkdir -p "$out/lib" work/backend-stage work/contracts
          cp "${backendModule}/lib/lib${libName}${dylib}" "$out/lib/"
          ${lib.optionalString configured ''
            mkdir -p "$out/share/logos-core"
            cp "${configDeclaration}/share/logos-core/configuration-declaration.cbor" "$out/share/logos-core/"
          ''}
          ${lib.optionalString runConform ''
            cp "${conformReport}" "$out/conform-report.txt"
          ''}

          cp "${contractFile}" "work/contracts/${moduleName}.cddl"
          lcn-pkg pack \
            --package:${lib.escapeShellArg packageName} \
            --version:${lib.escapeShellArg version} \
            --module:${lib.escapeShellArg moduleName} \
            --binary:"${backendModule}/lib/lib${libName}${dylib}" \
            --contract:"work/contracts/${moduleName}.cddl" \
            ${packSupportArgs} \
            ${packImplArgs} \
            ${packExtArgs} \
            --schema:backend-cddl="work/contracts/${moduleName}.cddl" \
            ${packSupportSchemaArgs} \
            --data:backend-lcnbd="${generated}/${moduleName}.lcnbd" \
            ${packPermArg} \
            ${packConfigArg} \
            --stage-only:work/backend-stage

          # Inject optional backend `requires` (e.g. consent_prompt [G1284]) into backend manifest.cbor
          # before `lcn-view-kit merge-manifest`, computing commitment fields from primary_contract.
          python3 -I ${./app_lgx_helpers.py} inject-requires \
            work/backend-stage/manifest.cbor \
            ${backendRequiresJson}

          # Compute backend primary_contract 4-key commitment CBOR hex directly from manifest.cbor.
          backend_commitment_hex="$(python3 -I ${./app_lgx_helpers.py} extract-primary-contract work/backend-stage/manifest.cbor)"
          view_requires_args+=("--requires" "$backend_commitment_hex=single")
        ''}

        # ── Stage 2: Symlink-preserving view assembly (`cp -RP` [B2-C5]) ────
        if [ -L "${qmlDir}" ]; then
          echo "FAIL: qmlDir must not be a symlink: ${qmlDir}" >&2
          exit 1
        fi
        # CRITICAL [B2-C5]: ALWAYS use `cp -RP` (NEVER `cp -rL`), so symlinks inside qmlDir
        # remain symlinks and are caught fail-closed by `lcn-view-kit`'s `O_NOFOLLOW` check.
        cp -RP "${qmlDir}/." work/view-src/
        # Make only real directories writable; never follow or chmod symlinks.
        find work/view-src -type d -exec chmod u+w {} +

        ${lib.optionalString (iconsDir != null) ''
          if [ -L "${iconsDir}" ]; then
            echo "FAIL: iconsDir must not be a symlink: ${iconsDir}" >&2
            exit 1
          fi
          while IFS= read -r -d "" rel; do
            rel="''${rel#./}"
            if [ -e "work/view-src/$rel" ] || [ -L "work/view-src/$rel" ]; then
              if [ ! -d "${iconsDir}/$rel" ] || [ -L "${iconsDir}/$rel" ] || [ ! -d "work/view-src/$rel" ] || [ -L "work/view-src/$rel" ]; then
                echo "FAIL: iconsDir entry '$rel' collides with qmlDir entry" >&2
                exit 1
              fi
            fi
          done < <(cd "${iconsDir}" && find . -mindepth 1 -print0)
          cp -RP "${iconsDir}/." work/view-src/
          find work/view-src -type d -exec chmod u+w {} +
        ''}

        # Prevent view sources from spoofing or shadowing backend descriptor/schema files [B2-C1].
        for reserved in backend.lcnbd backend.schema.cbor; do
          if [ -e "work/view-src/$reserved" ] || [ -L "work/view-src/$reserved" ]; then
            echo "FAIL: qmlDir/iconsDir must not contain reserved file '$reserved' (B2-C1)" >&2
            exit 1
          fi
        done

        ${lib.optionalString hasBackend ''
          # [B2-C1] Mandatory regular non-native backend files inside `<viewModuleName>/`.
          cp "${generated}/${moduleName}.lcnbd" work/view-src/backend.lcnbd
          cp "${generated}/${moduleName}.schema.cbor" work/view-src/backend.schema.cbor
          chmod 0644 work/view-src/backend.lcnbd work/view-src/backend.schema.cbor
        ''}

        # Run `lcn-view-kit stage` (internally runs full `logos-qml-check`, `O_NOFOLLOW` tree walk,
        # deterministic format-1 stub emission, `view.cbor` emission + round-trip PNG/IHDR check,
        # and `qt_view.config` without `default_artifact` or `live_reconfiguration`).
        lcn-view-kit stage \
          --package ${lib.escapeShellArg packageName} \
          --version ${lib.escapeShellArg version} \
          --module ${lib.escapeShellArg viewModuleName} \
          --qml-dir work/view-src \
          --entry ${lib.escapeShellArg entry} \
          --title ${lib.escapeShellArg title} \
          ${lib.optionalString (icon != null) "--icon ${lib.escapeShellArg icon}"} \
          --stub-format 1 \
          --schema-cddl "${lcnViewKit}/share/lcn-view-kit/qt_view_config.cddl" \
          ${lib.concatMapStringsSep " " (p: "--platform ${lib.escapeShellArg p.stubPlat}") resolvedPlatforms} \
          ${lib.concatMapStringsSep " " (p: "--permission ${lib.escapeShellArg p}") viewPermissions} \
          ''${view_requires_args[@]+"''${view_requires_args[@]}"} \
          ${lib.concatMapStringsSep " " (m: "--qml-module ${lib.escapeShellArg m}") extraQmlModules} \
          --out work/view-stage

        # Post-stage verification gates [STUB-FORMAT.md §6.1, B2-C1].
        run_stub_checks work/view-stage
        run_view_dir_checks work/view-stage

        # ── Stage 3: Merge backend + view stages & build signed `.lgx` ──────
        ${if hasBackend then ''
          lcn-view-kit merge-manifest \
            --backend-stage work/backend-stage \
            --view-stage work/view-stage \
            --out work/merged
        '' else ''
          cp -RP work/view-stage/. work/merged/
        ''}

        # Post-merge verification gates (stub digest + view-dir + B2-C1 files).
        run_stub_checks work/merged
        run_view_dir_checks work/merged

        lcn-pkg manifest build work/merged/manifest.edn \
          --variants:work/merged/variants \
          --out:work/merged/manifest.cbor

        python3 -I ${./app_lgx_helpers.py} verify-merged-manifest \
          work/merged/manifest.cbor \
          ${lib.escapeShellArg (if hasBackend then moduleName else "")} \
          ${lib.escapeShellArg viewModuleName} \
          ${backendRequiresJson}

        # Preserve unsigned staged tree for multi-platform universal `.lgx` merging.
        cp -RP work/merged/manifest.edn work/merged/manifest.cbor work/merged/variants "$out/staged/"
        run_stub_checks "$out/staged"

        ${if signingKey != null then ''
          lcn-pkg sign work/merged/manifest.cbor \
            --kid:${lib.escapeShellArg signingKid} \
            --key:${lib.escapeShellArg signingKey} \
            --out:work/merged/manifest.cose
          lcn-pkg lgx pack \
            --manifest:work/merged/manifest.cbor \
            --cose:work/merged/manifest.cose \
            --variants:work/merged/variants \
            --out:"$out/${packageName}-${version}.lgx"
        '' else if devSign then ''
          mkdir -p dev-keys
          pub_hex="$(lcn-pkg keygen --out:dev-keys/dev.key | tail -n 1 | awk '{print $NF}')"
          lcn-pkg sign work/merged/manifest.cbor \
            --kid:${lib.escapeShellArg signingKid} \
            --key:dev-keys/dev.key \
            --out:work/merged/manifest.cose
          lcn-pkg lgx pack \
            --manifest:work/merged/manifest.cbor \
            --cose:work/merged/manifest.cose \
            --variants:work/merged/variants \
            --out:"$out/${packageName}-${version}.lgx"
          cat > dev-keys/trust.json <<EOF
          {"anchors":[{"kid":"${signingKid}","public_key":"$pub_hex","packages":["${packageName}"]}]}
          EOF
          : > "$out/verify-report.txt"
          ${verifyPlatformCalls}
        '' else ""}
      '';

      installPhase = "true";

      passthru =
        {
          inherit lcnViewKit lcnViewStub;
        }
        // lib.optionalAttrs hasBackend {
          inherit generated backendModule;
          conformCheck =
            if !runConform then
              null
            else if configured then
              configuredConform
            else
              backendModule.conformCheck;
        }
        // lib.optionalAttrs (hasBackend && configured) {
          inherit configTool configDeclaration configuredConform;
        };
    };
in
appLgxPkg
