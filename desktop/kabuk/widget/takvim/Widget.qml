import QtQuick
import Angora
import AngoraWidget

// Takvim (Apple Takvim widget'ı gibi): küçükte gün adı + tarih + sıradaki etkinlik; ortada etkinlikler ve ay;
// büyükte ay görünümü ve yaklaşanlar. Etkinlikler: resmî tatiller (Diyanet takvimli bayramlar dahil) ve
// tarihli hatırlatıcılar (Sistem.ayarlar.widget_hatirlatici, tarih alanı "YYYY-AA-GG" ya da "YYYY-AA-GGTSS:DD").
WidgetKutu {
    id: w
    readonly property color kirmizi: koyu ? "#FF453A" : "#FF3B30"
    property date simdi: new Date()
    Timer { interval: 60000; running: w.gorunur; repeat: true; triggeredOnStart: true; onTriggered: w.simdi = new Date() }
    readonly property date bugun: new Date(simdi.getFullYear(), simdi.getMonth(), simdi.getDate())

    // ── Etkinlikler ──────────────────────────────────────────
    function _tarih(s) {
        var m = /^(\d{4})-(\d{2})-(\d{2})(?:[T ](\d{2}):(\d{2}))?/.exec(s || "")
        return m ? { gun: new Date(+m[1], +m[2] - 1, +m[3]), saat: m[4] ? m[4] + ":" + m[5] : "" } : null
    }
    readonly property var tatilBu: ayar.tatiller !== false ? veri("tatiller", { yil: simdi.getFullYear() }) : ({})
    readonly property var tatilGelecek: ayar.tatiller !== false && simdi.getMonth() >= 10 ? veri("tatiller", { yil: simdi.getFullYear() + 1 }) : ({})
    readonly property var etkinlikler: {
        var l = [], t0 = bugun.getTime()
        ;(tatilBu.tatiller || []).concat(tatilGelecek.tatiller || []).forEach(function (x) {
            var d = w._tarih(x.tarih)
            if (d) l.push({ gun: d.gun, saat: "", ad: x.ad, renk: w.kirmizi, tatil: true })
        })
        if (ayar.hatirlaticilar !== false) {
            var _ = Sistem.ayarlar.widget_hatirlatici
            ;(_ || []).forEach(function (h) {
                if (!h || h.tamam || !h.tarih) return
                var d = w._tarih(h.tarih)
                if (d) l.push({ gun: d.gun, saat: d.saat, ad: h.metin || "Hatırlatıcı", renk: "#FF9F0A", tatil: false })
            })
        }
        l = l.filter(function (x) { return x.gun.getTime() >= t0 })
        l.sort(function (a, b) { return a.gun - b.gun || (a.saat < b.saat ? -1 : a.saat > b.saat ? 1 : 0) })
        return l
    }
    readonly property var gunler: { var m = {}; etkinlikler.forEach(function (x) { m[x.gun.toDateString()] = x.tatil ? 2 : Math.max(m[x.gun.toDateString()] || 0, 1) }); return m }
    function gorece(d) {
        var f = Math.round((d.getTime() - bugun.getTime()) / 86400000)
        if (f === 0) return "Bugün"
        if (f === 1) return "Yarın"
        if (f < 7) return d.toLocaleDateString(tr, "dddd")
        return d.toLocaleDateString(tr, d.getFullYear() === bugun.getFullYear() ? "d MMMM" : "d MMMM yyyy")
    }

    // ── Gün başlığı (küçük ve orta) ──────────────────────────
    Column {
        id: gunBlok
        visible: !w.buyuk
        width: w.kucuk ? parent.width : 128
        height: parent.height
        spacing: 0
        WYazi { text: w.bugun.toLocaleDateString(w.tr, "dddd").toLocaleUpperCase("tr"); color: w.kirmizi; boyut: 11; kalinlik: Font.Bold
                font.letterSpacing: 0.4; width: parent.width }
        WYazi { text: w.bugun.getDate(); boyut: w.kucuk ? 38 : 34; kalinlik: Font.Normal; height: w.kucuk ? 44 : 40; verticalAlignment: Text.AlignVCenter }
        Item { width: 1; height: 4 }
        Liste { width: parent.width; enCok: 2; sikisik: true }
    }

    // ── Ay görünümü ──────────────────────────────────────────
    Ay {
        id: ay
        visible: !w.kucuk
        x: w.orta ? parent.width - width : 0
        width: w.orta ? 162 : parent.width
        height: w.orta ? parent.height : 156
    }
    Rectangle { visible: w.buyuk; y: ay.height + 10; width: parent.width; height: 1; color: w.ayrac }
    Liste { visible: w.buyuk; y: ay.height + 22; width: parent.width; enCok: 3; sikisik: false; baslikli: true }

    // ── Bileşenler ───────────────────────────────────────────
    component Liste: Column {
        id: li
        property int enCok: 2
        property bool sikisik: true
        property bool baslikli: false
        spacing: sikisik ? 6 : 8
        readonly property var ogeler: w.etkinlikler.slice(0, enCok)
        WYazi { visible: li.baslikli; text: "Yaklaşanlar"; tur: 2; boyut: 11; kalinlik: Font.DemiBold; bottomPadding: 2 }
        Repeater {
            model: li.ogeler
            delegate: Item {
                required property var modelData
                width: li.width; height: col.height
                Rectangle { width: 3; height: parent.height; radius: 1.5; color: modelData.renk }
                Rectangle { x: 0; width: parent.width; height: parent.height; radius: 4; color: modelData.renk; opacity: 0.12; visible: !li.sikisik }
                Column {
                    id: col
                    x: 8; width: parent.width - 10
                    topPadding: li.sikisik ? 0 : 4; bottomPadding: li.sikisik ? 0 : 4
                    WYazi { width: parent.width; text: modelData.ad; boyut: li.sikisik ? 12 : 13; kalinlik: Font.DemiBold }
                    WYazi { width: parent.width; tur: 2; boyut: 11
                            text: w.gorece(modelData.gun) + (modelData.saat ? " · " + modelData.saat : (modelData.tatil ? " · Tüm gün" : "")) }
                }
            }
        }
        WYazi {
            visible: li.ogeler.length === 0
            width: li.width; tur: 2; boyut: 12; wrapMode: Text.Wrap; maximumLineCount: 2
            text: w.hataVar("tatiller", { yil: w.simdi.getFullYear() }) && (w.tatilBu.tatiller || []).length === 0
                  ? "Tatil takvimi alınamadı" : "Yaklaşan etkinlik yok"
        }
    }

    component Ay: Item {
        id: a
        readonly property int yil: w.bugun.getFullYear()
        readonly property int ayNo: w.bugun.getMonth()
        readonly property int bas: (new Date(yil, ayNo, 1).getDay() + 6) % 7     // Pazartesi = 0
        readonly property int gunSayisi: new Date(yil, ayNo + 1, 0).getDate()
        readonly property int satir: Math.ceil((bas + gunSayisi) / 7)
        readonly property real hg: width / 7
        readonly property real hy: (height - baslik.height - 4 - 14) / Math.max(5, satir)
        WYazi { id: baslik; text: w.bugun.toLocaleDateString(w.tr, "MMMM").toLocaleUpperCase("tr") + (w.buyuk ? " " + a.yil : "")
                color: w.kirmizi; boyut: 11; kalinlik: Font.Bold; font.letterSpacing: 0.4; x: (a.hg - 14) / 2 > 0 ? 3 : 0 }
        Row {
            y: baslik.height + 4
            Repeater {
                model: ["P", "S", "Ç", "P", "C", "C", "P"]
                delegate: WYazi { required property string modelData; required property int index
                    width: a.hg; horizontalAlignment: Text.AlignHCenter; text: modelData; boyut: 9; kalinlik: Font.Bold
                    tur: index >= 5 ? 3 : 2 }
            }
        }
        Grid {
            y: baslik.height + 18
            columns: 7
            Repeater {
                model: a.satir * 7
                delegate: Item {
                    required property int index
                    readonly property int gun: index - a.bas + 1
                    readonly property bool gecerli: gun >= 1 && gun <= a.gunSayisi
                    readonly property bool bugunMu: gecerli && gun === w.bugun.getDate()
                    readonly property int isaret: gecerli ? (w.gunler[new Date(a.yil, a.ayNo, gun).toDateString()] || 0) : 0
                    width: a.hg; height: a.hy
                    Rectangle {
                        visible: parent.bugunMu
                        anchors.centerIn: parent
                        width: Math.min(parent.width, parent.height) - 1; height: width; radius: width / 2; color: w.kirmizi
                    }
                    WYazi {
                        visible: parent.gecerli
                        anchors.centerIn: parent
                        text: parent.gun
                        boyut: w.buyuk ? 12 : 10
                        kalinlik: parent.bugunMu ? Font.Bold : Font.DemiBold
                        color: parent.bugunMu ? "white" : parent.isaret === 2 ? w.kirmizi : (index % 7 >= 5 ? w.metin2 : w.metin)
                    }
                    Rectangle {
                        visible: parent.isaret > 0 && !parent.bugunMu
                        anchors.horizontalCenter: parent.horizontalCenter; anchors.bottom: parent.bottom; anchors.bottomMargin: w.buyuk ? 2 : 0
                        width: 3; height: 3; radius: 1.5; color: parent.isaret === 2 ? w.kirmizi : "#FF9F0A"
                    }
                }
            }
        }
    }
}
