import QtQuick
import Angora
import AngoraWidget

// Kripto Para (Apple Borsa widget'ı düzeninde): logo, sembol, 7 günlük çizgi, fiyat ve 24 saatlik değişim.
WidgetKutu {
    id: w
    readonly property var paralar: ayar.paralar && ayar.paralar.length ? ayar.paralar : ["bitcoin", "ethereum", "solana"]
    readonly property string birim: ayar.birim === "usd" ? "usd" : "try"
    readonly property var d: veri("kripto", { paralar: paralar, birim: birim })
    readonly property var liste: (d.paralar || []).slice(0, kucuk ? 1 : orta ? 3 : 6)
    yenileme: 5 * 60000

    readonly property var logolar: ({ bitcoin: "btc", ethereum: "eth", solana: "sol", binancecoin: "bnb", ripple: "xrp", cardano: "ada",
                                      "avalanche-2": "avax", dogecoin: "doge", tether: "usdt", tron: "trx" })
    function logo(p) { return logolar[p.id] ? Sistem.widget.simgeDizini + "kripto/" + logolar[p.id] + ".svg" : (p.resim || "") }
    function fiyat(p) {
        var x = p.fiyat
        if (x === null || x === undefined) return "—"
        var b = x >= 1000 ? 0 : x >= 1 ? 2 : 4
        return birim === "usd" ? "$" + sayi(x, b) : sayi(x, b) + " ₺"
    }
    function renk(x) { return x === null || x === undefined ? "#8E8E93" : x >= 0 ? "#30D158" : "#FF453A" }
    function degYazi(x) { return x === null || x === undefined ? "—" : (x >= 0 ? "+" : "−") + "%" + Math.abs(x).toLocaleString(tr, "f", 2) }

    component Rozet: Rectangle {
        property var deger
        width: Math.max(62, ry.implicitWidth + 12); height: 20; radius: 5
        color: w.renk(deger)
        WYazi { id: ry; anchors.centerIn: parent; text: w.degYazi(parent.deger); boyut: 12; kalinlik: Font.DemiBold; color: "white" }
    }
    component Logo: Image {
        property var p
        width: 24; height: 24
        source: p ? w.logo(p) : ""
        sourceSize: Qt.size(width * 2, height * 2)
        smooth: true; mipmap: true; asynchronous: true
    }

    Bos {
        visible: w.liste.length === 0
        simge: 0xF0813
        yazi: w.hataVar("kripto", { paralar: w.paralar, birim: w.birim }) ? "Fiyatlar alınamadı. İnternet bağlantınızı denetleyin." : "Yükleniyor…"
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
            WYazi { width: parent.width; text: parent.parent.p.ad || ""; tur: 2; boyut: 11 }
        }
        Cizgi {
            y: kl.height + 8; width: parent.width; height: parent.height - y - 44
            degerler: parent.p.cizgi || []; renk: w.renk(parent.p.degisim)
        }
        WYazi { anchors.bottom: kd.top; width: parent.width; text: w.fiyat(parent.p); boyut: 19; kalinlik: Font.DemiBold
                fontSizeMode: Text.HorizontalFit; minimumPixelSize: 13 }
        WYazi { id: kd; anchors.bottom: parent.bottom; text: w.degYazi(parent.p.degisim); boyut: 12; kalinlik: Font.DemiBold; color: w.renk(parent.p.degisim) }
    }

    // ── Orta / Büyük: liste ──
    Column {
        visible: !w.kucuk && w.liste.length > 0
        width: parent.width
        WBaslik { visible: w.buyuk; simge: 0xF0813; yazi: "Kripto Para"; renk: "#F7931A"; sag: "24 sa"; height: 26 }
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
                    WYazi { width: parent.width; text: modelData.ad; tur: 2; boyut: 11 }
                }
                Cizgi {
                    x: 116; anchors.verticalCenter: parent.verticalCenter
                    width: parent.width - x - sag.width - 14; height: parent.height - 16
                    degerler: modelData.cizgi || []; renk: w.renk(modelData.degisim); kalinlik: 1.4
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
            text: "7 günlük grafik · Veri: CoinGecko"; tur: 3; boyut: 10 }
}
