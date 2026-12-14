import QtQuick
import Angora

// Kapaklı tek satır şarkı (sanatçı öne çıkanları, arama sonuçları, sıradaki listesi).
Item {
    id: ss
    property var ana
    property var sarki: ({})
    property string altyazi: sarki.sanatci || ""
    property bool kaldirilir: false
    property bool sureGoster: true
    signal cal
    signal kaldir
    readonly property bool calan: sarki.id === Muzik.calanKimlik
    height: 52
    HoverHandler { id: hov }
    Rectangle { anchors.fill: parent; radius: 8; color: hov.hovered ? Tema.uzerinde : "transparent" }
    Kapak { id: k; x: 6; anchors.verticalCenter: parent.verticalCenter; width: 40; height: 40; yaricap: 5; kaynak: ss.sarki.kapak || ""
            Rectangle { anchors.fill: parent; radius: 5; color: "#80000000"; visible: hov.hovered || ss.calan
                        Simge { anchors.centerIn: parent; kod: ss.calan && Muzik.oynuyor ? (hov.hovered ? 0xF03E4 : 0xF0EA2) : 0xF040A
                                boyut: 20; color: "white" } } }
    Column {
        anchors.left: k.right; anchors.leftMargin: 12; anchors.right: sag.left; anchors.rightMargin: 10
        anchors.verticalCenter: parent.verticalCenter
        Text { width: parent.width; elide: Text.ElideRight; text: ss.sarki.baslik || ""; color: ss.calan ? ss.ana.tint : Tema.metin
               font.family: Tema.yazi; font.pixelSize: 13; font.weight: ss.calan ? Font.DemiBold : Font.Normal }
        Text { width: parent.width; elide: Text.ElideRight; text: ss.altyazi; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 12 }
    }
    Row {
        id: sag
        anchors.right: parent.right; anchors.rightMargin: 8; anchors.verticalCenter: parent.verticalCenter
        spacing: 8
        Text { visible: ss.sureGoster && !(ss.kaldirilir && hov.hovered); text: ss.ana.sureYaz(ss.sarki.sure); color: Tema.metin2
               font.family: Tema.yazi; font.pixelSize: 12; font.features: { "tnum": 1 }; anchors.verticalCenter: parent.verticalCenter }
        Simge { visible: ss.kaldirilir && hov.hovered; kod: 0xF0156; boyut: 16; color: kma.containsMouse ? Tema.metin : Tema.metin2
                anchors.verticalCenter: parent.verticalCenter
                MouseArea { id: kma; anchors.fill: parent; anchors.margins: -6; hoverEnabled: true; onClicked: ss.kaldir() } }
    }
    Rectangle { height: 1; color: Tema.cizgi; opacity: 0.5; anchors.left: k.right; anchors.leftMargin: 12; anchors.right: parent.right; anchors.bottom: parent.bottom }
    MouseArea {
        id: ma; anchors.fill: parent; z: -1; hoverEnabled: true; acceptedButtons: Qt.LeftButton | Qt.RightButton
        onClicked: (m) => { if (m.button === Qt.RightButton) { var q = mapToItem(null, m.x, m.y); ss.ana.sarkiMenusu([ss.sarki.id], q.x, q.y, {}) }
                            else if (m.x < 52) ss.cal() }
        onDoubleClicked: (m) => { if (m.button === Qt.LeftButton) ss.cal() }
    }
}
