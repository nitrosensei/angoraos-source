import QtQuick
import Angora

// Kartın üstündeki eylem düğmesi (mesaj, e-posta, kopyala)
Column {
    id: e
    property int simge
    property string yazi
    property bool etkin: true
    signal tiklandi
    spacing: 4
    opacity: etkin ? 1 : 0.4
    Rectangle {
        anchors.horizontalCenter: parent.horizontalCenter
        width: 64; height: 44; radius: 10
        color: fa.pressed ? Tema.cizgi : fa.containsMouse ? Tema.yuzey2 : Tema.yuzey
        border.color: Tema.cizgi
        Simge { anchors.centerIn: parent; kod: e.simge; boyut: 20; color: Tema.vurgu }
        MouseArea { id: fa; anchors.fill: parent; hoverEnabled: true; enabled: e.etkin; cursorShape: Qt.PointingHandCursor; onClicked: e.tiklandi() }
    }
    Text { anchors.horizontalCenter: parent.horizontalCenter; text: e.yazi; color: Tema.vurgu; font.family: Tema.yazi; font.pixelSize: 11 }
}
