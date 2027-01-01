import QtQuick
import Angora
// İlerleme çubuğu; yazı üstünde
Rectangle {
    id: c
    property real oran: 0
    property color renk: Tema.vurgu
    property string yazi: ""
    implicitHeight: Tema.yz(15); implicitWidth: 100
    radius: 4
    color: Tema.koyu ? "#1AFFFFFF" : "#14000000"
    Rectangle { width: Math.max(c.oran > 0 ? 4 : 0, parent.width * Math.min(1, c.oran)); height: parent.height; radius: 4; color: Qt.alpha(c.renk, Tema.koyu ? 0.6 : 0.45) }
    Yz { anchors.centerIn: parent; boy: 10.5; text: c.yazi; font.features: ({ "tnum": 1 }) }
}
