import QtQuick
import Angora

// macOS'taki kırmızı eksi düğmesi
Rectangle {
    id: s
    signal tiklandi
    width: 20; height: 20; radius: 10
    color: fa.pressed ? Qt.darker(Tema.kirmizi, 1.2) : Tema.kirmizi
    Rectangle { anchors.centerIn: parent; width: 9; height: 2; radius: 1; color: "white" }
    MouseArea { id: fa; anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: s.tiklandi() }
}
