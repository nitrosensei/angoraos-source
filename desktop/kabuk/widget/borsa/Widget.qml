import QtQuick
import Angora
import AngoraWidget

// Borsa İstanbul (Apple Borsa widget'ı gibi): sembol, gün içi çizgi (kesikli: önceki kapanış), fiyat ve günlük değişim.
WidgetKutu {
    id: w
    readonly property var semboller: (ayar.semboller && ayar.semboller.length ? ayar.semboller : ["XU100", "THYAO", "ASELS"]).slice(0, 6)
    readonly property var d: veri("borsa", { semboller: semboller })
    readonly property var liste: (d.hisseler || []).slice(0, kucuk ? 1 : orta ? 3 : 6)
    yenileme: 5 * 60000
    readonly property var adlar: ({ XU100: "BIST 100", XU030: "BIST 30", XBANK: "BIST Banka", THYAO: "Türk Hava Yolları",
        ASELS: "Aselsan", GARAN: "Garanti BBVA", AKBNK: "Akbank", ISCTR: "İş Bankası", YKBNK: "Yapı Kredi", BIMAS: "BİM",
        KCHOL: "Koç Holding", SAHOL: "Sabancı Holding", TUPRS: "Tüpraş", EREGL: "Ereğli Demir Çelik", SISE: "Şişecam",
        FROTO: "Ford Otosan", TCELL: "Turkcell", TTKOM: "Türk Telekom", PGSUS: "Pegasus", ASTOR: "Astor Enerji" })
    function ad(p) { return adlar[p.sembol] || p.ad || p.sembol }
    function endeks(p) { return /^X[A-Z0-9]+$/.test(p.sembol || "") }

    function fiyat(p) {
        var x = p.fiyat
        if (x === null || x === undefined) return "—"
        return endeks(p) ? sayi(x, 2) : sayi(x, 2) + (p.para === "TRY" ? " ₺" : " " + (p.para || ""))
    }
    // Hisse logoları yerine Borsa uygulamalarındaki gibi sembol rozeti (endeksler BIST rozeti)
    function rozetRenk(s) { var h = 0; for (var i = 0; i < s.length; i++) h = (h * 31 + s.charCodeAt(i)) % 360; return Qt.hsla(h / 360, 0.55, 0.45, 1) }
    function renk(x) { return x === null || x === undefined ? "#8E8E93" : x >= 0 ? "#30D158" : "#FF453A" }
    function degYazi(x) { return x === null || x === undefined ? "—" : (x >= 0 ? "+" : "−") + "%" + Math.abs(x).toLocaleString(tr, "f", 2) }

    component Rozet: Rectangle {
        property var deger
        width: Math.max(62, ry.implicitWidth + 12); height: 20; radius: 5
        color: w.renk(deger)
        WYazi { id: ry; anchors.centerIn: parent; text: w.degYazi(parent.deger); boyut: 12; kalinlik: Font.DemiBold; color: "white" }
    }
    component Logo: Rectangle {
        property var p
        width: 24; height: 24; radius: 6
        readonly property bool e: !!p && w.endeks(p)
        color: !p ? "transparent" : e ? "#0A3D91" : w.rozetRenk(p.sembol || "")
        WYazi { anchors.centerIn: parent; text: !parent.p ? "" : parent.e ? "BIST" : (parent.p.sembol || "").slice(0, 2)
                boyut: parent.e ? Math.round(parent.width * 0.3) : Math.round(parent.width * 0.42); kalinlik: Font.Bold; color: "white" }
    }

    Bos {
        visible: w.liste.length === 0
        simge: 0xF012A
        yazi: w.hataVar("borsa", { semboller: w.semboller }) ? "Borsa verisi alınamadı. İnternet bağlantınızı denetleyin." : "Yükleniyor…"
    }

    // ── Küçük: tek para, büyük fiyat, çizgi ──
    Item {
        visible: w.kucuk && w.liste.length > 0
        anchors.fill: parent
        readonly property var p: w.liste[0] || ({})
        Logo { id: kl; p: parent.p; width: 28; height: 28 }
        Column {
            x: kl.width + 8; anchors.verticalCenter: kl.verticalCenter; width: parent.width - x
            WYazi { width: parent.width; text: parent.parent.p.sembol || ""; boyut: 14; kalinlik: Font.Bold }
            WYazi { width: parent.width; text: parent.parent.p.sembol ? w.ad(parent.parent.p) : ""; tur: 2; boyut: 11 }
        }
        Cizgi {
            y: kl.height + 8; width: parent.width; height: parent.height - y - 44
            degerler: parent.p.cizgi || []; renk: w.renk(parent.p.degisim); referans: parent.p.onceki || NaN
        }
        WYazi { anchors.bottom: kd.top; width: parent.width; text: w.fiyat(parent.p); boyut: 19; kalinlik: Font.DemiBold
                fontSizeMode: Text.HorizontalFit; minimumPixelSize: 13 }
        WYazi { id: kd; anchors.bottom: parent.bottom; text: w.degYazi(parent.p.degisim); boyut: 12; kalinlik: Font.DemiBold; color: w.renk(parent.p.degisim) }
    }

    // ── Orta / Büyük: liste ──
    Column {
        visible: !w.kucuk && w.liste.length > 0
        width: parent.width
        WBaslik { visible: w.buyuk; simge: 0xF012A; yazi: "Borsa İstanbul"; renk: "#0A84FF"; sag: "Bugün"; height: 26 }
        Repeater {
            model: w.kucuk ? [] : w.liste
            delegate: Item {
                required property var modelData
                required property int index
                width: parent.width
                height: w.orta ? 126 / 3 : 47
                Rectangle { visible: index > 0; width: parent.width; height: 1; color: w.ayrac }
                Logo { p: modelData; anchors.verticalCenter: parent.verticalCenter }
                Column {
                    x: 32; anchors.verticalCenter: parent.verticalCenter; width: 78
                    WYazi { width: parent.width; text: modelData.sembol; boyut: 14; kalinlik: Font.Bold }
                    WYazi { width: parent.width; text: w.ad(modelData); tur: 2; boyut: 11 }
                }
                Cizgi {
                    x: 116; anchors.verticalCenter: parent.verticalCenter
                    width: parent.width - x - sag.width - 14; height: parent.height - 16
                    degerler: modelData.cizgi || []; renk: w.renk(modelData.degisim); kalinlik: 1.4; referans: modelData.onceki || NaN
                }
                Column {
                    id: sag
                    anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                    spacing: 2
                    WYazi { anchors.right: parent.right; text: w.fiyat(modelData); boyut: 14; kalinlik: Font.DemiBold }
                    Rozet { anchors.right: parent.right; deger: modelData.degisim }
                }
            }
        }
    }
    WYazi { visible: w.buyuk && w.liste.length > 0; anchors.bottom: parent.bottom; width: parent.width
            text: "Gün içi grafik · 15 dk gecikmeli · Veri: Yahoo Finance"; tur: 3; boyut: 10 }
}
