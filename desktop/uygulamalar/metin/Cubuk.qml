import QtQuick
import QtQuick.Controls.Basic as C
import Angora

// Temaya uyan ince kaydırma çubuğu (macOS gibi: üzerine gelince kalınlaşır). Kullanım:
// C.ScrollBar.vertical: Cubuk { renk: r }   (yatay için orientation: Qt.Horizontal)
C.ScrollBar {
    id: s
    required property Renkler renk
    readonly property bool yatay: orientation === Qt.Horizontal
    policy: size < 1 ? C.ScrollBar.AsNeeded : C.ScrollBar.AlwaysOff
    minimumSize: 0.04
    padding: 2
    implicitWidth: yatay ? 100 : (hovered || pressed ? 12 : 9)
    implicitHeight: yatay ? (hovered || pressed ? 12 : 9) : 100
    Behavior on implicitWidth { NumberAnimation { duration: Tema.sure(120) } }
    Behavior on implicitHeight { NumberAnimation { duration: Tema.sure(120) } }
    contentItem: Rectangle {
        implicitWidth: 5; implicitHeight: 5
        radius: Math.min(width, height) / 2
        color: s.pressed || s.hovered ? s.renk.cubukUzerinde : s.renk.cubuk
        opacity: s.policy === C.ScrollBar.AlwaysOn || s.active || s.hovered || Tema.yuksekKarsitlik ? 1 : 0.0
        Behavior on opacity { NumberAnimation { duration: Tema.sure(220) } }
    }
    background: Rectangle {
        color: s.hovered || s.pressed ? Tema.saydam(Tema.metin, 0.06) : "transparent"
        radius: 6
    }
}
