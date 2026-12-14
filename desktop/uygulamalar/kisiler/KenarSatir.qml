import QtQuick
import Angora

// Kenar çubuğu satırı: simge, ad, kişi sayısı; salt okunur defterde küçük kilit.
Item {
    id: s
    property string yazi
    property int simge: 0
    property int sayi: 0
    property bool secili: false
    property bool kilitli: false
    signal tiklandi
    width: parent ? parent.width : 190; height: 28
    Rectangle { anchors.fill: parent; radius: 6; color: s.secili ? Tema.secimSoluk : fa.containsMouse ? Tema.uzerinde : "transparent" }
    Simge { id: si; x: 8; anchors.verticalCenter: parent.verticalCenter; kod: s.simge; boyut: 16; color: Tema.vurgu }
    Text { anchors.left: si.right; anchors.leftMargin: 8; anchors.right: sag.left; anchors.rightMargin: 6; anchors.verticalCenter: parent.verticalCenter
           text: s.yazi; elide: Text.ElideRight; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 13 }
    Row {
        id: sag
        anchors.right: parent.right; anchors.rightMargin: 8; anchors.verticalCenter: parent.verticalCenter; spacing: 4
        Simge { visible: s.kilitli; kod: Tema.i.kilit; boyut: 11; color: Tema.metin3; anchors.verticalCenter: parent.verticalCenter }
        Text { text: s.sayi; color: Tema.metin3; font.family: Tema.yazi; font.pixelSize: 12; anchors.verticalCenter: parent.verticalCenter }
    }
    MouseArea { id: fa; anchors.fill: parent; hoverEnabled: true; onClicked: s.tiklandi() }
}
