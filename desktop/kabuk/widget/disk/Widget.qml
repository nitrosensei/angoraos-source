import QtQuick
import Angora
import AngoraWidget

// Depolama: küçükte ana disk (boş alan büyük yazıyla), ortada/büyükte her disk için doluluk çubuğu.
WidgetKutu {
    id: w
    readonly property var v: veri("disk")
    readonly property var diskler: v.diskler || []
    function oran(d) { return d.toplam > 0 ? d.kullanilan / d.toplam : 0 }
    function renk(d) { var o = oran(d); return o >= 0.95 ? "#FF453A" : o >= 0.85 ? "#FF9F0A" : "#0A84FF" }
    function simge(d) { return d.ad === "Sistem" ? 0xF02CA : d.ad === "Ev" ? 0xF10B5 : 0xF129E }
    // Aynı dosya sistemindeki ev klasörü ayrı satır olmasın
    readonly property var liste: {
        var l = [], g = {}
        diskler.forEach(function (d) { var a = d.toplam + ":" + d.bos; if (!g[a]) { g[a] = true; l.push(d) } })
        return l
    }

    Bos { visible: w.liste.length === 0; simge: 0xF02CA; yazi: w.hataVar("disk") ? "Diskler okunamadı" : "Yükleniyor…" }
    WBaslik { id: bas; visible: w.liste.length > 0; simge: 0xF02CA; yazi: "Depolama"; renk: w.koyu ? "#AEAEB2" : "#6E6E73" }

    // ── Küçük ──
    Column {
        visible: w.kucuk && w.liste.length > 0
        anchors.bottom: parent.bottom; width: parent.width
        spacing: 2
        Row {
            readonly property var p: w.liste.length ? w.bayt(w.liste[0].bos).split(" ") : ["", ""]
            spacing: 3
            WYazi { text: parent.p[0]; boyut: 30; kalinlik: Font.DemiBold }
            WYazi { text: parent.p.slice(1).join(" "); boyut: 17; kalinlik: Font.DemiBold; tur: 2; anchors.baseline: parent.children[0].baseline }
        }
        WYazi { width: parent.width; text: w.liste.length ? "boş · " + w.bayt(w.liste[0].toplam) + " içinde" : ""; tur: 2; boyut: 12 }
        Item { width: 1; height: 8 }
        Rectangle { width: parent.width; height: 8; radius: 4; color: w.dolgu2
            Rectangle { width: w.liste.length ? Math.max(8, parent.width * w.oran(w.liste[0])) : 0; height: 8; radius: 4
                        color: w.liste.length ? w.renk(w.liste[0]) : "transparent" } }
        Item { width: 1; height: 2 }
        WYazi { width: parent.width; text: w.liste.length > 1 ? "+" + (w.liste.length - 1) + " sürücü daha" : (w.liste.length ? w.liste[0].ad : ""); tur: 3; boyut: 11 }
    }

    // ── Orta / büyük ──
    Column {
        visible: !w.kucuk && w.liste.length > 0
        y: bas.height + 12; width: parent.width
        spacing: w.buyuk ? 16 : 10
        Repeater {
            model: w.liste.slice(0, w.buyuk ? 6 : 2)
            delegate: Item {
                required property var modelData
                width: parent.width; height: 44
                WSimge { kod: w.simge(modelData); boyut: 22; color: w.metin2; y: 2 }
                WYazi { x: 32; width: parent.width - x - sag.implicitWidth - 8; text: modelData.ad; boyut: 14; kalinlik: Font.DemiBold }
                WYazi { id: sag; anchors.right: parent.right; text: w.bayt(modelData.bos) + " boş"; tur: 2; boyut: 12; y: 1 }
                Rectangle { x: 32; y: 24; width: parent.width - x; height: 7; radius: 3.5; color: w.dolgu2
                    Rectangle { width: Math.max(7, parent.width * w.oran(modelData)); height: 7; radius: 3.5; color: w.renk(modelData) } }
                WYazi { x: 32; y: 33; text: w.bayt(modelData.kullanilan) + " / " + w.bayt(modelData.toplam); tur: 3; boyut: 10 }
            }
        }
    }
}
