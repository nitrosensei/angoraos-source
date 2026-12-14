import QtQuick
import Angora
import AngoraWidget

// Kronometre (Apple Saat uygulamasındaki gibi): büyük süre, solda Tur/Sıfırla, sağda Başlat/Durdur; turlar
// listesinde en hızlı yeşil, en yavaş kırmızı. Durum örneğin ayarında tutulur, panel kapalıyken de sayar:
//   durum = { baslangic: ms (çalışırken), birikmis: ms, turlar: [tur süresi ms, …] (yeniden eskiye) }
WidgetKutu {
    id: w
    dolgu: kucuk ? 14 : 16
    readonly property var d: ayar.durum || ({})
    readonly property bool calisiyor: d.baslangic > 0
    readonly property var turlar: d.turlar || []
    property real simdi: Date.now()
    readonly property real toplam: (d.birikmis || 0) + (calisiyor ? Math.max(0, simdi - d.baslangic) : 0)
    readonly property real turToplam: turlar.reduce(function (a, b) { return a + b }, 0)
    readonly property real buTur: toplam - turToplam
    readonly property bool sifir: !calisiyor && toplam === 0

    Timer { interval: 47; repeat: true; running: w.calisiyor && w.gorunur; triggeredOnStart: true; onTriggered: w.simdi = Date.now() }
    onCalisiyorChanged: simdi = Date.now()

    function yaz(y) { ayarla("durum", y) }
    function basla() { simdi = Date.now(); yaz({ baslangic: Date.now(), birikmis: d.birikmis || 0, turlar: turlar }) }
    function dur() { yaz({ baslangic: 0, birikmis: (d.birikmis || 0) + Math.max(0, Date.now() - d.baslangic), turlar: turlar }) }
    function tur() { simdi = Date.now(); yaz({ baslangic: d.baslangic, birikmis: d.birikmis || 0, turlar: [toplam - turToplam].concat(turlar).slice(0, 99) }) }
    function sifirla() { yaz({ baslangic: 0, birikmis: 0, turlar: [] }) }

    // 01:23,45 — saat geçince 1:02:03
    function yazi(ms) {
        var cs = Math.floor(ms / 10), s = Math.floor(cs / 100), dk = Math.floor(s / 60), sa = Math.floor(dk / 60)
        function iki(n) { return (n < 10 ? "0" : "") + n }
        return sa > 0 ? sa + ":" + iki(dk % 60) + ":" + iki(s % 60) : iki(dk) + ":" + iki(s % 60) + "," + iki(cs % 100)
    }
    readonly property real enHizli: turlar.length > 1 ? Math.min.apply(null, turlar) : -1
    readonly property real enYavas: turlar.length > 1 ? Math.max.apply(null, turlar) : -1

    // Sol: başlık, süre, düğmeler
    Item {
        id: sol
        width: w.kucuk ? parent.width : 160; height: parent.height
        WBaslik { simge: 0xF13AB; yazi: "Kronometre"; renk: "#FF9F0A"; width: parent.width
                  sag: w.kucuk && w.turlar.length ? "Tur " + (w.turlar.length + 1) : "" }
        WYazi {
            id: sure
            y: w.kucuk ? 30 : 34
            width: parent.width
            text: w.yazi(w.toplam)
            boyut: w.kucuk ? (w.toplam >= 3600000 ? 28 : 30) : 38
            kalinlik: Font.Light
            fontSizeMode: Text.HorizontalFit; minimumPixelSize: 20
            elide: Text.ElideNone
        }
        WYazi { visible: w.kucuk && w.turlar.length > 0; anchors.top: sure.bottom; width: parent.width
                text: "Tur  " + w.yazi(w.buTur); tur: 2; boyut: 12 }
        Row {
            anchors.bottom: parent.bottom
            width: parent.width
            spacing: parent.width - 2 * 46
            // Tur / Sıfırla (gri)
            Rectangle {
                width: 46; height: 46; radius: 23
                color: w.dolgu2
                opacity: w.sifir ? 0.45 : 1
                border.width: 1.5; border.color: w.ayrac
                WYazi { anchors.centerIn: parent; text: w.calisiyor || w.sifir ? "Tur" : "Sıfırla"; boyut: w.calisiyor || w.sifir ? 13 : 11
                        kalinlik: Font.Medium; elide: Text.ElideNone }
                MouseArea { anchors.fill: parent; enabled: !w.sifir && !w.onizleme; cursorShape: Qt.PointingHandCursor
                            onClicked: w.calisiyor ? w.tur() : w.sifirla() }
            }
            // Başlat / Durdur
            Rectangle {
                width: 46; height: 46; radius: 23
                color: w.calisiyor ? "#40FF453A" : "#4030D158"
                border.width: 1.5; border.color: w.calisiyor ? "#66FF453A" : "#6630D158"
                WYazi { anchors.centerIn: parent; text: w.calisiyor ? "Durdur" : "Başlat"; boyut: 11; kalinlik: Font.DemiBold
                        color: w.calisiyor ? "#FF6961" : "#30D158"; elide: Text.ElideNone }
                MouseArea { anchors.fill: parent; enabled: !w.onizleme; cursorShape: Qt.PointingHandCursor
                            onClicked: w.calisiyor ? w.dur() : w.basla() }
            }
        }
    }

    // Orta: turlar
    Item {
        visible: !w.kucuk
        anchors.left: sol.right; anchors.leftMargin: 20; anchors.right: parent.right; height: parent.height
        Rectangle { x: -10; width: 1; height: parent.height; color: w.ayrac }
        Column {
            width: parent.width
            visible: !w.sifir
            Repeater {
                model: [{ n: w.turlar.length + 1, t: w.buTur, simdiki: true }].concat(
                           w.turlar.slice(0, 4).map(function (t, i) { return { n: w.turlar.length - i, t: t, simdiki: false } }))
                delegate: Item {
                    required property var modelData
                    required property int index
                    width: parent.width; height: 25
                    readonly property color renk: modelData.simdiki ? w.metin : modelData.t === w.enHizli ? "#30D158"
                                                  : modelData.t === w.enYavas ? "#FF453A" : w.metin
                    WYazi { anchors.verticalCenter: parent.verticalCenter; text: "Tur " + modelData.n; boyut: 13; color: parent.renk }
                    WYazi { anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; text: w.yazi(modelData.t)
                            boyut: 13; color: parent.renk }
                    Rectangle { anchors.bottom: parent.bottom; width: parent.width; height: 1; color: w.ayrac; visible: index < 4 }
                }
            }
        }
        Column {
            visible: w.sifir
            anchors.centerIn: parent
            width: parent.width
            spacing: 4
            WSimge { anchors.horizontalCenter: parent.horizontalCenter; kod: 0xF023D; boyut: 22; opacity: 0.4 }
            WYazi { width: parent.width; horizontalAlignment: Text.AlignHCenter; text: "Turlar burada görünür"; tur: 2; boyut: 12 }
        }
    }
}
