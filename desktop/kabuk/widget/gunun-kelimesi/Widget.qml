import QtQuick
import Angora
import AngoraWidget
import "kelimeler.js" as Kelimeler

// Günün Kelimesi: her gün Türkçeden bir kelime, türü ve anlamı (çevrimdışı).
WidgetKutu {
    id: w
    property date simdi: new Date()
    Timer { interval: 60000; running: w.gorunur; repeat: true; onTriggered: w.simdi = new Date() }
    readonly property int gun: Math.floor(Date.UTC(simdi.getFullYear(), simdi.getMonth(), simdi.getDate()) / 86400000)
    readonly property var kelime: Kelimeler.kelimeler[(gun * 53 + 7) % Kelimeler.kelimeler.length]
    readonly property color renk: "#BF5AF2"

    WBaslik { id: bas; simge: 0xF14F7; yazi: "Günün Kelimesi"; renk: w.renk; boyut: 12 }
    Column {
        id: ust
        y: bas.height + (w.kucuk ? 8 : 10); width: w.kucuk ? parent.width : parent.width * 0.42
        WYazi { width: parent.width; text: w.kelime.k; boyut: w.kucuk ? 24 : 28; kalinlik: Font.Bold
                fontSizeMode: Text.HorizontalFit; minimumPixelSize: 15 }
        WYazi { width: parent.width; text: w.kelime.t; tur: 2; boyut: 12; font.italic: true }
    }
    WYazi {
        x: w.kucuk ? 0 : ust.width + 14
        y: w.kucuk ? ust.y + ust.height + 6 : bas.height + 10
        width: parent.width - x
        height: parent.height - y
        text: w.kelime.a
        boyut: w.kucuk ? 13 : 15
        wrapMode: Text.Wrap; maximumLineCount: 5; elide: Text.ElideRight
        fontSizeMode: Text.VerticalFit; minimumPixelSize: 11
        lineHeight: 1.1
        font.features: ({})
    }
    Rectangle { visible: !w.kucuk; x: ust.width + 6; y: bas.height + 12; width: 1; height: parent.height - y - 2; color: w.ayrac }
}
