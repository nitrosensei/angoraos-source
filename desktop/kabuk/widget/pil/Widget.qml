import QtQuick
import Angora
import AngoraWidget

// Piller (iOS'taki gibi): küçükte tek cihaz büyük halka ya da 2×2 halka, ortada yan yana halkalar, büyükte liste.
WidgetKutu {
    id: w
    readonly property var durum: Sistem.durum
    readonly property var simgeler: ({ bilgisayar: 0xF0322, kulaklik: 0xF02CB, fare: 0xF037D, klavye: 0xF030C,
                                       telefon: 0xF011C, tablet: 0xF04F6, oyun: 0xF0297, hoparlor: 0xF04C3,
                                       saat: 0xF0589, diger: 0xF0079 })
    // Bu bilgisayar (pil varsa) + upower'ın gördüğü cihazlar
    readonly property var cihazlar: {
        var l = []
        if (durum.pil !== undefined && durum.pil >= 0) l.push({ ad: "Bu Bilgisayar", tur: "bilgisayar", pil: durum.pil, sarj: !!durum.sarj })
        ;(durum.cihazlar || []).forEach(function (c) { l.push({ ad: c.ad, tur: c.tur || "diger", pil: c.pil, sarj: !!c.sarj }) })
        return l
    }
    readonly property var gorunen: cihazlar.slice(0, kucuk ? 4 : orta ? 4 : 6)
    function renk(c) { return c.sarj ? "#30D158" : c.pil <= 20 ? "#FF453A" : "#30D158" }
    dolgu: kucuk && cihazlar.length > 1 ? 14 : 16

    Bos { visible: w.cihazlar.length === 0; simge: 0xF0079; yazi: "Pil bulunamadı" }

    // ── Küçük, tek cihaz: büyük halka + yüzde ──
    Item {
        visible: w.kucuk && w.cihazlar.length === 1
        anchors.fill: parent
        Halka {
            width: 78; height: 78
            deger: w.cihazlar.length ? w.cihazlar[0].pil / 100 : 0
            kalinlik: 7; renk: w.cihazlar.length ? w.renk(w.cihazlar[0]) : "#30D158"; iz: w.dolgu2
            WSimge { anchors.centerIn: parent; kod: w.cihazlar.length ? w.simgeler[w.cihazlar[0].tur] || 0xF0079 : 0; boyut: 30; color: w.metin }
            Rectangle {
                visible: w.cihazlar.length > 0 && w.cihazlar[0].sarj
                x: parent.width / 2 - 9; y: -2; width: 18; height: 18; radius: 9; color: w.koyu ? "#1C1C1E" : "#FFFFFF"
                WSimge { anchors.centerIn: parent; kod: 0xF140B; boyut: 13; color: "#30D158" }
            }
        }
        WYazi { anchors.bottom: parent.bottom; anchors.bottomMargin: -2; text: w.cihazlar.length ? "%" + w.cihazlar[0].pil : ""
                boyut: 34; kalinlik: Font.DemiBold }
    }

    // ── Küçük (çok cihaz) / orta: halkalar ──
    Grid {
        id: izgara
        visible: w.cihazlar.length > 0 && !w.buyuk && !(w.kucuk && w.cihazlar.length === 1)
        anchors.centerIn: parent
        columns: w.kucuk ? 2 : 4
        columnSpacing: w.kucuk ? 12 : (parent.width - 4 * 64) / 3
        rowSpacing: 12
        Repeater {
            model: w.gorunen
            delegate: Column {
                required property var modelData
                spacing: 6
                Halka {
                    width: w.kucuk ? 54 : 64; height: width
                    deger: modelData.pil / 100; kalinlik: w.kucuk ? 5 : 6
                    renk: w.renk(modelData); iz: w.dolgu2
                    WSimge { anchors.centerIn: parent; kod: w.simgeler[modelData.tur] || 0xF0079; boyut: w.kucuk ? 22 : 26; color: w.metin }
                    Rectangle {
                        visible: modelData.sarj
                        x: parent.width / 2 - 8; y: -3; width: 16; height: 16; radius: 8; color: w.koyu ? "#262628" : "#FAFAFC"
                        WSimge { anchors.centerIn: parent; kod: 0xF140B; boyut: 12; color: "#30D158" }
                    }
                }
                WYazi { visible: !w.kucuk; anchors.horizontalCenter: parent.horizontalCenter; text: "%" + modelData.pil; boyut: 15; kalinlik: Font.DemiBold }
            }
        }
    }

    // ── Büyük: liste ──
    Column {
        visible: w.buyuk && w.cihazlar.length > 0
        width: parent.width
        spacing: 0
        Repeater {
            model: w.gorunen
            delegate: Item {
                required property var modelData
                required property int index
                width: parent.width; height: Math.min(64, (w.height - 2 * w.dolgu) / Math.max(4, w.gorunen.length))
                Halka {
                    width: 40; height: 40; anchors.verticalCenter: parent.verticalCenter
                    deger: modelData.pil / 100; kalinlik: 4; renk: w.renk(modelData); iz: w.dolgu2
                    WSimge { anchors.centerIn: parent; kod: w.simgeler[modelData.tur] || 0xF0079; boyut: 18; color: w.metin }
                }
                WYazi { x: 54; anchors.verticalCenter: parent.verticalCenter; width: parent.width - x - 70; text: modelData.ad; boyut: 15 }
                Row {
                    anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; spacing: 3
                    WSimge { visible: modelData.sarj; kod: 0xF140B; boyut: 14; color: "#30D158"; anchors.verticalCenter: parent.verticalCenter }
                    WYazi { text: "%" + modelData.pil; boyut: 17; kalinlik: Font.DemiBold; anchors.verticalCenter: parent.verticalCenter }
                }
                Rectangle { visible: index < w.gorunen.length - 1; x: 54; anchors.bottom: parent.bottom; width: parent.width - x; height: 1; color: w.ayrac }
            }
        }
    }
}
