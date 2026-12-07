#include "sample_ui_backend.hpp"

#include <logos/view/cbor_list_source.hpp>

#include <memory>

namespace {

using namespace logos::sdk;
using logos::module::SampleUiBackendBase;

class SampleUiBackend final : public SampleUiBackendBase {
public:
    explicit SampleUiBackend(const Services& svc) {
        entries_.bind_services_publisher(svc, "sample_ui.entries_delta_event");
        entries_.reset({::sample_ui::Entry_row{1, "Welcome to Logos Basecamp"}});
    }

    Result<::sample_ui::Get_view_state_response> get_view_state(
        Invocation&, const ::sample_ui::Get_view_state_request&) override {
        ::sample_ui::Get_view_state_response resp;
        resp.status_label = "ready";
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
    logos::view::CborListSource<::sample_ui::Entry_row> entries_;
};

}  // namespace

namespace logos {
namespace module LOGOS_SDK_HIDDEN {

::logos::sdk::Result<std::unique_ptr<SampleUiBackendBase>> create_sample_ui_backend(
    const ::logos::sdk::ModuleInit& init) {
    return std::unique_ptr<SampleUiBackendBase>(std::make_unique<SampleUiBackend>(init.services));
}

}  // namespace module
}  // namespace logos
