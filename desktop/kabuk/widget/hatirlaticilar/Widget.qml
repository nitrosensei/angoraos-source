import QtQuick
import Angora
import AngoraWidget

// Hatırlatıcılar (Apple Hatırlatıcılar widget'ı gibi): renkli liste simgesi ve büyük sayaç, daireye dokununca
// tamamlanır, alttan yenisi eklenir. Liste tüm hatırlatıcı widget'larınca paylaşılır:
//   Sistem.ayarlar.widget_hatirlatici = [{ id, metin, tamam, tarih? ("YYYY-AA-GG" ya da "YYYY-AA-GGTSS:DD") }]
WidgetKutu {
    id: w
    dolgu: kucuk ? 14 : 16
    readonly property color renk: ayar.renk || "#0A84FF"
    readonly property var tum: { var l = Sistem.ayarlar.widget_hatirlatici; return l && l.length !== undefined ? JSON.parse(JSON.stringify(l)) : [] }
    property var bitenler: ({})          // dokunulup tamamlanma animasyonu süren kimlikler
    readonly property var bekleyen: tum.filter(function (h) { return !h.tamam || w.bitenler[h.id] })
    readonly property var gorunen: ayar.tamamlananlar ? tum : bekleyen
    readonly property int sayi: tum.filter(function (h) { return !h.tamam }).length
    readonly property int sigan: kucuk ? 3 : orta ? 4 : 8
    readonly property real solGen: orta ? 112 : 0       // ortada solda sayaç sütunu

    function yaz(l) { Sistem.ayarla("widget_hatirlatici", l) }
    function degistir(id) {
        if (onizleme) return
        var l = JSON.parse(JSON.stringify(tum))
        for (var i = 0; i < l.length; i++) if (l[i].id === id) {
            l[i].tamam = !l[i].tamam
            if (l[i].tamam) { var b = Object.assign({}, bitenler); b[id] = true; bitenler = b; temizle.restart() }
        }
        yaz(l)
    }
    Timer { id: temizle; interval: 900; onTriggered: w.bitenler = ({}) }
    function ekle(metin) {
        metin = metin.trim()
        if (!metin || onizleme) return
        yaz(tum.concat([{ id: "h" + Date.now().toString(36), metin: metin, tamam: false }]))
    }
    // "2025-11-09T18:00" → "Bugün 18:00" / "Yarın" / "12 Kas"
    function tarihYazi(t) {
        if (!t) return ""
        var p = String(t).split("T"), g = p[0].split("-")
        if (g.length < 3) return ""
        var d = new Date(+g[0], +g[1] - 1, +g[2]), bugun = new Date()
        bugun.setHours(0, 0, 0, 0)
        var fark = Math.round((d - bugun) / 86400000)
        var gun = fark === 0 ? "Bugün" : fark === 1 ? "Yarın" : fark === -1 ? "Dün" : d.toLocaleDateString(tr, "d MMM")
        return gun + (p[1] ? " " + p[1].slice(0, 5) : "")
    }
    function gecikti(t) {
        if (!t) return false
        var p = String(t).split("T"), g = p[0].split("-"), s = (p[1] || "23:59").split(":")
        return new Date(+g[0], +g[1] - 1, +g[2], +s[0], +s[1]) < new Date()
    }

    // ── Üst: liste simgesi + sayaç ──
    Item {
        id: ust
        visible: !w.orta
        width: parent.width; height: w.orta ? 0 : (w.kucuk ? 34 : 30)
        Rectangle {
            width: w.kucuk ? 30 : 26; height: width; radius: width / 2; color: w.renk
            WSimge { anchors.centerIn: parent; kod: 0xF0756; boyut: parent.width * 0.58; color: "white" }
        }
        WYazi { visible: !w.kucuk; x: 34; anchors.verticalCenter: parent.verticalCenter; text: "Hatırlatıcılar"
                boyut: 15; kalinlik: Font.Bold; color: w.renk; width: parent.width - x - 40 }
        WYazi { anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                text: w.sayi; boyut: w.kucuk ? 30 : 24; kalinlik: Font.Bold; color: w.renk }
    }

    // Orta boy: solda simge, büyük sayı, ad
    Column {
        visible: w.orta
        width: w.solGen - 12
        spacing: 4
        Rectangle {
            width: 30; height: 30; radius: 15; color: w.renk
            WSimge { anchors.centerIn: parent; kod: 0xF0756; boyut: 18; color: "white" }
        }
        WYazi { text: w.sayi; boyut: 34; kalinlik: Font.Bold; color: w.renk; topPadding: 2 }
        WYazi { width: parent.width; text: "Hatırlatıcılar"; boyut: 13; kalinlik: Font.DemiBold; tur: 2 }
    }
    // ── Liste ──
    Column {
        id: liste
        x: w.solGen
        y: w.orta ? -4 : ust.height + (w.kucuk ? 8 : 10)
        width: parent.width - x
        spacing: w.kucuk ? 0 : 1
        Repeater {
            model: w.gorunen.slice(0, w.sigan)
            delegate: Item {
                id: sat
                required property var modelData
                required property int index
                readonly property bool tamam: !!modelData.tamam
                width: liste.width; height: w.kucuk ? 28 : 30
                opacity: w.bitenler[modelData.id] ? 0.45 : 1
                Behavior on opacity { NumberAnimation { duration: 300 } }
                Rectangle {
                    id: daire
                    x: 0; anchors.verticalCenter: parent.verticalCenter
                    width: 18; height: 18; radius: 9
                    color: sat.tamam ? w.renk : "transparent"
                    border.width: sat.tamam ? 0 : 1.5; border.color: w.metin3
                    WSimge { anchors.centerIn: parent; visible: sat.tamam; kod: 0xF012C; boyut: 13; color: "white" }
                    MouseArea { anchors.fill: parent; anchors.margins: -6; cursorShape: Qt.PointingHandCursor; onClicked: w.degistir(sat.modelData.id) }
                }
                Column {
                    x: 28; anchors.verticalCenter: parent.verticalCenter
                    width: parent.width - x
                    WYazi { width: parent.width; text: sat.modelData.metin; boyut: 13; tur: sat.tamam ? 2 : 1 }
                    WYazi { visible: !!sat.modelData.tarih && !w.kucuk; width: parent.width; text: w.tarihYazi(sat.modelData.tarih); boyut: 11
                            color: !sat.tamam && w.gecikti(sat.modelData.tarih) ? "#FF453A" : w.metin2 }
                }
                Rectangle { visible: !w.kucuk && sat.index < Math.min(w.gorunen.length, w.sigan) - 1
                            x: 28; anchors.bottom: parent.bottom; width: parent.width - 28; height: 1; color: w.ayrac }
            }
        }
        WYazi { visible: w.buyuk && w.gorunen.length > w.sigan; x: 28; text: "+" + (w.gorunen.length - w.sigan) + " daha"
                tur: 2; boyut: 11; topPadding: 2 }
    }

    // Hepsi tamam / boş
    Column {
        visible: w.gorunen.length === 0
        x: w.solGen
        y: ust.height + (parent.height - ust.height - (w.orta ? 0 : ekleAlan.height) - height) / 2
        width: parent.width - x
        spacing: 2
        WYazi { width: parent.width; horizontalAlignment: Text.AlignHCenter; text: w.tum.length ? "Hepsi tamam" : "Hatırlatıcı yok"
                boyut: 13; kalinlik: Font.DemiBold; tur: 2 }
        WYazi { visible: !w.kucuk; width: parent.width; horizontalAlignment: Text.AlignHCenter; text: "Aşağıdan yenisini ekleyin"
                boyut: 11; tur: 3 }
    }

    // ── Ekle ──
    Item {
        id: ekleAlan
        anchors.bottom: parent.bottom
        x: w.orta ? w.solGen : 0
        width: parent.width - x; height: 26
        visible: w.buyuk || w.gorunen.length < w.sigan
        Rectangle {
            id: arti
            width: 18; height: 18; radius: 9; anchors.verticalCenter: parent.verticalCenter
            color: w.renk
            WSimge { anchors.centerIn: parent; kod: 0xF0415; boyut: 14; color: "white" }
        }
        TextInput {
            id: giris
            x: 28; anchors.verticalCenter: parent.verticalCenter; width: parent.width - x
            readOnly: w.onizleme
            color: w.metin; font.family: w.yazi; font.pixelSize: 13
            selectionColor: Qt.rgba(w.renk.r, w.renk.g, w.renk.b, 0.4)
            clip: true
            onAccepted: { w.ekle(text); text = "" }
            Keys.onEscapePressed: { text = ""; focus = false }
            Text { visible: !giris.text && !giris.activeFocus; text: "Yeni Hatırlatıcı"; color: w.renk
                   font.family: w.yazi; font.pixelSize: 13; font.weight: Font.Medium }
        }
        MouseArea { anchors.fill: parent; visible: !giris.activeFocus && !w.onizleme; cursorShape: Qt.IBeamCursor
                    onClicked: giris.forceActiveFocus() }
    }
}
