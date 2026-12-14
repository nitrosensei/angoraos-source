import QtQuick
import Angora

// Sahne / betik karosu: dokununca çalışır, kısa süre "Çalıştırıldı" diye parlar.
Rectangle {
    id: k
    property string kimlik
    property var d: ({})
    signal menuIstendi(string kimlik, Item oge)
    function tazele() { d = Ev.karo(kimlik) }
    onKimlikChanged: tazele()
    Component.onCompleted: tazele()
    Connections { target: Ev; function onKarolarDegisti(l) { if (l.length === 0 || l.indexOf(k.kimlik) >= 0) k.tazele() } }

    property bool calisti: false
    readonly property bool parlak: calisti || !!d.acik
    Timer { id: sonra; interval: 1600; onTriggered: k.calisti = false }

    implicitWidth: 176; implicitHeight: 56
    radius: 16
    color: parlak ? (Tema.koyu ? "#ECECEF" : "#FFFFFF") : (Tema.koyu ? Qt.rgba(0.20, 0.20, 0.22, 0.72) : Qt.rgba(1, 1, 1, 0.58))
    border.color: parlak ? "transparent" : (Tema.koyu ? "#14FFFFFF" : "#0F000000")
    opacity: d.yanitYok ? 0.6 : 1
    scale: fa.pressed ? 0.965 : 1
    Behavior on scale { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }
    Behavior on color { ColorAnimation { duration: 220 } }

    Rectangle {
        id: daire
        x: 10; anchors.verticalCenter: parent.verticalCenter
        width: 34; height: 34; radius: 17
        color: k.parlak ? "#FFCC00" : (Tema.koyu ? "#26FFFFFF" : "#12000000")
        Behavior on color { ColorAnimation { duration: 220 } }
        Simge { anchors.centerIn: parent; kod: k.calisti ? Ev.ik.tik : (k.d.simge || Ev.ik.sahne); boyut: 19
                color: k.parlak ? "#3D3000" : (Tema.koyu ? "#C7C7CC" : "#8E8E93") }
    }
    Column {
        anchors.left: daire.right; anchors.leftMargin: 10; anchors.right: parent.right; anchors.rightMargin: 10
        anchors.verticalCenter: parent.verticalCenter
        Text { width: parent.width; text: k.d.ad || ""; elide: Text.ElideRight; color: k.parlak ? "#1D1D1F" : Tema.metin
               font.family: Tema.yazi; font.pixelSize: 13; font.weight: Font.DemiBold }
        Text { width: parent.width; visible: text !== ""; elide: Text.ElideRight; color: k.parlak ? "#6E6E73" : Tema.metin2
               font.family: Tema.yazi; font.pixelSize: 11
               text: k.calisti ? "Çalıştırıldı" : (k.d.durumYazi || (k.d.tur === "betik" ? "Betik" : k.d.tur === "dugme" ? "Düğme" : "")) }
    }
    MouseArea {
        id: fa
        anchors.fill: parent
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        cursorShape: Qt.PointingHandCursor
        onClicked: (m) => {
            if (m.button === Qt.RightButton) { k.menuIstendi(k.kimlik, k); return }
            if (k.d.yanitYok) return
            Ev.dokun(k.kimlik); k.calisti = true; sonra.restart()
        }
    }
}
