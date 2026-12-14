import QtQuick
import Angora
import AngoraWidget

// Döviz ve Altın: TCMB satış kurları + piyasa altın fiyatları; günlük değişim yeşil / kırmızı.
WidgetKutu {
    id: w
    readonly property var d: veri("doviz")
    readonly property var secili: ayar.kurlar && ayar.kurlar.length ? ayar.kurlar : ["USD", "EUR", "gram-altin"]
    readonly property var liste: {
        var m = {}, l = [];
        (d.kurlar || []).forEach(function (k) { m[k.kod] = k })
        secili.forEach(function (s) { if (m[s]) l.push(m[s]) })
        return l
    }
    readonly property int sinir: kucuk || orta ? 3 : 8
    readonly property var gosterilen: liste.slice(0, sinir)
    yenileme: 10 * 60000

    readonly property var kisa: ({ USD: "Dolar", EUR: "Euro", GBP: "Sterlin", CHF: "Frank", JPY: "Yen", SAR: "Riyal",
                                   AUD: "Avus. Doları", CAD: "Kan. Doları", RUB: "Ruble", CNY: "Yuan", AED: "Dirhem", AZN: "Manat",
                                   "gram-altin": "Gram Altın", "ceyrek-altin": "Çeyrek", "yarim-altin": "Yarım Altın",
                                   "tam-altin": "Tam Altın", "cumhuriyet-altini": "Cumhuriyet", ons: "Ons Altın",
                                   "22-ayar-bilezik": "22 Ayar", gumus: "Gümüş" })
    readonly property var bayraklar: ({ USD: "us", EUR: "eu", GBP: "gb", CHF: "ch", JPY: "jp", SAR: "sa", AUD: "au",
                                        CAD: "ca", RUB: "ru", CNY: "cn", AED: "ae", AZN: "az" })
    function logo(k) { return Sistem.widget.simgeDizini + "bayrak/" + (k.tur === "altin" ? (k.kod === "gumus" ? "gumus" : "altin") : bayraklar[k.kod] || "tr") + ".svg" }
    function fiyat(k) {
        var b = k.deger < 1 ? 4 : 2
        return k.birim === "$" ? "$" + sayi(k.deger, b) : sayi(k.deger, b) + " ₺"
    }
    function degRenk(x) { return x === null || x === undefined || Math.abs(x) < 0.005 ? metin2 : x > 0 ? "#30D158" : "#FF453A" }
    function degYazi(x) { return x === null || x === undefined ? "" : (x > 0.005 ? "▲ " : x < -0.005 ? "▼ " : "") + "%" + Math.abs(x).toLocaleString(tr, "f", 2) }
    readonly property string tarihYazi: {
        var t = (d.tarih || "").split(/[.\-\/]/)
        if (t.length !== 3) return ""
        var g = t[0].length === 4 ? new Date(+t[0], +t[1] - 1, +t[2]) : new Date(+t[2], +t[1] - 1, +t[0])
        return isNaN(g.getTime()) ? "" : g.toLocaleDateString(tr, "d MMMM")
    }

    component Logo: Image {
        property var k
        width: 22; height: 15
        source: k ? w.logo(k) : ""
        sourceSize: Qt.size(66, 45)
        smooth: true; mipmap: true
        Rectangle { anchors.fill: parent; color: "transparent"; radius: 2; border.width: 0.5; border.color: w.koyu ? "#40FFFFFF" : "#26000000"
                    visible: !!parent.k && parent.k.tur !== "altin" }
    }

    Bos {
        visible: w.liste.length === 0
        simge: 0xF01B2
        yazi: w.hataVar("doviz") ? "Kurlar alınamadı. İnternet bağlantınızı denetleyin." : (w.d.kurlar ? "Gösterilecek kur seçin" : "Yükleniyor…")
        eylem: w.d.kurlar && !w.hataVar("doviz") ? "Kur Seç" : ""
        onTik: w.duzenle()
    }

    WBaslik {
        id: bas
        visible: w.liste.length > 0
        simge: 0xF01B2; yazi: w.kucuk ? "Döviz" : "Döviz ve Altın"; renk: "#30D158"
        sag: w.kucuk ? "" : w.tarihYazi
    }

    // ── Küçük: üç satır ──
    Column {
        visible: w.kucuk && w.liste.length > 0
        y: bas.height + 8; width: parent.width
        spacing: 6
        Repeater {
            model: w.kucuk ? w.gosterilen : []
            delegate: Item {
                required property var modelData
                width: parent.width; height: 31
                Logo { k: modelData; y: 1; width: 18; height: 12 }
                WYazi { x: 23; y: 0; width: parent.width - x - dy.implicitWidth - 4; text: ({ "gram-altin": "Gram", "cumhuriyet-altini": "Cumhur.", "22-ayar-bilezik": "Bilezik" })[modelData.kod] || w.kisa[modelData.kod] || modelData.ad; tur: 2; boyut: 11; kalinlik: Font.DemiBold }
                WYazi { id: dy; anchors.right: parent.right; y: 1; text: w.degYazi(modelData.degisim); boyut: 10; kalinlik: Font.DemiBold; color: w.degRenk(modelData.degisim) }
                WYazi { y: 13; width: parent.width; text: w.fiyat(modelData); boyut: 16; kalinlik: Font.DemiBold }
            }
        }
    }

    // ── Orta: iki sütun ── / Büyük: tam liste
    Grid {
        visible: !w.kucuk && w.liste.length > 0
        y: bas.height + 8; width: parent.width
        columns: 1
        Repeater {
            model: w.kucuk ? [] : w.gosterilen
            delegate: Item {
                required property var modelData
                required property int index
                width: parent.width
                height: w.orta ? 33 : 35
                Rectangle { visible: index > 0; width: parent.width; height: 1; color: w.ayrac }
                Logo { k: modelData; anchors.verticalCenter: parent.verticalCenter }
                Column {
                    x: 30; anchors.verticalCenter: parent.verticalCenter
                    width: parent.width - x - sag.width - 6
                    WYazi { width: parent.width; text: modelData.ad; boyut: 13; kalinlik: Font.DemiBold }
                    WYazi { width: parent.width; text: modelData.tur === "altin" ? "Serbest piyasa" : modelData.kod + "/TRY · " + modelData.kaynak; tur: 2; boyut: 11 }
                }
                Column {
                    id: sag
                    anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                    WYazi { anchors.right: parent.right; text: w.fiyat(modelData); boyut: 14; kalinlik: Font.DemiBold }
                    WYazi { anchors.right: parent.right; text: w.degYazi(modelData.degisim); boyut: 10; kalinlik: Font.DemiBold
                            color: w.degRenk(modelData.degisim) }
                }
            }
        }
    }
    WYazi {
        visible: w.buyuk && w.liste.length > 0
        anchors.bottom: parent.bottom; width: parent.width
        text: "Döviz: TCMB satış kuru · Altın: serbest piyasa" + (w.tarihYazi ? " · " + w.tarihYazi : "")
        tur: 3; boyut: 10
    }
}
