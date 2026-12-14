import QtQuick
import Angora
import AngoraWidget
import "sozler.js" as Sozler

// Günün Sözü: her gün değişen bir atasözü ya da söz (çevrimdışı, gün boyunca aynı).
WidgetKutu {
    id: w
    property date simdi: new Date()
    Timer { interval: 60000; running: w.gorunur; repeat: true; onTriggered: w.simdi = new Date() }
    readonly property int gun: Math.floor(Date.UTC(simdi.getFullYear(), simdi.getMonth(), simdi.getDate()) / 86400000)
    readonly property var soz: Sozler.sozler[(gun * 37 + 11) % Sozler.sozler.length]

    WSimge { id: tirnak; kod: 0xF0757; boyut: w.kucuk ? 26 : 30; color: "#FF9F0A"; x: -3; y: -4 }
    WYazi {
        anchors.top: tirnak.bottom; anchors.topMargin: w.kucuk ? 0 : 2
        anchors.bottom: kaynak.top; anchors.bottomMargin: 6
        width: parent.width
        text: w.soz.s
        boyut: w.kucuk ? 16 : 20; kalinlik: Font.DemiBold
        wrapMode: Text.Wrap; maximumLineCount: 6; elide: Text.ElideNone
        fontSizeMode: Text.Fit; minimumPixelSize: 11
        verticalAlignment: Text.AlignVCenter
        lineHeight: 1.08
        font.features: ({})
    }
    WYazi { id: kaynak; anchors.bottom: parent.bottom; width: parent.width; text: "— " + w.soz.k; tur: 2; boyut: 12 }
}
