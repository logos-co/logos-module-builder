{
  description = "Logos Module Builder - Shared library for building Logos modules with minimal boilerplate";

  inputs = {
    logos-nix.url = "github:logos-co/logos-nix";
    # Optional newer rustc for crates whose deps out-pace the nixpkgs rustc
    # (opt-in per module via metadata `nix.rust.toolchain`).
    rust-overlay.url = "github:oxalica/rust-overlay";
    rust-overlay.inputs.nixpkgs.follows = "nixpkgs";
    # SDK and module deps — owned by this builder, injected into backends.
    #
    # Unpinned again: this used to carry a rev (620f2e1, tip of
    # feat/sdk-codegen-b3-d11) because the B3/B4 SDK split — the capability
    # split and the generator entry points this builder calls (buildHeaders'
    # contract-driven wrapper, the qt-generator hand-off) — had not reached
    # master. logos-cpp-sdk#138 ("split the SDK by capability, retire the
    # provider-header path, and harden the cdylib decode") MERGED and closed
    # that gap; master (95d7b3a) carries cpp/logos_host_services.h and the rest
    # of the split, so plain master is correct again. NOTE: the PR was
    # SQUASH-merged, so `git merge-base --is-ancestor 620f2e1 master` is
    # correctly false — ancestry is the wrong test, the files are the test.
    logos-cpp-sdk.url = "github:logos-co/logos-cpp-sdk";
    logos-cpp-sdk.inputs.logos-nix.follows = "logos-nix";
    logos-cpp-sdk.inputs.logos-protocol.follows = "logos-protocol";
    # Protocol layer (transports + lp_* C ABI + the protocol semver every
    # module gets stamped with) and the Qt developer layer modules link.
    #
    # Unpinned again: this used to carry c8bab12 because logos-qt-host (in
    # logos-plugin-qt, below) calls TokenManager::forIdentity/isolateIdentity,
    # which lived only on feat/per-client-token-store. logos-protocol#59
    # ("per-client token store, the host-services C ABI, and a container
    # shape-check") MERGED, so master (f4407ff) now has both
    # forIdentity/isolateIdentity in cpp/token_manager.h and
    # lp_grant_host_services/lp_token_keys in cpp/logos_protocol.h. Since this
    # input is the one every other protocol consumer here `follows`, master is
    # now the right thing for the whole closure to land on. NOTE: SQUASH-merged,
    # so ancestry of c8bab12 in master is correctly false — check the files.
    logos-protocol.url = "github:logos-co/logos-protocol";
    logos-protocol.inputs.logos-nix.follows = "logos-nix";
    # Unpinned: feat/sdk-codegen-b3-d11 merged (logos-qt-sdk#33), so the header
    # this builder probes and the logos-qt-generator it takes are both on master
    # in their B3 shape. Also SQUASH-merged — ancestry of aca2951 in master is
    # correctly false; the files are what to check.
    #
    # Worth recording why this one mattered: nothing makes logos-qt-sdk `follows`
    # anywhere, so a single revision across consumers was upheld by hand-pinning
    # the same rev — and it had already drifted (this repo pinned aca2951 while
    # logos-test-framework and logos-basecamp pinned 8a06b870). Tracking master
    # makes the one-revision property structural instead of conventional.
    logos-qt-sdk.url = "github:logos-co/logos-qt-sdk";
    logos-qt-sdk.inputs.logos-protocol.follows = "logos-protocol";
    logos-qt-sdk.inputs.logos-cpp-sdk.follows = "logos-cpp-sdk";
    # And its logos-plugin-qt, for the same reason the two follows above exist,
    # with a sharper failure mode. logos-qt-sdk carries its OWN logos-plugin-qt;
    # without this it built at a different rev from ours while being FED our
    # logos-protocol by the follows above. That is not a stale-pin annoyance —
    # logos_consumer.h upper-bounds the protocol MINOR it admits consumers
    # against, so a plugin-qt older than our protocol is a COMPILE ERROR, and the
    # closure carries two logos-qt-host builds besides. Measured on protocol 0.9:
    # ours resolved to the raised bound while this one stayed three revs back and
    # failed the build.
    logos-qt-sdk.inputs.logos-plugin-qt.follows = "logos-plugin-qt";
    logos-module.url = "github:logos-co/logos-module";
    # UI modules (type: ui, ui_qml) always use Qt.
    #
    # This backend also owns the Qt HOST RUNTIME every plugin links
    # (packages.<sys>.logos-qt-host), so its logos-protocol input is now
    # load-bearing and must be the SAME logos-protocol the module links —
    # exactly the reason logos-qt-sdk above carries the same `follows`. Two
    # protocol builds on one link line means two TokenManager singletons.
    #
    # Unpinned again. This used to carry an explicit rev because the builder
    # needs two outputs master did not have — packages.<sys>.logos-qt-host and
    # .logos-qt-host-generator — and without them `rust-native-dep` and
    # `test-framework-integration` do not even EVALUATE. logos-plugin-qt#19
    # ("the Qt host runtime and cdylib-glue generator") MERGED and closed that
    # gap: master (9b2c64e) publishes both, keyed by `forAllTargets`, so even
    # packages.x86_64-windows.logos-qt-host resolves. NOTE: SQUASH-merged, so
    # `merge-base --is-ancestor 2d25069 master` is correctly false; the outputs
    # in master's flake.nix are the test that matters.
    #
    # It no longer needs .logos-view-templates from here. The four LogosView*.in
    # templates moved OUT of this backend into logos-view-module (below), which
    # owns the ui_qml authoring flavour end to end; logos-plugin-qt is now
    # exclusively what makes a cdylib module loadable by logos-module-loader-qt.
    #
    # The old 2d25069 pin was the tip of feat/b4-qt-host-windows-target; the
    # whole of it, Windows target included, is in master via #19. master's
    # cmake/ directory is GONE — that is expected, not a regression: the view
    # templates moved to logos-view-module (below) and cmake/LogosModule.cmake
    # lives in THIS repo, so the builder never reads cmake/ from this backend.
    logos-plugin-qt.url = "github:logos-co/logos-plugin-qt";
    logos-plugin-qt.inputs.logos-nix.follows = "logos-nix";
    logos-plugin-qt.inputs.logos-protocol.follows = "logos-protocol";
    # Core modules (type: core) use this backend — defaults to Qt, swappable
    # later. It MUST stay on the same rev as logos-plugin-qt above: the two
    # inputs are selected per module TYPE, they both carry the Qt host runtime,
    # and a split pin means core modules and ui modules link two different
    # copies of it — two logos-qt-hosts in one closure. Unpinned together with
    # logos-plugin-qt above now that logos-plugin-qt#19 has merged.
    logos-plugin-core.url = "github:logos-co/logos-plugin-qt";
    logos-plugin-core.inputs.logos-protocol.follows = "logos-protocol";
    nix-bundle-lgx.url = "github:logos-co/nix-bundle-lgx";
    nix-bundle-logos-module-install.url = "github:logos-co/nix-bundle-logos-module-install";
    # `#lgx` is bundled by the first and `#install` by the second, so a split pin
    # writes two DIFFERENT manifest schemas from one commit — measured on
    # evm_signer_ui: 0.6.0 carrying optional_dependencies out of `#lgx`, 0.5.0
    # silently dropping it out of `#install`.
    nix-bundle-logos-module-install.inputs.nix-bundle-lgx.follows = "nix-bundle-lgx";
    # Rev-pinned: `view-interface-abi` below reads this runtime's HOST-side
    # declaration of the view plugin interfaces and diffs it against the
    # module-side templates from logos-view-module. Both sides moved to the
    # qt-host runtime together, so a master pin here would compare the new
    # templates against the old host and fail on a difference that does not
    # exist. UNPINNED now: logos-view-module-runtime#25 merged, so master carries
    # the qt-host repoint and no longer rev-pins logos-plugin-qt itself — the two
    # sides of the ABI check are back in step on master.
    logos-view-module-runtime.url = "github:logos-co/logos-view-module-runtime";
    # The MODULE side of that same pair, and the ui_qml authoring flavour as a
    # whole: LogosViewModule.cmake, the four LogosView*.in templates
    # logos_module(REP_FILE ...) instantiates, and the view glue generator.
    # They used to live in logos-plugin-qt; that backend is now exclusively
    # what makes a cdylib module loadable by logos-module-loader-qt, so the
    # authoring half moved to the repo that owns it end to end.
    #
    # Two things here consume it, and they want the SAME bytes: the
    # `view-interface-abi` check below reads
    # packages.<sys>.logos-view-templates/LogosView*.h.in directly, and
    # lib/{mkLogosModule,buildCppPlugin}.nix hand that same store path to
    # every plugin build as LOGOS_VIEW_TEMPLATE_DIR (cmake flag + env var),
    # because cmake/LogosModule.cmake here refuses to guess.
    #
    # ACYCLIC: logos-view-module is a LEAF — its only input is logos-nix, so it
    # cannot reach back to this builder. That is the property that let the
    # templates move at all; logos-plugin-qt could not host both consumers
    # without one of them depending on the other the wrong way round.
    #
    # Rev-pinned for the same reason logos-plugin-qt is: `nix flake update` must
    # not be able to walk this back to a commit without
    # packages.<sys>.logos-view-templates, which `view-interface-abi` and every
    # ui_qml plugin build need. UNPINNED: 1f95a75 (the #2 merge that moved the
    # templates in) IS this repo's master tip, so the pin was already a no-op.
    logos-view-module.url = "github:logos-co/logos-view-module";
    logos-view-module.inputs.logos-nix.follows = "logos-nix";
    # Test framework for module unit tests.
    #
    # Rev-pinned, unlike before: mkLogosModuleTests now passes
    # -DLOGOS_QT_HOST_ROOT, and it is LogosTest.cmake on this branch that
    # prefers it (master's copy knows only LOGOS_QT_SDK_ROOT). Left unpinned,
    # `nix flake update` silently locks master and `test-framework-integration`
    # links the unit tests against the wrong runtime root. UNPINNED: that gap is
    # closed — logos-test-framework#6 merged and master's cmake/LogosTest.cmake
    # now knows LOGOS_QT_HOST_ROOT (6 references), which is what the pin was
    # waiting on.
    logos-test-framework.url = "github:logos-co/logos-test-framework";
    logos-test-framework.inputs.logos-cpp-sdk.follows = "logos-cpp-sdk";
    # The Rust SDK provides logos-lidl-gen (the generator the builder runs for
    # codegen.rust modules) and the SDK source the crate links. logos-rust-sdk
    # depends BACK on this builder for its own integration tests, so its
    # logos-module-builder input is cut with `follows` to break the cycle — we
    # only consume its lidl-gen package + source tree, never its tests. The other
    # branch-pinned test-only inputs are cut too so they aren't fetched.
    #
    # Unpinned: 0b4b8ed was already ON master, just behind it — the rev carried no
    # stated reason, unlike the others here. Master adds only #39 (deletes a dead
    # gen_provider example) and #40 (CI), neither of which touches logos-lidl-gen
    # or the SDK source this builder consumes.
    logos-rust-sdk.url = "github:logos-co/logos-rust-sdk";
    logos-rust-sdk.inputs.logos-nix.follows = "logos-nix";
    logos-rust-sdk.inputs.logos-module-builder.follows = "logos-cpp-sdk";
    logos-rust-sdk.inputs.logos-logoscore-cli.follows = "logos-cpp-sdk";
    nixpkgs.follows = "logos-nix/nixpkgs";

    # ── logos-core-nim v2 toolchain inputs (for mkLogosUiLgxPackage) ────────
    # logos-sdk-cpp master 7b55e84: the route lease (`RouteLease`, on logos-sdk-common 3686c61:
    # docs/ROUTE-LEASE.md), as the apps pin it. logos-sdk-common follows it.
    logos-sdk-cpp.url = "github:logos-co/logos-sdk-cpp/7b55e8460867f928dcba8763bdfc63502c25f1cc";
    logos-sdk-common.follows = "logos-sdk-cpp/logos-sdk-common";
    lcn-nixpkgs.follows = "logos-sdk-cpp/nixpkgs";
    # No `inputs.logos-sdk-common.follows` on core: core's nimble-deps guard holds logos-sdk-common at its
    # nimble.lock (v0.1.11, e701e580), so core keeps the one its own flake.lock holds (e701e580) while the
    # SDK takes 3686c61 (e701e580..3686c61: README, docs/ROUTE-LEASE.md, lcn_conform.nim and testing/*
    # only). The follow comes back once core's lock moves to a common at or after 3686c61 (after the core
    # hold lifts).
    logos-core-nim = {
      url = "github:logos-co/logos-core-nim/d8f754ccd553f42e6cd0d87668da932daf3e7cbb";
    };
    logos-view-module-v2 = {
      url = "github:logos-co/logos-view-module/logos-core-nim";
      flake = false;
    };
    logos-view-module-runtime-v2 = {
      url = "github:logos-co/logos-view-module-runtime/logos-core-nim";
      flake = false;
    };
    # Qt-free view-kit (`lcn-view-kit`, `logos-qml-check`) and format-1 view stub tool (`lcn-viewstub`)
    # at pushed Q5 commit `e5db3cc` (Phase 5 B2 Wave 0b, [G1280]).
    logos-qt-host = {
      url = "github:logos-co/logos-qt-host/e5db3ccfa7250887821d8a74a754c912b486cf39";
    };
  };

  outputs = { self, nixpkgs, logos-nix, logos-cpp-sdk, logos-protocol, logos-qt-sdk, logos-module, logos-plugin-qt, logos-plugin-core, logos-view-module, logos-view-module-runtime, nix-bundle-logos-module-install, nix-bundle-lgx, logos-test-framework, logos-rust-sdk, rust-overlay ? null, logos-sdk-cpp, logos-sdk-common, lcn-nixpkgs, logos-core-nim, logos-view-module-v2, logos-view-module-runtime-v2, logos-qt-host, ... }:
    let
      systems = [ "aarch64-darwin" "x86_64-darwin" "aarch64-linux" "x86_64-linux" ];

      forAllSystems = f: nixpkgs.lib.genAttrs systems (system: f {
        inherit system;
        pkgs = import nixpkgs { inherit system; };
      });

      # Import the library functions
      # Use rawLib from backends — we inject logos-cpp-sdk/logos-module ourselves
      lib = import ./lib {
        inherit nixpkgs nix-bundle-lgx nix-bundle-logos-module-install;
        inherit logos-nix;
        inherit logos-cpp-sdk logos-protocol logos-qt-sdk logos-module logos-test-framework logos-rust-sdk;
        # The FLAKE, not its lib: the cdylib glue generator is a package of it.
        inherit logos-plugin-qt;
        # Likewise a FLAKE, for packages.<sys>.logos-view-templates — the
        # LOGOS_VIEW_TEMPLATE_DIR every ui_qml plugin build is handed.
        inherit logos-view-module;
        inherit rust-overlay;
        inherit (nixpkgs) lib;
        uiBackend = logos-plugin-qt.rawLib or logos-plugin-qt.lib;
        coreBackend = logos-plugin-core.rawLib or logos-plugin-core.lib;
        builderRoot = ./.;
      };
      # v2 logos-core-nim UI app .lgx builder (`lib.mkLogosUiLgxPackage`)
      lcnSystems = [ "aarch64-darwin" "x86_64-linux" "aarch64-linux" ];
      mkLcnTools = system:
        let
          lcnPkgs = lcn-nixpkgs.legacyPackages.${system};
          isDarwin = lcnPkgs.stdenv.hostPlatform.isDarwin;
          lcnStdenv = if isDarwin then lcnPkgs.llvmPackages_21.stdenv else lcnPkgs.gcc15Stdenv;
          logosSdkCpp = logos-sdk-cpp.packages.${system}.logos-sdk-cpp;
          lcnCommon = logos-sdk-common.packages.${system}.lcn-common;
          lcnConform = logos-sdk-common.packages.${system}.lcn-conform;
          lcnPkg = logos-core-nim.packages.${system}.lcn-pkg;
          lcnViewKit = logos-qt-host.packages.${system}.lcn-view-kit;
          lcnViewStub = logos-qt-host.packages.${system}.default;
          mkLogosCppModule = logos-sdk-cpp.lib.${system}.mkLogosCppModule;

          logosViewModule = lcnStdenv.mkDerivation {
            pname = "logos-view-module-v2";
            version = "2.0.0";
            src = logos-view-module-v2;
            nativeBuildInputs = [ lcnPkgs.cmake logosSdkCpp ];
            cmakeFlags = [
              "-DCMAKE_PREFIX_PATH=${logosSdkCpp}"
              "-DLOGOS_VIEW_MODULE_BUILD_TESTS=OFF"
            ];
          };

          # Standalone zero-Qt `logos-qt-gen` CLI built directly from qt-sdk + tools/logos-qt-gen.
          logosQtGen = lcnStdenv.mkDerivation {
            pname = "logos-qt-gen";
            version = "2.0.0";
            src = logos-view-module-runtime-v2;
            nativeBuildInputs = [ logosSdkCpp ];
            dontConfigure = true;
            buildPhase = ''
              $CXX -std=c++20 -O2 -Wall -Wextra -Wpedantic -Werror \
                -Iqt-sdk/include -I${logosSdkCpp}/include \
                -o logos-qt-gen tools/logos-qt-gen/main.cpp
            '';
            installPhase = ''
              install -Dm755 logos-qt-gen $out/bin/logos-qt-gen
            '';
          };

          mkLogosUiLgxPackage = import ./nix/mkLogosUiLgxPackage.nix {
            pkgs = lcnPkgs;
            inherit logosSdkCpp mkLogosCppModule lcnCommon lcnConform lcnPkg logosQtGen logosViewModule;
          };

          mkLogosAppLgxPackage = import ./nix/mkLogosAppLgxPackage.nix {
            pkgs = lcnPkgs;
            inherit logosSdkCpp mkLogosCppModule lcnCommon lcnConform lcnPkg lcnViewKit lcnViewStub logosViewModule;
          };
        in
        {
          inherit lcnPkgs logosSdkCpp lcnCommon lcnConform lcnPkg lcnViewKit lcnViewStub logosViewModule logosQtGen mkLogosUiLgxPackage mkLogosAppLgxPackage;
        };

      lcnToolsBySystem = nixpkgs.lib.genAttrs lcnSystems mkLcnTools;

      # Export the library functions for use by modules
      libWithV2 = lib // {
        mkLogosUiLgxPackage =
          { system, ... }@args:
          lcnToolsBySystem.${system}.mkLogosUiLgxPackage (builtins.removeAttrs args [ "system" ]);
        mkLogosUiLgxPackageFor = system: lcnToolsBySystem.${system}.mkLogosUiLgxPackage;
        mkLogosAppLgxPackage =
          { system, ... }@args:
          lcnToolsBySystem.${system}.mkLogosAppLgxPackage (builtins.removeAttrs args [ "system" ]);
        mkLogosAppLgxPackageFor = system: lcnToolsBySystem.${system}.mkLogosAppLgxPackage;
      };
    in
    {
      # Export the library functions for use by modules
      lib = libWithV2;

      # The logos-rust-sdk source tree at the rev this builder pins — exposed so a
      # codegen.rust module can stage it as `../logos-rust-sdk-src` to generate its
      # Cargo.lock against the SAME SDK the builder links, without needing a
      # logos-rust-sdk input in the module's own flake.
      packages = forAllSystems ({ pkgs, ... }: {
        rust-sdk-src = pkgs.runCommand "logos-rust-sdk-src" {} "cp -r ${logos-rust-sdk} $out";
      });

      # Also expose as an overlay for convenience
      overlays.default = final: prev: {
        logosModuleBuilder = lib;
      };

      # Templates for scaffolding new modules
      templates = {
        default = {
          path = ./templates/minimal-module;
          description = "Minimal Logos module template";
        };

        with-external-lib = {
          path = ./templates/external-lib-module;
          description = "Logos module template with external library";
        };

        ui-qml-backend = {
          path = ./templates/ui-qml-backend;
          description = "Logos ui_qml module with C++ backend (process-isolated) and QML view";
        };

        ui-qml = {
          path = ./templates/ui-qml;
          description = "Logos ui_qml module (QML-only, no C++ backend)";
        };

        rust = {
          path = ./templates/rust-module;
          description = "Minimal Logos module written in Rust";
        };

        rust-with-external-lib = {
          path = ./templates/rust-external-lib-module;
          description = "Logos module written in Rust, linking an external C library";
        };
      };

      # Tests — mostly pure Nix evaluation, but NOT entirely: test-platform-triples
      # instantiates five package sets (including the mingw cross) to assert the
      # os/architecture/abi table against reality rather than against itself.
      checks = forAllSystems ({ pkgs, system, ... }: {
        default = import ./tests {
          inherit pkgs;
          inherit (nixpkgs) lib;
          inherit (lib) parseMetadata common mkExternalLib;
        };
        # Integration test: actually builds a QML module from a fixture
        qml-integration = import ./tests/test-qml-integration.nix {
          inherit pkgs;
          mkLogosQmlModule = lib.mkLogosQmlModule;
          fixturesRoot = ./tests/fixtures;
        };
        # A ui_qml app whose backend runs as a core module: one .lgx, both halves.
        qml-module-backend = import ./tests/test-qml-module-backend.nix {
          inherit pkgs;
          mkLogosQmlModule = lib.mkLogosQmlModule;
          fixturesRoot = ./tests/fixtures;
          logosModule = logos-module.packages.${system}.default;
        };
        # Integration test: builds and runs unit tests via logos-test-framework
        test-framework-integration = import ./tests/test-framework-integration.nix {
          inherit pkgs;
          mkLogosModuleTests = lib.mkLogosModuleTests;
          inherit (lib) parseMetadata;
          fixturesRoot = ./tests/fixtures;
        };
        # Unit tests linking two shared external libraries: one rpath entry per lib dir.
        external-lib-rpath = import ./tests/test-external-lib-rpath.nix {
          inherit pkgs;
          mkLogosModuleTests = lib.mkLogosModuleTests;
          fixturesRoot = ./tests/fixtures;
        };
        # #lgx and #install carry the runtime closure of the plugin they package.
        install-closure = import ./tests/test-install-closure.nix {
          inherit pkgs;
          mkLogosModule = lib.mkLogosModule;
          fixturesRoot = ./tests/fixtures;
          runtimeLib = (lib.common.mkPkgs system).jansson.out;
        };
        # Integration test: verifies static library (.a) support in EXTERNAL_LIBS
        static-extlib = import ./tests/test-static-extlib.nix {
          inherit pkgs;
        };
        # A flake-input library with nested headers and lib/cmake/, staged the
        # same way for the module build and for mkLogosModuleTests.
        external-lib-flake = import ./tests/test-external-lib-flake.nix {
          inherit pkgs;
          inherit (lib) mkLogosModule mkLogosModuleTests;
          fixturesRoot = ./tests/fixtures;
        };
        # WHICH Qt host runtime logos_module() links, and that a root with no
        # host runtime in it is a hard error rather than a silent skip.
        qt-host-repoint = import ./tests/test-qt-host-repoint.nix {
          inherit pkgs;
        };
        # The module-side and host-side declarations of the view plugin
        # interfaces must agree. Two copies that cannot be merged, bound only
        # by an IID string, where a mismatch is silent — see the file header.
        # This repo is the only one that sees both sides.
        view-interface-abi = import ./tests/test-view-interface-abi.nix {
          inherit pkgs;
          viewTemplates =
            logos-view-module.packages.${system}.logos-view-templates
              or (throw ("logos-module-builder: the pinned logos-view-module "
                + "predates packages.<sys>.logos-view-templates, so the "
                + "LogosView*.in templates cannot be located. Bump the "
                + "logos-view-module input — the templates moved OUT of "
                + "logos-plugin-qt into it, so neither logos-plugin-qt nor "
                + "logos-protocol is the pin to touch."));
          viewRuntime = logos-view-module-runtime;
        };
        # Integration test: a Rust cdylib module with an external system build dep
        # declared via the `nix.rust` block — proves pkg-config/openssl-style deps
        # reach the crate's buildRustPackage compile.
        rust-native-dep = import ./tests/test-rust-native-dep.nix {
          inherit pkgs;
          mkLogosModule = lib.mkLogosModule;
          fixturesRoot = ./tests/fixtures;
        };
        # Ground truth for the module-impl C ABI: BUILD a module per language
        # backend and read the resulting plugin's symbol table. The per-backend
        # source checks (logos-cpp-sdk#144, logos-rust-sdk#46) validate each
        # EMITTER; only this repo sees the carrier that hands the emitter its
        # protocol version, and only an artifact shows what actually compiled
        # in. See the file header.
        # A universal module with optional_dependencies, through the whole
        # writer -> reader universal glue (logos-plugin-qt#37).
        universal-optional-deps = import ./tests/test-universal-optional-deps.nix {
          inherit pkgs;
          mkLogosModule = lib.mkLogosModule;
          fixturesRoot = ./tests/fixtures;
          templatesRoot = ./templates;
        };
        # A core module that declares intents ships its metadata.json.
        intent-declarations = import ./tests/test-intent-declarations.nix {
          inherit pkgs;
          mkLogosModule = lib.mkLogosModule;
          templatesRoot = ./templates;
        };
        module-impl-abi-nm = import ./tests/test-module-impl-abi-nm.nix {
          inherit pkgs;
          mkLogosModule = lib.mkLogosModule;
          fixturesRoot = ./tests/fixtures;
          templatesRoot = ./templates;
          moduleImplAbi =
            logos-protocol.packages.${system}.module-impl-abi
              or (throw ("logos-module-builder: the pinned logos-protocol "
                + "predates packages.<sys>.module-impl-abi, so the declared "
                + "module-impl export list cannot be read. Bump the "
                + "logos-protocol input — the list is published by the repo "
                + "that owns the ABI precisely so no consumer has to keep its "
                + "own copy."));
        };
      } // nixpkgs.lib.optionalAttrs (builtins.elem system lcnSystems) (
        let
          t = lcnToolsBySystem.${system};
          sampleUiLgx = t.mkLogosUiLgxPackage {
            packageName = "sample-ui-app";
            version = "0.1.0";
            src = ./tests/ui-lgx-v2-sample;
            moduleName = "sample_ui_backend";
            contractFile = ./tests/ui-lgx-v2-sample/contracts/sample_ui_backend.cddl;
            supportFiles = [
              "${t.logosViewModule}/share/logos-view-module/contracts/lcn_ui_model.cddl"
            ];
            qmlDir = ./tests/ui-lgx-v2-sample/qml;
            iconsDir = ./tests/ui-lgx-v2-sample/icons;
            appMeta = {
              display_name = "Sample UI App";
              description = "Phase 1 mkLogosUiLgxPackage verification sample";
              category = "developer";
              main_qml = "Main.qml";
              icon = "app-icon.svg";
              intent_actions = [ "sample.open" ];
            };
            devSign = true;
            runConform = true;
          };
          # A UI package whose backend declares a configuration (`configurationFile`).
          configSample = ./tests/ui-lgx-v2-config-sample;
          sampleCfgUiLgx = t.mkLogosUiLgxPackage {
            packageName = "sample-cfg-ui-app";
            version = "0.1.0";
            src = configSample;
            moduleName = "sample_cfg_ui_backend";
            contractFile = "${configSample}/contracts/sample_cfg_ui_backend.cddl";
            supportFiles = [
              "${t.logosViewModule}/share/logos-view-module/contracts/lcn_ui_model.cddl"
            ];
            configurationFile = "${configSample}/contracts/sample_cfg_config.cddl";
            conformConfiguration = { status_label = "configured"; rows = 2; };
            qmlDir = "${configSample}/qml";
            appMeta = {
              display_name = "Configured Sample UI App";
              main_qml = "Main.qml";
            };
            devSign = true;
            runConform = true;
          };
          # [G1280, B2-C1, B2-C5] Minimal Qt6-free multi-module app `.lgx` (`sample_ui_backend` + `sample_app_view`).
          sampleAppLgx = t.mkLogosAppLgxPackage {
            packageName = "sample-app";
            version = "0.1.0";
            src = ./tests/ui-lgx-v2-sample;
            moduleName = "sample_ui_backend";
            contractFile = ./tests/ui-lgx-v2-sample/contracts/sample_ui_backend.cddl;
            supportFiles = [
              "${t.logosViewModule}/share/logos-view-module/contracts/lcn_ui_model.cddl"
            ];
            viewModuleName = "sample_app_view";
            qmlDir = ./tests/app-lgx-v2-sample/qml;
            iconsDir = ./tests/app-lgx-v2-sample/icons;
            entry = "Main.qml";
            title = "Sample App";
            icon = "app-icon.png";
            devSign = true;
            runConform = true;
          };
          # [G1280, G1284] Configured backend + backendRequires (`provider_requirement` with `cardinality`).
          sampleCfgAppLgx = t.mkLogosAppLgxPackage {
            packageName = "sample-cfg-app";
            version = "0.1.0";
            src = configSample;
            moduleName = "sample_cfg_ui_backend";
            contractFile = "${configSample}/contracts/sample_cfg_ui_backend.cddl";
            supportFiles = [
              "${t.logosViewModule}/share/logos-view-module/contracts/lcn_ui_model.cddl"
            ];
            configurationFile = "${configSample}/contracts/sample_cfg_config.cddl";
            conformConfiguration = { status_label = "configured"; rows = 2; };
            # Synthetic test-only 32-byte schema root to exercise PM §4 backend `requires` injection.
            backendRequires = [
              {
                schemaRootHex = "1111111111111111111111111111111111111111111111111111111111111111";
                cardinality = "single";
              }
            ];
            viewModuleName = "sample_cfg_app_view";
            qmlDir = ./tests/app-lgx-v2-sample/qml;
            iconsDir = ./tests/app-lgx-v2-sample/icons;
            entry = "Main.qml";
            title = "Configured Sample App";
            icon = "app-icon.png";
            devSign = true;
            runConform = true;
          };
          # [G1280, B2-C1] 4-platform standalone backend-less view `.lgx` (omits backend.lcnbd & backend.schema.cbor).
          sampleStandaloneViewLgx = t.mkLogosAppLgxPackage {
            packageName = "sample-standalone-view";
            version = "0.1.0";
            viewModuleName = "sample_standalone_view";
            qmlDir = ./tests/app-lgx-v2-sample/qml;
            iconsDir = ./tests/app-lgx-v2-sample/icons;
            entry = "Main.qml";
            title = "Standalone View";
            icon = "app-icon.png";
            viewPlatforms = [
              "linux-x86_64"
              "linux-aarch64"
              "darwin-arm64"
              "windows-x86_64"
            ];
            devSign = true;
          };
        in
        {
          # The configured package carries its declaration, the package records it, and lcn-conform's init
          # with the configured value passes.
          ui-lgx-v2-config-sample = t.lcnPkgs.runCommand "ui-lgx-v2-config-sample-check" {
            nativeBuildInputs = [ t.lcnPkgs.python3 ];
          } ''
            set -euo pipefail
            mkdir -p $out
            decl="${sampleCfgUiLgx}/share/logos-core/configuration-declaration.cbor"
            test -s "$decl"
            python3 ${./tests/ui-lgx-cbor-check.py} declaration "$decl" \
              "${configSample}/contracts/sample_cfg_config.cddl" sample_cfg.config | tee $out/report.txt
            python3 ${./tests/ui-lgx-cbor-check.py} app-meta "${sampleCfgUiLgx.basecampAppCbor}/basecamp-app.cbor" \
              sample_cfg_ui_backend sample-cfg-ui-app | tee -a $out/report.txt
            test "$(cat ${sampleCfgUiLgx.generated}/configuration.root)" = sample_cfg.config
            vdir="$(find "${sampleCfgUiLgx}/staged/variants" -mindepth 1 -maxdepth 1 -type d | head -n 1)"
            cmp "$vdir/config/schema.cddl" "${configSample}/contracts/sample_cfg_config.cddl"
            grep -q 'package: sample-cfg-ui-app 0.1.0' "${sampleCfgUiLgx}/verify-report.txt"
            grep -q '^\[PASS\] init' "${sampleCfgUiLgx}/conform-report.txt"
            ! grep -q '^\[FAIL\]' "${sampleCfgUiLgx}/conform-report.txt"
            {
              cat "${sampleCfgUiLgx}/verify-report.txt"
              echo "---"
              cat "${sampleCfgUiLgx}/conform-report.txt"
              echo "PASSED ui-lgx-v2-config-sample"
            } | tee -a "$out/report.txt"
          '';

          # Control: a value the schema refuses fails lcn-conform's init (a wrong type; a required member
          # missing). The configured value, in the same harness, passes.
          ui-lgx-v2-config-mismatch = t.lcnPkgs.runCommand "ui-lgx-v2-config-mismatch-check" {
            nativeBuildInputs = [ t.lcnPkgs.python3 ];
          } ''
            # stdenv runs this with errexit; lcn-conform exits non-zero on a failed row, which is the point here.
            set +e -uo pipefail
            mkdir -p $out
            lib="${sampleCfgUiLgx.backendModule}/lib/libsample_cfg_ui_backend${t.lcnPkgs.stdenv.hostPlatform.extensions.sharedLibrary}"
            run() {
              printf '%s' "$2" > v.json
              python3 ${./nix/det_cbor.py} v.json v.cbor || return 2
              cfg=$(${sampleCfgUiLgx.configTool}/bin/logos-ui-config-tool input v.cbor 1) || return 2
              ${t.lcnConform}/bin/lcn-conform check "$lib" --module:sample_cfg_ui_backend \
                --desc:${sampleCfgUiLgx.generated}/sample_cfg_ui_backend.lcnbd --config:$cfg > "$1.txt" 2>&1
              echo "lcn-conform exit $? for $1" >> "$1.txt"
              cat "$1.txt" >> $out/report.txt
            }
            run good '{"status_label":"configured","rows":2}'
            grep -q '^\[PASS\] init' good.txt || { echo "the configured value did not pass init"; exit 1; }
            for bad in wrong-type:'{"status_label":7}' missing-required:'{"rows":2}'; do
              name=''${bad%%:*}
              run "$name" "''${bad#*:}"
              if grep -q '^\[PASS\] init' "$name.txt" || ! grep -q '^\[FAIL\]' "$name.txt"; then
                echo "control $name: lcn-conform did not fail init"; cat "$name.txt"; exit 1
              fi
              echo "control $name: init FAILED, as it should" | tee -a $out/report.txt
            done
            echo "PASSED ui-lgx-v2-config-mismatch" | tee -a $out/report.txt
          '';

          # [Basecamp per-app plan §2.2] A package names no backend but its own module, and no app but itself:
          # either, set otherwise in appMeta, stops the evaluation.
          ui-lgx-app-meta-pairing =
            let
              refused = appMeta: !(builtins.tryEval (t.mkLogosUiLgxPackage {
                packageName = "pairing-probe";
                src = ./tests/ui-lgx-v2-sample;
                moduleName = "sample_ui_backend";
                contractFile = ./tests/ui-lgx-v2-sample/contracts/sample_ui_backend.cddl;
                qmlDir = ./tests/ui-lgx-v2-sample/qml;
                inherit appMeta;
              }).drvPath).success;
            in
            assert refused { backend_module = "another_module"; };
            assert refused { app_id = "another-app"; };
            assert !(refused { backend_module = "sample_ui_backend"; app_id = "pairing-probe"; });
            t.lcnPkgs.runCommand "ui-lgx-app-meta-pairing-check" { } ''
              mkdir -p $out
              echo "PASSED ui-lgx-app-meta-pairing: another backend_module or app_id is refused" | tee $out/report.txt
            '';

          # [Basecamp per-app plan §2.5] logosd's native-code rule at build time, on files made here.
          ui-resource-native-refusal = t.lcnPkgs.runCommand "ui-resource-native-refusal-check" {
            nativeBuildInputs = [ t.lcnPkgs.python3 ];
          } ''
            set +e -uo pipefail
            mkdir -p $out
            case_of() { rm -rf c; mkdir c; printf "$2" > "c/$1"; python3 ${./nix/ui_resource_check.py} c 2>>$out/report.txt; }
            fail=0
            for spec in 'libx.so|text' 'libx.so.1.2|text' 'x.dylib|text' 'x.dll|text' 'Plugin.bundle|text' \
                        'LIBX.SO|text' 'elf.qml|\177ELF..' 'macho.png|\317\372\355\376' \
                        'fat.js|\312\376\272\276' 'pe.svg|MZ..' 'mz.txt|MZ' \
                        'qmldir|module Foo\nplugin foo\n' 'qmldir|  optional plugin foo\n' \
                        'QMLDIR|plugin foo\n' 'Qmldir|plugin foo\n' 'QmlDir|optional plugin foo\n' \
                        'qmldir.|plugin foo\n' 'qmldir |plugin foo\n' 'QMLDIR. |plugin foo\n'; do
              case_of "''${spec%%|*}" "''${spec#*|}"
              if [ $? -ne 1 ]; then echo "NOT REFUSED: ''${spec%%|*}" | tee -a $out/report.txt; fail=1; fi
            done
            for spec in 'Main.qml|import QtQuick\n' 'app.bundle.js|var a = 1\n' 'libx.so.js|text' 'x.so.1.|text' \
                        'icon.png|\211PNG\r\n' 'qmldir|module Foo\nMain 1.0 Main.qml\n' 'plugin.qml|Item {}\n' \
                        'qmldir.txt|plugin foo\n' 'myqmldir|plugin foo\n' 'qmldir2|plugin foo\n' 'qml_dir|plugin foo\n'; do
              case_of "''${spec%%|*}" "''${spec#*|}"
              if [ $? -ne 0 ]; then echo "WRONGLY REFUSED: ''${spec%%|*}" | tee -a $out/report.txt; fail=1; fi
            done
            # A folder named qmldir is not a qmldir.
            rm -rf c; mkdir -p c/qmldir; printf 'plugin foo\n' > c/qmldir/notes.txt
            python3 ${./nix/ui_resource_check.py} c 2>>$out/report.txt
            if [ $? -ne 0 ]; then echo "WRONGLY REFUSED: a folder named qmldir" | tee -a $out/report.txt; fail=1; fi
            [ $fail -eq 0 ] || exit 1
            echo "PASSED ui-resource-native-refusal (19 refused, 12 accepted)" | tee -a $out/report.txt
          '';

          ui-lgx-v2-sample = t.lcnPkgs.runCommand "ui-lgx-v2-sample-check" {
            nativeBuildInputs = [ t.lcnPkgs.python3 ];
          } ''
            set -euo pipefail
            mkdir -p $out
            python3 ${./tests/ui-lgx-cbor-check.py} app-meta "${sampleUiLgx.basecampAppCbor}/basecamp-app.cbor" \
              sample_ui_backend sample-ui-app
            test -s "${sampleUiLgx}/sample-ui-app-0.1.0.lgx"
            test -s "${sampleUiLgx}/verify-report.txt"
            test -s "${sampleUiLgx}/conform-report.txt"
            test -s "${sampleUiLgx}/qmltypes/sample_ui_backend.qmltypes"
            test -s "${sampleUiLgx}/qmltypes/qmldir"
            grep -q 'package: sample-ui-app 0.1.0' "${sampleUiLgx}/verify-report.txt"
            grep -q 'module: sample_ui_backend' "${sampleUiLgx}/verify-report.txt"
            grep -q 'name: "SampleUiBackendReplica"' "${sampleUiLgx}/qmltypes/sample_ui_backend.qmltypes"
            grep -q 'name: "statusLabel"' "${sampleUiLgx}/qmltypes/sample_ui_backend.qmltypes"
            grep -q 'name: "SampleUiBackendEntriesListModel"' "${sampleUiLgx}/qmltypes/sample_ui_backend.qmltypes"
            # Verify staged variant contains all 4 BC-C4 artifact categories
            vdir="$(find "${sampleUiLgx}/staged/variants" -mindepth 1 -maxdepth 1 -type d | head -n 1)"
            test -f "$vdir/contracts/sample_ui_backend.cddl"
            test -f "$vdir/data/sample_ui_backend.lcnbd"
            test -f "$vdir/data/basecamp-app.cbor"
            test -f "$vdir/resources/Main.qml"
            test -f "$vdir/resources/app-icon.svg"
            {
              cat "${sampleUiLgx}/verify-report.txt"
              echo "---"
              cat "${sampleUiLgx}/conform-report.txt"
              echo "PASSED ui-lgx-v2-sample"
            } | tee "$out/report.txt"
          '';

          # [G1280, B2-C1, B2-C5] Self-contained multi-module app `.lgx` verification:
          # verifies signed `.lgx` (`lcn-pkg verify`), `lcn-conform`, untouched format-1 stub digest,
          # mandatory `<view>/backend.lcnbd` + `<view>/backend.schema.cbor`, `logos-qml-check --view-dir`,
          # and PM §4 `manifest.cbor` invariants.
          app-lgx-v2-sample = t.lcnPkgs.runCommand "app-lgx-v2-sample-check" {
            nativeBuildInputs = [
              t.lcnViewKit
              t.lcnViewStub
              t.lcnPkgs.b3sum
              t.lcnPkgs.python3
            ];
          } ''
            set -euo pipefail
            mkdir -p $out
            test -s "${sampleAppLgx}/sample-app-0.1.0.lgx"
            test -s "${sampleAppLgx}/verify-report.txt"
            test -s "${sampleAppLgx}/conform-report.txt"
            grep -q 'package: sample-app 0.1.0' "${sampleAppLgx}/verify-report.txt"
            grep -q 'module: sample_ui_backend' "${sampleAppLgx}/verify-report.txt"
            grep -q 'module: sample_app_view' "${sampleAppLgx}/verify-report.txt"
            ! grep -q '^\[FAIL\]' "${sampleAppLgx}/conform-report.txt"

            vdir="$(find "${sampleAppLgx}/staged/variants" -mindepth 1 -maxdepth 1 -type d | head -n 1)"
            vid="$(basename "$vdir")"
            case "$vid" in
              linux-x86_64) stubPlat="linux-x86_64"; ext="so" ;;
              linux-aarch64) stubPlat="linux-aarch64"; ext="so" ;;
              darwin-aarch64) stubPlat="darwin-arm64"; ext="dylib" ;;
              *) echo "unexpected variant id: $vid" >&2; exit 1 ;;
            esac

            # Verify untouched format-1 stub digest [STUB-FORMAT.md §6.1].
            want="$(lcn-viewstub digest --format 1 --platform "$stubPlat" sample_app_view)"
            got="$(b3sum --no-names "$vdir/lib/libsample_app_view.view.$ext")"
            [ "$want" = "$got" ] || { echo "stub digest mismatch: $got != $want" >&2; exit 1; }

            # Verify mandatory B2-C1 backend descriptor & schema response inside `<app>_view/`.
            cmp "$vdir/sample_app_view/backend.lcnbd" "${sampleAppLgx.generated}/sample_ui_backend.lcnbd"
            cmp "$vdir/sample_app_view/backend.schema.cbor" "${sampleAppLgx.generated}/sample_ui_backend.schema.cbor"
            test -f "$vdir/sample_app_view/Main.qml"
            test -f "$vdir/sample_app_view/app-icon.png"
            test -f "$vdir/sample_app_view/view.cbor"

            # Verify `backend.schema.cbor` carries `supporting_schemas` (lcn_ui_model.cddl).
            python3 -I - "$vdir/sample_app_view/backend.schema.cbor" <<'PY'
            import sys
            sys.path.insert(0, "${./nix}")
            import app_lgx_helpers as h
            with open(sys.argv[1], "rb") as f:
                sr = h.decode_one(f.read(), "backend.schema.cbor")
            assert len(sr["supporting_schemas"]) == 1, f"expected 1 supporting schema, got {len(sr['supporting_schemas'])}"
            assert sr["supporting_schemas"][0]["namespace"] == "lcn_ui", sr["supporting_schemas"][0]["namespace"]
            print("backend.schema.cbor OK: 1 supporting_schema (lcn_ui)")
            PY

            # Verify staged view dir passes `logos-qml-check --view-dir`.
            logos-qml-check --view-dir "$vdir/sample_app_view"

            {
              cat "${sampleAppLgx}/verify-report.txt"
              echo "---"
              cat "${sampleAppLgx}/conform-report.txt"
              echo "stub digest ($stubPlat): $got"
              echo "PASSED app-lgx-v2-sample"
            } | tee "$out/report.txt"
          '';

          # [G1213, G1280] Verify zero Qt6 closure references in `mkLogosAppLgxPackage` output and tools.
          app-lgx-v2-no-qt = t.lcnPkgs.runCommand "app-lgx-v2-no-qt-check" {
            exportReferencesGraph = [
              "app-refs"
              sampleAppLgx
              "viewkit-refs"
              t.lcnViewKit
              "viewstub-refs"
              t.lcnViewStub
            ];
          } ''
            set -euo pipefail
            for g in app-refs viewkit-refs viewstub-refs; do
              if grep -E 'qtbase|qtdeclarative|qtwayland|qtsvg' "$g"; then
                echo "FAIL: $g pulls Qt6 (violates G1213 / G1280)" >&2
                exit 1
              fi
            done
            echo "PASSED app-lgx-v2-no-qt: zero Qt6 references in sampleAppLgx, lcnViewKit, lcnViewStub" | tee "$out"
          '';

          # [G1280, B2-C1] 4-platform standalone backend-less view `.lgx` check.
          app-lgx-v2-standalone-view = t.lcnPkgs.runCommand "app-lgx-v2-standalone-view-check" {
            nativeBuildInputs = [
              t.lcnViewStub
              t.lcnPkgs.b3sum
            ];
          } ''
            set -euo pipefail
            mkdir -p $out
            test -s "${sampleStandaloneViewLgx}/sample-standalone-view-0.1.0.lgx"
            for spec in linux-x86_64:linux-x86_64:so linux-aarch64:linux-aarch64:so darwin-arm64:darwin-aarch64:dylib windows-x86_64:windows-x86_64:dll; do
              IFS=: read -r stubPlat vid ext <<< "$spec"
              want="$(lcn-viewstub digest --format 1 --platform "$stubPlat" sample_standalone_view)"
              got="$(b3sum --no-names "${sampleStandaloneViewLgx}/staged/variants/$vid/lib/libsample_standalone_view.view.$ext")"
              [ "$want" = "$got" ] || { echo "stub mismatch for $stubPlat: $got != $want" >&2; exit 1; }
              test ! -e "${sampleStandaloneViewLgx}/staged/variants/$vid/sample_standalone_view/backend.lcnbd"
              test ! -e "${sampleStandaloneViewLgx}/staged/variants/$vid/sample_standalone_view/backend.schema.cbor"
            done
            grep -q 'package: sample-standalone-view 0.1.0' "${sampleStandaloneViewLgx}/verify-report.txt"
            echo "PASSED app-lgx-v2-standalone-view (4 platforms verified)" | tee "$out/report.txt"
          '';

          # [G1280, G1284] Verify configured backend + `backendRequires` injection + `lcn-pkg verify`.
          app-lgx-v2-config-requires = t.lcnPkgs.runCommand "app-lgx-v2-config-requires-check" {
            nativeBuildInputs = [ t.lcnPkgs.python3 ];
          } ''
            set -euo pipefail
            mkdir -p $out
            test -s "${sampleCfgAppLgx}/sample-cfg-app-0.1.0.lgx"
            test -s "${sampleCfgAppLgx}/share/logos-core/configuration-declaration.cbor"
            grep -q 'package: sample-cfg-app 0.1.0' "${sampleCfgAppLgx}/verify-report.txt"
            grep -q 'module: sample_cfg_ui_backend' "${sampleCfgAppLgx}/verify-report.txt"
            grep -q 'module: sample_cfg_app_view' "${sampleCfgAppLgx}/verify-report.txt"
            grep -q '^\[PASS\] init' "${sampleCfgAppLgx}/conform-report.txt"
            ! grep -q '^\[FAIL\]' "${sampleCfgAppLgx}/conform-report.txt"
            python3 -I - "${sampleCfgAppLgx}/staged/manifest.cbor" <<'PY'
            import sys
            sys.path.insert(0, "${./nix}")
            import app_lgx_helpers as h
            with open(sys.argv[1], "rb") as f:
                m = h.decode_one(f.read(), "manifest.cbor")
            mods = {x["module"]: x for x in m["modules"]}
            breqs = mods["sample_cfg_ui_backend"].get("requires", [])
            assert len(breqs) == 1, f"expected 1 backend requires, got {len(breqs)}"
            assert breqs[0]["cardinality"] == "single"
            assert breqs[0]["contract"]["schema_root"] == bytes([0x11] * 32)
            print("backend requires OK: cardinality=single, schema_root=11..11")
            PY
            echo "PASSED app-lgx-v2-config-requires" | tee "$out/report.txt"
          '';
        }
      ));

      # Development shell for working on the builder itself
      devShells = forAllSystems ({ pkgs, system, ... }:
        let
          logosSdk = logos-cpp-sdk.packages.${system}.default;
          logosModule = logos-module.packages.${system}.default;
          uiLib = logos-plugin-qt.rawLib or logos-plugin-qt.lib;
          backendShell = uiLib.devShellInputs pkgs { inherit logosModule; };
        in {
          default = pkgs.mkShell {
            nativeBuildInputs = backendShell.nativeBuildInputs ++ [
              logosSdk
              pkgs.yq  # For YAML parsing in scripts
            ];
            buildInputs = backendShell.buildInputs;
            shellHook = ''
              ${backendShell.shellHook}
              export LOGOS_CPP_SDK_ROOT="${logosSdk}"
              # The backend stopped exporting this when the templates left it.
              # Text files with no platform dimension, so plain `${system}`
              # here is fine — this flake's `systems` list is native-only.
              export LOGOS_VIEW_TEMPLATE_DIR="${logos-view-module.packages.${system}.logos-view-templates}"
              echo "Logos Module Builder development environment"
            '';
          };
        }
      );
    };
}
