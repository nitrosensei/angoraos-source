import QtQuick
import Angora
import AngoraWidget

// Sistem İzleyici: işlemci / bellek / ekran kartı / sıcaklık. Yalnızca görünürken 2 sn'de bir ölçer.
WidgetKutu {
    id: w
    yenileme: 2000
    readonly property var v: veri("sistem")
    readonly property bool var_: v.cpu !== undefined
    function yaz(o) { return o.birim === "%" ? "%" + o.deger : o.deger + o.birim }
    readonly property var olcumler: {
        if (!var_) return []
        var l = [{ ad: "İşlemci", kisa: "CPU", deger: v.cpu, birim: "%", oran: v.cpu / 100, renk: "#0A84FF", simge: 0xF0EE0 },
                 { ad: "Bellek", kisa: "RAM", deger: v.ram, birim: "%", oran: v.ram / 100, renk: "#30D158", simge: 0xF035B }]
        if (v.gpu !== null && v.gpu !== undefined) l.push({ ad: "Ekran Kartı", kisa: "GPU", deger: v.gpu, birim: "%", oran: v.gpu / 100, renk: "#BF5AF2", simge: 0xF08AE })
        if (v.sicaklik !== null && v.sicaklik !== undefined)
            l.push({ ad: "Sıcaklık", kisa: "Isı", deger: Math.round(v.sicaklik), birim: "°", oran: Math.min(1, v.sicaklik / 100),
                     renk: v.sicaklik >= 85 ? "#FF453A" : "#FF9F0A", simge: 0xF050F })
        return l
    }

    Bos { visible: !w.var_; simge: 0xF0EE0; yazi: w.hataVar("sistem") ? "Ölçüm alınamadı" : "Ölçülüyor…" }

    WBaslik { id: bas; visible: w.var_; simge: 0xF0EE0; yazi: "Sistem"; renk: "#0A84FF"
              sag: w.var_ && !w.kucuk ? v.cekirdek + " çekirdek · " + w.bayt(v.ramKullanilan) + " / " + w.bayt(v.ramToplam) : "" }

    // ── Küçük: çubuk satırları ──
    Column {
        visible: w.var_ && w.kucuk
        y: bas.height + 10; width: parent.width
        spacing: Math.max(8, (parent.height - y - w.olcumler.length * 23) / Math.max(1, w.olcumler.length))
        Repeater {
            model: w.olcumler
            delegate: Column {
                required property var modelData
                width: parent.width; spacing: 3
                Item { width: parent.width; height: 15
                    WYazi { text: modelData.ad; tur: 2; boyut: 12; kalinlik: Font.Medium; anchors.verticalCenter: parent.verticalCenter }
                    WYazi { anchors.right: parent.right; text: w.yaz(modelData); boyut: 13; kalinlik: Font.DemiBold; anchors.verticalCenter: parent.verticalCenter } }
                Rectangle { width: parent.width; height: 5; radius: 2.5; color: w.dolgu2
                    Rectangle { width: Math.max(5, parent.width * Math.min(1, modelData.oran)); height: 5; radius: 2.5; color: modelData.renk
                                Behavior on width { NumberAnimation { duration: 600; easing.type: Easing.OutCubic } } } }
            }
        }
    }

    // ── Orta / büyük: halkalar ──
    Row {
        id: halkalar
        visible: w.var_ && !w.kucuk
        y: bas.height + 12
        width: parent.width
        Repeater {
            model: w.olcumler
            delegate: Column {
                required property var modelData
                width: halkalar.width / Math.max(1, w.olcumler.length)
                spacing: 5
                Halka {
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: 62; height: 62; kalinlik: 6
                    deger: modelData.oran; renk: modelData.renk; iz: w.dolgu2
                    Behavior on deger { NumberAnimation { duration: 600; easing.type: Easing.OutCubic } }
                    WYazi { anchors.centerIn: parent; text: w.yaz(modelData); boyut: 15; kalinlik: Font.DemiBold }
                }
                WYazi { anchors.horizontalCenter: parent.horizontalCenter; text: modelData.ad; tur: 2; boyut: 11; kalinlik: Font.Medium }
            }
        }
    }

    // ── Büyük: son bir dakika ──
    Column {
        visible: w.var_ && w.buyuk
        y: halkalar.y + halkalar.height + 18; width: parent.width
        spacing: 12
        Repeater {
            model: w.var_ && w.buyuk ? [["İşlemci", "cpu", "#0A84FF"], ["Bellek", "ram", "#30D158"]].concat(v.gpu !== null && v.gpu !== undefined ? [["Ekran Kartı", "gpu", "#BF5AF2"]] : []) : []
            delegate: Item {
                required property var modelData
                width: parent.width; height: (w.height - 2 * w.dolgu - (halkalar.y + halkalar.height + 18)) / (v.gpu !== null && v.gpu !== undefined ? 3 : 2) - 12
                WYazi { text: modelData[0]; tur: 2; boyut: 11; kalinlik: Font.Medium }
                Rectangle { y: 16; width: parent.width; height: parent.height - 16; radius: 6; color: w.dolgu2
                    Cizgi { anchors.fill: parent; anchors.margins: 2; degerler: (w.v.gecmis || {})[modelData[1]] || []; enAz: 0; enCok: 100; renk: modelData[2] } }
            }
        }
    }
}
