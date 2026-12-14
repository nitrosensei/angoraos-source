import QtQuick
import QtQuick.Controls.Basic as C
import Angora

C.Popup {
    id: tb
    readonly property real hedefY: parent ? Math.max(12, Math.min(48, (parent.height - height) / 2)) : 40
    parent: C.Overlay.overlay
    modal: true; dim: true
    padding: 0
    x: parent ? (parent.width - width) / 2 : 0
    y: hedefY
    closePolicy: C.Popup.CloseOnEscape
    C.Overlay.modal: Rectangle { color: "#40000000" }
    enter: Transition { NumberAnimation { property: "y"; from: tb.hedefY - 24; to: tb.hedefY; duration: 180; easing.type: Easing.OutCubic }
                        NumberAnimation { property: "opacity"; from: 0; to: 1; duration: 140 } }
    exit: Transition { NumberAnimation { property: "opacity"; from: 1; to: 0; duration: 120 } }
    background: Rectangle { radius: 12; color: Tema.koyu ? "#2C2C2E" : "#FFFFFF"; border.color: Tema.cizgi }
}
