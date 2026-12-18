import QtQuick
import QtQuick.Controls
import Logos.View 1.0
import Logos.ViewKit

Item {
    id: root
    width: 320
    height: 240

    property bool backendReady: Backend.ready
    property bool isActive: Host.active

    ViewTextField {
        id: statusField
        width: 240
        text: root.backendReady ? String(Backend.statusLabel) : ""
    }
}
