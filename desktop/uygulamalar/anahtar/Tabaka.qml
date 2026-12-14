import QtQuick
import QtQuick.Controls.Basic as C
import Angora

// Pencere içi tabaka (macOS "sheet"): üstten iner, başlık + içerik + alt düğmeler.
C.Popup {
    id: t
    property string baslik
    property string altBaslik
    default property alias icerik: govde.data
    property alias dugmeler: dugmeYer.data
    property alias solDugmeler: solYer.data
    modal: true; dim: true
    width: Math.min(parent ? parent.width - 60 : 520, 520)
    padding: 0
    x: parent ? (parent.width - width) / 2 : 0
    y: 54
    closePolicy: C.Popup.CloseOnEscape
    C.Overlay.modal: Rectangle { color: "#40000000" }
    enter: Transition { NumberAnimation { property: "y"; from: 20; to: 54; duration: 170; easing.type: Easing.OutCubic }
                        NumberAnimation { property: "opacity"; from: 0; to: 1; duration: 140 } }
    exit: Transition { NumberAnimation { property: "opacity"; from: 1; to: 0; duration: 110 } }
    background: Rectangle { radius: 13; color: Tema.koyu ? "#2C2C2E" : "#FFFFFF"; border.color: Tema.cizgi }
    contentItem: Column {
        width: t.width
        Item { width: parent.width; height: 22 }
        Text { x: 24; width: parent.width - 48; text: t.baslik; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 17; font.weight: Font.Bold; wrapMode: Text.WordWrap }
        Text { x: 24; width: parent.width - 48; visible: t.altBaslik !== ""; text: t.altBaslik; topPadding: 4
               color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 12; wrapMode: Text.WordWrap; lineHeight: 1.1 }
        Item { width: parent.width; height: 16 }
        Column { id: govde; x: 24; width: parent.width - 48; spacing: 12 }
        Item { width: parent.width; height: 20 }
        Item {
            width: parent.width; height: 30
            Row { id: solYer; x: 24; spacing: 8; anchors.verticalCenter: parent.verticalCenter }
            Row { id: dugmeYer; anchors.right: parent.right; anchors.rightMargin: 24; spacing: 8; anchors.verticalCenter: parent.verticalCenter }
        }
        Item { width: parent.width; height: 20 }
    }
}
