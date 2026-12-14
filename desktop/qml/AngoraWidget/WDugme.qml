import QtQuick
import Angora

// Yuvarlak simge düğmesi (müzik, zamanlayıcı denetimleri).
Rectangle {
    id: d
    property int kod: 0
    property int simgeBoyut: 18
    property color renk: kutu ? kutu.metin : Tema.metin
    property color zemin: "transparent"
    signal tik
    readonly property var kutu: { var p = parent; while (p && p.widgetKutu !== true) p = p.parent; return p }
    width: 32; height: 32; radius: width / 2
    color: fa.pressed ? Qt.darker(zemin.a > 0 ? zemin : "#33808080", 1.25) : (fa.containsMouse && zemin.a === 0 ? "#22808080" : zemin)
    scale: fa.pressed ? 0.92 : 1
    Behavior on scale { NumberAnimation { duration: 90 } }
    Text { anchors.centerIn: parent; text: d.kod ? String.fromCodePoint(d.kod) : ""; font.family: Tema.mdi
           font.pixelSize: d.simgeBoyut; color: d.renk }
    MouseArea { id: fa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: d.tik() }
}
