import QtQuick

Item {
    property var backend: logos.module("sample_cfg_ui_backend")
    property var entriesModel: logos.model("sample_cfg_ui_backend", "entries", true)
    property string statusText: backend ? String(backend.statusLabel) : ""
}
