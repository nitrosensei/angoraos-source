import QtQuick
import Angora

// Yeşil artı + "telefon ekle" gibi bağlantı
Item {
    id: e
    property string yazi
    signal tiklandi
    implicitWidth: sira.implicitWidth; implicitHeight: sira.implicitHeight
    width: implicitWidth; height: implicitHeight
    Row {
        id: sira
        spacing: 8
        Rectangle {
            width: 20; height: 20; radius: 10; color: Tema.yesil
            Rectangle { anchors.centerIn: parent; width: 9; height: 2; radius: 1; color: "white" }
            Rectangle { anchors.centerIn: parent; width: 2; height: 9; radius: 1; color: "white" }
        }
        Text { text: e.yazi; color: fa.containsMouse ? Tema.vurgu : Tema.metin2; font.family: Tema.yazi; font.pixelSize: 12; anchors.verticalCenter: parent.verticalCenter }
    }
    MouseArea { id: fa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: e.tiklandi() }
}
