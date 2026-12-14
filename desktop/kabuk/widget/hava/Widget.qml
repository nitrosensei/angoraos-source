import QtQuick
import Angora
import AngoraWidget

// Hava Durumu (Apple Hava widget'ı gibi): duruma ve gündüz/geceye göre gökyüzü zemini.
WidgetKutu {
    id: w
    readonly property var konum: ayar.konum && ayar.konum.enlem !== undefined ? ayar.konum : null
    readonly property var h: konum ? veri("hava", { enlem: konum.enlem, boylam: konum.boylam }) : ({})
    readonly property var s: h.simdi || null
    readonly property bool f: ayar.birim === "f"
    function t(c) { return c === undefined || c === null ? "—" : Math.round(f ? c * 9 / 5 + 32 : c) + "°" }
    yenileme: 5 * 60000

    // Gökyüzü renkleri
    readonly property string tur: !s ? "acik" : ["firtina", "dolu"].indexOf(s.simge) >= 0 ? "firtina"
                                 : ["yagmur", "saganak", "cisenti", "karla-karisik"].indexOf(s.simge) >= 0 ? "yagmur"
                                 : s.simge === "kar" ? "kar" : s.simge === "sis" ? "sis" : s.simge === "bulut" ? "bulut" : "acik"
    readonly property var renkler: ({
        acik: s && !s.gunduz ? ["#0B1A3A", "#2B4778"] : ["#2A73D9", "#68B4F2"],
        bulut: s && !s.gunduz ? ["#1D2533", "#3D4A5D"] : ["#56718F", "#93A8BE"],
        yagmur: s && !s.gunduz ? ["#1B222C", "#37414E"] : ["#3D4C5E", "#6B7C8F"],
        firtina: ["#23262F", "#454B59"],
        kar: s && !s.gunduz ? ["#25324A", "#4A5D7A"] : ["#6F8DB0", "#A9BED6"],
        sis: s && !s.gunduz ? ["#2A2F36", "#4C535C"] : ["#7D8B97", "#B2BCC5"] })
    // Veri yokken (konum seçilmemiş / yükleniyor) yerin kendi malzemesi; gökyüzü yalnız gerçek hava için
    zeminGradyan: w.s ? gok : null
    koyuZemin: !!w.s
    property Gradient gok: Gradient {
        GradientStop { position: 0; color: w.renkler[w.tur][0] }
        GradientStop { position: 1; color: w.renkler[w.tur][1] }
    }

    Bos { visible: !w.s; simge: 0xF0595; eylem: w.konum ? "" : "Konum Seç"; onTik: w.duzenle()
          yazi: !w.konum ? "Hava durumu için bir konum seçin"
                : w.hataVar("hava", { enlem: w.konum.enlem, boylam: w.konum.boylam }) ? "Hava durumu alınamadı" : "Yükleniyor…" }

    // ── Üst blok: şehir, sıcaklık, durum ──
    Item {
        id: ust
        visible: !!w.s
        width: w.cokBuyuk ? 300 : parent.width
        height: w.kucuk ? parent.height : 70
        Column {
            spacing: w.kucuk ? 0 : -2
            WYazi { text: w.konum ? w.konum.ad : ""; boyut: w.kucuk ? 15 : 16; kalinlik: Font.DemiBold; width: w.kucuk ? ust.width : ust.width * 0.55 }
            WYazi { text: w.s ? w.t(w.s.sicaklik) : ""; boyut: w.kucuk ? 44 : 42; kalinlik: Font.Light; font.letterSpacing: -1 }
        }
        Column {
            visible: w.kucuk
            anchors.bottom: parent.bottom; width: parent.width; spacing: 1
            HavaSimge { ad: w.s ? w.s.simge : ""; boyut: 22 }
            WYazi { width: parent.width; text: w.s ? w.s.durum : ""; boyut: 13; kalinlik: Font.DemiBold }
            WYazi { width: parent.width; text: w.s ? "Y:" + w.t(w.s.enYuksek) + "  D:" + w.t(w.s.enDusuk) : ""; boyut: 13; kalinlik: Font.Medium }
        }
        Column {
            visible: !w.kucuk
            anchors.right: parent.right; anchors.top: parent.top; spacing: 2
            HavaSimge { anchors.right: parent.right; ad: w.s ? w.s.simge : ""; boyut: 24 }
            WYazi { anchors.right: parent.right; text: w.s ? w.s.durum : ""; boyut: 13; kalinlik: Font.DemiBold }
            WYazi { anchors.right: parent.right; text: w.s ? "Y:" + w.t(w.s.enYuksek) + "  D:" + w.t(w.s.enDusuk) : ""; boyut: 13; kalinlik: Font.Medium }
        }
    }

    // ── Saatlik ──
    Row {
        id: saatlik
        visible: !w.kucuk && !!w.s
        y: ust.height + (w.orta ? 6 : 10)
        width: w.cokBuyuk ? 300 : parent.width
        Repeater {
            model: (w.h.saatlik || []).slice(0, 6)
            delegate: Column {
                required property var modelData
                width: saatlik.width / 6; spacing: 5
                WYazi { anchors.horizontalCenter: parent.horizontalCenter; text: modelData.saat; boyut: 12; kalinlik: Font.DemiBold; tur: 2 }
                HavaSimge { anchors.horizontalCenter: parent.horizontalCenter; ad: modelData.simge; boyut: 22 }
                WYazi { anchors.horizontalCenter: parent.horizontalCenter; text: w.t(modelData.sicaklik); boyut: 14; kalinlik: Font.DemiBold }
            }
        }
    }

    // ── Günlük (büyük): Apple'daki sıcaklık aralığı çubuklarıyla ──
    Rectangle { visible: w.buyuk && !w.cokBuyuk && !!w.s; y: saatlik.y + saatlik.height + 12; width: parent.width; height: 1; color: "#33FFFFFF" }
    Column {
        id: gunluk
        visible: w.buyuk && !!w.s
        x: w.cokBuyuk ? 330 : 0
        y: w.cokBuyuk ? 0 : saatlik.y + saatlik.height + 20
        width: parent.width - x
        spacing: w.cokBuyuk ? 6 : 3
        readonly property var gunler: (w.h.gunluk || []).slice(0, w.cokBuyuk ? 10 : 6)
        readonly property real enAz: Math.min.apply(null, gunler.map(function (g) { return g.enDusuk }))
        readonly property real enCok: Math.max.apply(null, gunler.map(function (g) { return g.enYuksek }))
        Repeater {
            model: gunluk.gunler
            delegate: Item {
                required property var modelData
                width: gunluk.width; height: w.cokBuyuk ? 26 : 25
                WYazi { width: 52; elide: Text.ElideRight; anchors.verticalCenter: parent.verticalCenter; text: modelData.gun; boyut: 14; kalinlik: Font.DemiBold }
                HavaSimge { x: 48; anchors.verticalCenter: parent.verticalCenter; ad: modelData.simge; boyut: 20 }
                WYazi { x: 72; width: 34; anchors.verticalCenter: parent.verticalCenter; visible: modelData.yagis >= 30
                        text: "%" + modelData.yagis; boyut: 11; kalinlik: Font.DemiBold; color: "#8FD8FF" }
                WYazi { x: 106; width: 34; horizontalAlignment: Text.AlignRight; anchors.verticalCenter: parent.verticalCenter
                        text: w.t(modelData.enDusuk); boyut: 14; kalinlik: Font.DemiBold; tur: 2 }
                Rectangle {
                    id: iz
                    x: 148; width: parent.width - x - 44; height: 4; radius: 2; anchors.verticalCenter: parent.verticalCenter
                    color: "#26FFFFFF"
                    readonly property real a: Math.max(1, gunluk.enCok - gunluk.enAz)
                    Rectangle {
                        x: (modelData.enDusuk - gunluk.enAz) / iz.a * iz.width
                        width: Math.max(6, (modelData.enYuksek - modelData.enDusuk) / iz.a * iz.width); height: 4; radius: 2
                        gradient: Gradient { orientation: Gradient.Horizontal
                            GradientStop { position: 0; color: modelData.enDusuk < 5 ? "#7FD3FF" : modelData.enDusuk < 15 ? "#9BE15D" : "#FFD60A" }
                            GradientStop { position: 1; color: modelData.enYuksek < 10 ? "#9BE15D" : modelData.enYuksek < 25 ? "#FFC21A" : "#FF7A1A" } }
                    }
                }
                WYazi { anchors.right: parent.right; width: 36; horizontalAlignment: Text.AlignRight; anchors.verticalCenter: parent.verticalCenter
                        text: w.t(modelData.enYuksek); boyut: 14; kalinlik: Font.DemiBold }
            }
        }
    }
    MouseArea { anchors.fill: parent; z: -1; onClicked: w.ac("https://open-meteo.com/") ; enabled: false }
}
