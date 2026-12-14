import QtQuick
import Angora
import AngoraWidget

// Namaz Vakitleri: sıradaki vakit ve kalan süre öne çıkar; ortada / büyükte günün tüm vakitleri.
WidgetKutu {
    id: w
    readonly property var konum: ayar.konum && ayar.konum.enlem !== undefined ? ayar.konum : null
    readonly property var d: konum ? veri("namaz", { enlem: konum.enlem, boylam: konum.boylam }) : ({})
    readonly property color renk: "#30B0C7"
    vurgu: renk
    yenileme: 30 * 60000

    property date simdi: new Date()
    Timer { interval: 15000; running: w.gorunur; repeat: true; triggeredOnStart: true; onTriggered: w.simdi = new Date() }

    readonly property var sira: [["imsak", "İmsak", 0xF0594], ["gunes", "Güneş", 0xF059C], ["ogle", "Öğle", 0xF0599],
                                 ["ikindi", "İkindi", 0xF0595], ["aksam", "Akşam", 0xF059B], ["yatsi", "Yatsı", 0xF0F64]]
    readonly property bool bugunGuncel: !!d.tarih && d.tarih === Qt.formatDate(simdi, "yyyy-MM-dd")
    // Önbellekteki veri dünküyse "yarın" bugündür
    readonly property var bugun: bugunGuncel ? d.bugun : (d.yarin && d.tarih === Qt.formatDate(new Date(simdi.getTime() - 86400000), "yyyy-MM-dd") ? d.yarin : null)
    function zaman(s, gunEk) {
        var p = (s || "00:00").split(":"), t = new Date(simdi.getFullYear(), simdi.getMonth(), simdi.getDate(), +p[0], +p[1])
        return new Date(t.getTime() + (gunEk || 0) * 86400000)
    }
    readonly property var siradaki: {
        if (!bugun) return null
        for (var i = 0; i < sira.length; i++) {
            var t = zaman(bugun[sira[i][0]])
            if (t > simdi) return { i: i, ad: sira[i][1], saat: bugun[sira[i][0]], t: t }
        }
        var y = bugunGuncel && d.yarin ? d.yarin.imsak : bugun.imsak
        return { i: -1, ad: "İmsak", saat: y, t: zaman(y, 1) }
    }
    readonly property string kalan: {
        if (!siradaki) return ""
        var dk = Math.ceil((siradaki.t - simdi) / 60000)
        if (dk <= 1) return "Şimdi"
        var s = Math.floor(dk / 60), m = dk % 60
        return (s > 0 ? s + " sa " : "") + (m > 0 || s === 0 ? m + " dk" : "") + " sonra"
    }

    Bos {
        visible: !w.siradaki
        simge: 0xF0D45
        yazi: !w.konum ? "Namaz vakitleri için bir konum seçin"
             : w.hataVar("namaz", { enlem: w.konum.enlem, boylam: w.konum.boylam }) ? "Vakitler alınamadı. İnternet bağlantınızı denetleyin." : "Yükleniyor…"
        eylem: w.konum ? "" : "Konum Seç"
        onTik: w.duzenle()
    }

    // ── Sıradaki vakit bloğu ──
    Column {
        id: blok
        visible: !!w.siradaki
        width: w.kucuk ? parent.width : 128
        spacing: 1
        WBaslik { width: parent.width; simge: 0xF0D45; yazi: w.konum ? w.konum.ad : ""; renk: w.renk }
        Item { width: 1; height: w.kucuk ? 10 : 8 }
        WYazi { width: parent.width; text: w.siradaki ? w.siradaki.ad : ""; tur: 2; boyut: 13; kalinlik: Font.DemiBold }
        WYazi { width: parent.width; text: w.siradaki ? w.siradaki.saat : ""; boyut: 38; kalinlik: Font.Light }
        WYazi { width: parent.width; text: w.kalan; boyut: 13; kalinlik: Font.DemiBold; color: w.renk }
    }
    WYazi { visible: w.kucuk && !!w.siradaki; anchors.bottom: parent.bottom; width: parent.width; text: w.d.hicri || ""; tur: 3; boyut: 11 }

    // ── Orta: sağda altı vakit ──
    Grid {
        visible: w.orta && !!w.siradaki
        anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
        width: parent.width - blok.width - 12
        columns: 2; columnSpacing: 6; rowSpacing: 6
        Repeater {
            model: w.orta && w.bugun ? w.sira : []
            delegate: Rectangle {
                required property var modelData
                required property int index
                readonly property bool sec: w.siradaki && w.siradaki.i === index
                width: (parent.width - 6) / 2; height: 36; radius: 9
                color: sec ? w.renk : w.dolgu2
                WYazi { x: 9; y: 4; text: modelData[1]; boyut: 11; kalinlik: Font.DemiBold; color: parent.sec ? "white" : w.metin2 }
                WYazi { x: 9; y: 17; text: w.bugun[modelData[0]]; boyut: 14; kalinlik: Font.DemiBold; color: parent.sec ? "white" : w.metin }
            }
        }
    }

    // ── Büyük: tarih, liste ──
    Column {
        visible: w.buyuk && !!w.siradaki
        y: blok.y + blok.height + 12; width: parent.width
        WYazi { width: parent.width; text: w.simdi.toLocaleDateString(w.tr, "d MMMM yyyy dddd") + (w.d.hicri ? "  ·  " + w.d.hicri : ""); tur: 2; boyut: 12 }
        Item { width: 1; height: 8 }
        Repeater {
            model: w.buyuk && w.bugun ? w.sira : []
            delegate: Item {
                required property var modelData
                required property int index
                readonly property bool sec: w.siradaki && w.siradaki.i === index
                readonly property bool gecti: w.siradaki && (w.siradaki.i === -1 || index < w.siradaki.i)
                width: parent.width; height: 29
                Rectangle { anchors.fill: parent; anchors.leftMargin: -8; anchors.rightMargin: -8; radius: 8; color: parent.sec ? w.renk : "transparent" }
                Rectangle { visible: index > 0 && !parent.sec; width: parent.width; height: 1; color: w.ayrac }
                WSimge { anchors.verticalCenter: parent.verticalCenter; kod: modelData[2]; boyut: 16
                         color: parent.sec ? "white" : w.renk; opacity: parent.gecti ? 0.5 : 1 }
                WYazi { x: 26; anchors.verticalCenter: parent.verticalCenter; text: modelData[1]; boyut: 14; kalinlik: Font.DemiBold
                        color: parent.sec ? "white" : w.metin; opacity: parent.gecti ? 0.5 : 1 }
                WYazi { anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; text: w.bugun[modelData[0]]; boyut: 14; kalinlik: Font.DemiBold
                        color: parent.sec ? "white" : w.metin; opacity: parent.gecti ? 0.5 : 1 }
            }
        }
    }
    WYazi { visible: w.buyuk && !!w.siradaki; anchors.bottom: parent.bottom; width: parent.width
            text: "Diyanet İşleri Başkanlığı hesaplama yöntemi"; tur: 3; boyut: 10 }
}
