#include "sample_cfg_ui_backend.hpp"

#include <logos/view/cbor_list_source.hpp>

#include <memory>
#include <string>

namespace {

using namespace logos::sdk;
using logos::module::SampleCfgUiBackendBase;

// The configured sample: its view state comes from the configuration the Runtime hands to `init`.
class SampleCfgUiBackend final : public SampleCfgUiBackendBase {
public:
    SampleCfgUiBackend(const Services& svc, const ::sample_cfg::Config& config)
        : status_label_(config.status_label) {
        entries_.bind_services_publisher(svc, "sample_ui.entries_delta_event");
        std::vector<::sample_ui::Entry_row> rows;
        for (std::uint32_t i = 0; i < config.rows.value_or(1u); ++i)
            rows.push_back(::sample_ui::Entry_row{i + 1u, "Configured row"});
        entries_.reset(std::move(rows));
    }

    Result<::sample_ui::Get_view_state_response> get_view_state(
        Invocation&, const ::sample_ui::Get_view_state_request&) override {
        ::sample_ui::Get_view_state_response resp;
        resp.status_label = status_label_;
        resp.active_items = static_cast<std::uint32_t>(entries_.size());
        return resp;
    }

    Result<::sample_ui::Entries_snapshot_response> entries_snapshot(
        Invocation&, const ::sample_ui::Entries_snapshot_request& req) override {
        const auto snap = entries_.snapshot(req.offset.value_or(0), req.limit.value_or(0));
        ::sample_ui::Entries_snapshot_response resp;
        resp.revision = snap.revision;
        resp.total = snap.total_count;
        resp.rows = snap.rows;
        return resp;
    }

private:
    std::string status_label_;
    logos::view::CborListSource<::sample_ui::Entry_row> entries_;
};

}  // namespace

namespace logos {
namespace module LOGOS_SDK_HIDDEN {

::logos::sdk::Result<std::unique_ptr<SampleCfgUiBackendBase>> create_sample_cfg_ui_backend(
    const ::logos::sdk::ModuleInit& init, const ::sample_cfg::Config& config) {
    return std::unique_ptr<SampleCfgUiBackendBase>(std::make_unique<SampleCfgUiBackend>(init.services, config));
}

}  // namespace module
}  // namespace logos
