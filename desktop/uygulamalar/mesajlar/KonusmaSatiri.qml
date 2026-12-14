import QtQuick
import Angora

// Kenar çubuğundaki sohbet satırı (macOS Mesajlar): okunmamış mavi nokta, resim, ad + saat, iki satır ön izleme.
Item {
    id: s
    required property var modelData
    required property int index
    property bool secili: false
    property string zamanYazi: ""
    signal tiklandi
    signal sagTik(real x, real y)
    width: ListView.view ? ListView.view.width : 280
    height: 70

    Rectangle {
        anchors.fill: parent; anchors.leftMargin: 8; anchors.rightMargin: 8
        radius: 9
        color: s.secili ? Tema.vurgu : (fa.containsMouse ? Tema.uzerinde : "transparent")
    }
    // Okunmamış: mavi nokta
    Rectangle {
        visible: s.modelData.okunmamis > 0 && !s.secili
        width: 10; height: 10; radius: 5; color: Tema.vurgu
        x: 13; anchors.verticalCenter: parent.verticalCenter
    }
    Avatar {
        id: av
        x: 28; anchors.verticalCenter: parent.verticalCenter
        boyut: 42
        kaynak: s.modelData.avatar || ""; harf: s.modelData.harf || ""; grup: !!s.modelData.grup
    }
    Column {
        anchors.left: av.right; anchors.leftMargin: 10; anchors.right: parent.right; anchors.rightMargin: 18
        anchors.verticalCenter: parent.verticalCenter
        spacing: 2
        Item {
            width: parent.width; height: ad.implicitHeight
            Text {
                id: ad
                anchors.left: parent.left; anchors.right: sag.left; anchors.rightMargin: 6
                text: s.modelData.ad; elide: Text.ElideRight
                color: s.secili ? "white" : Tema.metin
                font.family: Tema.yazi; font.pixelSize: 13; font.weight: s.modelData.okunmamis > 0 ? Font.Bold : Font.DemiBold
            }
            Row {
                id: sag
                anchors.right: parent.right; anchors.verticalCenter: ad.verticalCenter
                spacing: 4
                Simge { visible: s.modelData.kanal === "sms"; kod: 0xF011C; boyut: 12; anchors.verticalCenter: parent.verticalCenter
                        color: s.secili ? "#DDFFFFFF" : Tema.metin3 }
                Simge { visible: !!s.modelData.sifreli; kod: 0xF0341; boyut: 11; anchors.verticalCenter: parent.verticalCenter
                        color: s.secili ? "#DDFFFFFF" : Tema.metin3 }
                Text { text: s.zamanYazi; color: s.secili ? "#DDFFFFFF" : Tema.metin2; font.family: Tema.yazi; font.pixelSize: 11
                       anchors.verticalCenter: parent.verticalCenter }
            }
        }
        Text {
            width: parent.width
            text: s.modelData.son || ""
            maximumLineCount: 2; wrapMode: Text.Wrap; elide: Text.ElideRight
            color: s.secili ? "#E6FFFFFF" : (s.modelData.davet ? Tema.vurgu : Tema.metin2)
            font.family: Tema.yazi; font.pixelSize: 12; lineHeight: 1.05
        }
    }
    Rectangle {
        visible: !s.secili
        height: 1; color: Tema.cizgi; opacity: 0.7
        anchors.bottom: parent.bottom; anchors.left: av.right; anchors.leftMargin: 10; anchors.right: parent.right; anchors.rightMargin: 16
    }
    MouseArea {
        id: fa
        anchors.fill: parent; hoverEnabled: true
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        onClicked: (m) => { if (m.button === Qt.RightButton) s.sagTik(m.x, m.y); else s.tiklandi() }
    }
}
