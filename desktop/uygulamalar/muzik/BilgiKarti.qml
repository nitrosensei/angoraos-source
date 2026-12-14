import QtQuick
import Angora

// Simgeli bilgi kartı (durum açıklamaları, boş durumlar).
Rectangle {
    id: b
    property int simge: 0xF02FD
    property color renk: Tema.vurgu
    property string baslik: ""
    property string metin: ""
    default property alias ekler: ekYer.data
    height: ic.height + 36
    radius: 12
    color: Tema.yuzey
    border.color: Tema.cizgi
    Rectangle { id: sk; x: 18; y: 18; width: 32; height: 32; radius: 8; color: Tema.saydam(b.renk, 0.16)
                Simge { anchors.centerIn: parent; kod: b.simge; boyut: 18; color: b.renk } }
    Column {
        id: ic
        anchors.left: sk.right; anchors.leftMargin: 14; anchors.right: parent.right; anchors.rightMargin: 20
        y: 18; spacing: 4
        Text { width: parent.width; text: b.baslik; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 14; font.weight: Font.DemiBold; wrapMode: Text.WordWrap }
        Text { visible: b.metin !== ""; width: parent.width; text: b.metin; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 13
               wrapMode: Text.WordWrap; lineHeight: 1.15 }
        Row { id: ekYer; spacing: 8; topPadding: children.length ? 8 : 0 }
    }
}
