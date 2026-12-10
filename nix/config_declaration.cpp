// nix/config_declaration.cpp — a UI backend's configuration, as `mkLogosUiLgxPackage` packs and checks it.
//
// After intents_module's `tools/config_declaration.cpp` (G985), for any module: the build compiles it with
// `-include <module>.hpp` and `-DLOGOS_CONFIGURATION_ROOTS=<the header's desc_<module>::configuration_roots>`,
// so every root comes from what `lcn-common describe` computed for the schema file, never typed by hand.
//
//   declaration CONFIG.cddl ROOT OUT.cbor
//       `logos.module_configuration.configuration_declaration` (CONFIG §2): the schema document, its root rule
//       and the schema commitment. `lcn-pkg pack --config-decl` takes it.
//   input VALUE.cbor REVISION
//       prints, as hex, the `configuration_input` (CONFIG §6) the Runtime hands to `init` for the value
//       VALUE.cbor (deterministic CBOR), for `lcn-conform check --config:`.

#include "logos_types.h"

#include <logos/sdk/cbor.hpp>

#include <cstdint>
#include <fstream>
#include <iostream>
#include <iterator>
#include <string>
#include <vector>

#ifndef LOGOS_CONFIGURATION_ROOTS
#error "build with -DLOGOS_CONFIGURATION_ROOTS=<the module header's configuration_roots>"
#endif

namespace {

namespace cbor = logos::sdk::cbor;

bool read_file(const char* path, std::string& out) {
    std::ifstream in(path, std::ios::binary);
    if (!in) return false;
    out.assign(std::istreambuf_iterator<char>(in), std::istreambuf_iterator<char>());
    return true;
}

cbor::Value commitment() {
    const auto& roots = LOGOS_CONFIGURATION_ROOTS;
    std::vector<cbor::Entry> c;
    c.push_back({cbor::Value::text("commitment_model"), cbor::Value::text(LOGOS_SCHEMA_COMMITMENT_COMMITMENT_MODEL_LITERAL)});
    c.push_back({cbor::Value::text("hash_profile"), cbor::Value::text(LOGOS_SCHEMA_COMMITMENT_HASH_PROFILE_LITERAL)});
    c.push_back({cbor::Value::text("hash_suite"), cbor::Value::text(LOGOS_SCHEMA_COMMITMENT_HASH_SUITE_LITERAL)});
    c.push_back({cbor::Value::text("schema_root"), cbor::Value::bytes(roots.schema_root)});
    c.push_back({cbor::Value::text("schema_subtree_root"), cbor::Value::bytes(roots.subtree_root)});
    return cbor::Value::map(std::move(c));
}

int usage() {
    std::cerr << "usage: config_declaration declaration CONFIG.cddl ROOT OUT.cbor\n"
                 "       config_declaration input VALUE.cbor REVISION\n";
    return 2;
}

}  // namespace

int main(int argc, char** argv) {
    if (argc < 2) return usage();
    const std::string mode = argv[1];
    if (mode == "declaration" && argc == 5) {
        std::string document;
        if (!read_file(argv[2], document)) {
            std::cerr << "cannot read " << argv[2] << "\n";
            return 1;
        }
        std::vector<cbor::Entry> binding;
        binding.push_back({cbor::Value::text("document"), cbor::Value::text(document)});
        binding.push_back({cbor::Value::text("root"), cbor::Value::text(argv[3])});
        binding.push_back({cbor::Value::text("schema_commitment"), commitment()});
        std::vector<cbor::Entry> declaration;
        declaration.push_back({cbor::Value::text("schema"), cbor::Value::map(std::move(binding))});
        const std::vector<std::uint8_t> bytes = cbor::encode(cbor::Value::map(std::move(declaration)));
        std::ofstream out(argv[4], std::ios::binary);
        out.write(reinterpret_cast<const char*>(bytes.data()), static_cast<std::streamsize>(bytes.size()));
        return out ? 0 : 1;
    }
    if (mode == "input" && argc == 4) {
        std::string value;
        if (!read_file(argv[2], value) || value.empty()) {
            std::cerr << "cannot read " << argv[2] << "\n";
            return 1;
        }
        const std::uint64_t revision = std::stoull(argv[3]);
        const std::vector<std::uint8_t> value_bytes(value.begin(), value.end());
        std::vector<cbor::Entry> env;
        env.push_back({cbor::Value::text("schema_commitment"), commitment()});
        env.push_back({cbor::Value::text("value"), cbor::Value::bytes(value_bytes)});
        env.push_back({cbor::Value::text("value_revision"), cbor::Value::uint(revision)});
        static constexpr char kHex[] = "0123456789abcdef";
        for (const std::uint8_t b : cbor::encode(cbor::Value::map(std::move(env))))
            std::cout << kHex[b >> 4] << kHex[b & 0x0f];
        std::cout << "\n";
        return std::cout ? 0 : 1;
    }
    return usage();
}
