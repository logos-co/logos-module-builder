import QtQuick

Item {
    property var backend: logos.module("sample_ui_backend")
    property var entriesModel: logos.model("sample_ui_backend", "entries", true)
    property string statusText: backend ? String(backend.statusLabel) : ""
}
