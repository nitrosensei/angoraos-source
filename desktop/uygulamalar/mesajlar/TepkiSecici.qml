import QtQuick
import QtQuick.Controls.Basic as C
import Angora

// Tapback: iletiye çift tıklayınca açılan altı tepki. Seçili olan (benim verdiğim) mavi zeminde; yeniden seçmek geri alır.
C.Popup {
    id: t
    property string ileti: ""
    property var benimkiler: []
    readonly property var tepkiler: ["❤️", "👍", "👎", "😂", "‼️", "❓"]
    padding: 6
    width: sira.width + 12; height: 48
    closePolicy: C.Popup.CloseOnEscape | C.Popup.CloseOnPressOutside
    function goster(kimlik, mevcut, gx, gy) {
        ileti = kimlik
        benimkiler = (mevcut || []).filter(function (r) { return r.benim }).map(function (r) { return r.anahtar })
        x = Math.max(8, Math.min(gx - width / 2, parent.width - width - 8))
        y = Math.max(8, gy - height - 14)
        open()
    }
    enter: Transition { NumberAnimation { property: "scale"; from: 0.85; to: 1; duration: 140; easing.type: Easing.OutBack }
                        NumberAnimation { property: "opacity"; from: 0; to: 1; duration: 110 } }
    background: Rectangle { radius: 24; color: Tema.koyu ? "#3A3A3C" : "#FFFFFF"; border.color: Tema.cizgi }
    contentItem: Row {
        id: sira
        spacing: 2
        Repeater {
            model: t.tepkiler
            Rectangle {
                required property string modelData
                readonly property bool benim: t.benimkiler.indexOf(modelData) >= 0
                width: 36; height: 36; radius: 18
                color: benim ? "#0A84FF" : (fa.containsMouse ? Tema.uzerinde : "transparent")
                scale: fa.containsMouse ? 1.15 : 1
                Behavior on scale { NumberAnimation { duration: 90 } }
                Text { anchors.centerIn: parent; text: parent.modelData; font.pixelSize: 19 }
                MouseArea { id: fa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                            onClicked: { Mesajlar.tepki(t.ileti, parent.modelData); t.close() } }
            }
        }
    }
}
