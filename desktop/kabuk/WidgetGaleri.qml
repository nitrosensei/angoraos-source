import QtQuick
import QtQuick.Controls.Basic as C
import Angora

// Widget galerisi (macOS "Widget'ları Düzenle"): solda kaynaklar, ortada her widget'ın boyut önizlemeleri.
// Tıklayınca seçili yere eklenir; sürükleyip sütuna ya da masaüstünde istenen hücreye bırakılabilir.
Item {
    id: g
    property string hedef: kabuk.galeriHedef || "merkez"
    property Item sutun: null             // hedef sütun (merkez / bugün) — bırakma sırası için
    property Item masaustuKatmani: null   // hedef masaüstü — bırakma hücresi için
    property string kategori: ""
    signal bitti
    readonly property var katalog: kabuk.wd.katalog
    readonly property var kategoriler: {
        var sira = ["Saat", "Takvim", "Hava", "Fotoğraflar", "Verimlilik", "Medya", "Sistem", "Finans", "Yaşam", "Ev"]
        var m = {}, l = []
        katalog.forEach(function (w) { if (!m[w.kategori]) { m[w.kategori] = { ad: w.kategori, simge: w.simge, renk: w.renk, adet: 0 }; l.push(m[w.kategori]) } m[w.kategori].adet++ })
        l.sort(function (a, b) { var i = sira.indexOf(a.ad), j = sira.indexOf(b.ad); return (i < 0 ? 99 : i) - (j < 0 ? 99 : j) })
        return l
    }
    readonly property var liste: {
        var q = ara.text.trim().toLocaleLowerCase("tr")
        var l = katalog.filter(function (w) {
            // Donanımı olmayan widget galeride yok (Piller: Bluetooth varsa cihaz bağlanabileceği için kalır)
            if (kabuk.wd.gizli(w.id) && !(w.id === "pil" && Sistem.durum.btVar === true)) return false
            if (q) return (w.ad + " " + (w.aciklama || "") + " " + w.kategori).toLocaleLowerCase("tr").indexOf(q) >= 0
            return !g.kategori || w.kategori === g.kategori
        })
        if (!q && !g.kategori) l = [{ id: "yigin", ad: "Akıllı Yığın", aciklama: "Birkaç widget tek yerde; kaydırarak geçin. Günün saatine göre en uygun olanı öne çıkar.",
                                      boyutlar: ["k", "o", "b"], simge: "F0328", renk: "#8E8E93" }].concat(l)
        return l
    }
    function kod(s) { return typeof s === "number" ? s : parseInt(s || "F0570", 16) }

    // ── Sürükle-bırak ────────────────────────────────────────
    property var suruklenen: null         // { t, b }
    property point fare: Qt.point(0, 0)
    property point tut: Qt.point(0, 0)
    readonly property real hedefOlcek: hedef === "masaustu" ? 1 : (sutun ? sutun.width / 338 : 1)
    function birak() {
        var s = suruklenen
        suruklenen = null
        if (!s) return
        if (hedef === "masaustu" && masaustuKatmani) {
            var p = masaustuKatmani.mapFromItem(g, fare.x - tut.x * hedefOlcek, fare.y - tut.y * hedefOlcek)
            if (!sayfa.contains(sayfa.mapFromItem(g, fare.x, fare.y)))
                kabuk.wd.ekle("masaustu", s.t, s.b, -1, Math.round((p.x - masaustuKatmani.x0) / kabuk.wd.hucre),
                              Math.round((p.y - masaustuKatmani.y0) / kabuk.wd.hucre), masaustuKatmani.ekranAd)
        } else if (sutun && sutun.icinde(g.mapToItem(null, fare.x, fare.y).x, g.mapToItem(null, fare.x, fare.y).y)) {
            var sp = g.mapToItem(null, fare.x, fare.y)
            kabuk.wd.ekle(hedef, s.t, s.b, sutun.birakmaSirasi(sp.x, sp.y))
        }
        if (sutun) sutun.hedefte = false
    }
    onFareChanged: if (suruklenen && sutun) { var sp = g.mapToItem(null, fare.x, fare.y); sutun.hedefte = sutun.icinde(sp.x, sp.y) }

    // ── Sayfa ────────────────────────────────────────────────
    // Sütun açıkken sayfa onun yanında kalır (ev sahibi verir)
    property real solBos: 24
    property real sagBos: 24
    Cam {
        id: sayfa
        radius: 18
        width: Math.min(1060, g.width - g.solBos - g.sagBos)
        height: Math.min(600, g.height * 0.66)
        x: g.solBos + (g.width - g.solBos - g.sagBos - width) / 2
        y: g.height - height - Math.max(24, g.height * 0.05)
        MouseArea { anchors.fill: parent }
        // Galeri okunur kalsın: camın altında neredeyse opak katman (Apple'ın galeri sayfası gibi)
        Rectangle { anchors.fill: parent; radius: parent.radius; color: Tema.koyu ? "#E01C1C1E" : "#E8F2F2F7" }
        opacity: g.suruklenen ? 0.55 : 1
        Behavior on opacity { NumberAnimation { duration: 160 } }

        // Sol: arama + kaynaklar
        Rectangle {
            id: kenar
            width: 230; height: parent.height; radius: parent.radius
            color: Tema.koyu ? "#14FFFFFF" : "#08000000"
            Rectangle { anchors.right: parent.right; width: 1; height: parent.height; color: Tema.cizgi }
            Alan { id: ara; x: 12; y: 14; width: parent.width - 24; simge: Tema.i.ara; placeholderText: "Widget Ara" }
            ListView {
                x: 8; y: ara.y + ara.height + 10; width: parent.width - 16; height: parent.height - y - 8
                clip: true
                model: [{ ad: "", simge: "F0570", renk: Tema.vurgu.toString() }].concat(g.kategoriler)
                delegate: Rectangle {
                    required property var modelData
                    width: ListView.view.width; height: 34; radius: 7
                    readonly property bool sec: g.kategori === modelData.ad && !ara.text
                    color: sec ? Tema.secimSoluk : km.containsMouse ? Tema.uzerinde : "transparent"
                    Rectangle { x: 8; anchors.verticalCenter: parent.verticalCenter; width: 22; height: 22; radius: 6; color: modelData.renk
                        Simge { anchors.centerIn: parent; kod: g.kod(modelData.simge); boyut: 14; color: "white" } }
                    Text { x: 38; anchors.verticalCenter: parent.verticalCenter; text: modelData.ad || "Tüm Widget'lar"
                           color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 13; font.weight: sec ? Font.DemiBold : Font.Normal }
                    MouseArea { id: km; anchors.fill: parent; hoverEnabled: true; onClicked: { ara.text = ""; g.kategori = modelData.ad; govdeListe.positionViewAtBeginning() } }
                }
            }
        }

        // Üst: hedef seçici + Bitti
        Item {
            id: ust
            x: kenar.width + 20; y: 12; width: parent.width - x - 16; height: 32
            Row {
                anchors.verticalCenter: parent.verticalCenter
                spacing: 0
                Rectangle {
                    width: hedefler.width + 4; height: 28; radius: 8; color: Tema.koyu ? "#26FFFFFF" : "#14000000"
                    Row {
                        id: hedefler; x: 2; y: 2
                        Repeater {
                            model: [["merkez", "Bildirim Merkezi"], ["bugun", "Bugün"], ["masaustu", "Masaüstü"]]
                            delegate: Rectangle {
                                required property var modelData
                                width: hy.implicitWidth + 26; height: 24; radius: 6
                                color: g.hedef === modelData[0] ? (Tema.koyu ? "#5A5A5E" : "#FFFFFF") : "transparent"
                                Text { id: hy; anchors.centerIn: parent; text: modelData[1]; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 12
                                       font.weight: g.hedef === modelData[0] ? Font.DemiBold : Font.Normal }
                                MouseArea { anchors.fill: parent; onClicked: kabuk.galeriHedef = modelData[0] }
                            }
                        }
                    }
                }
            }
            Dugme { anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; yazi: "Bitti"; birincil: true; onTiklandi: g.bitti() }
        }

        // Orta: widget'lar ve boyut önizlemeleri
        ListView {
            id: govdeListe
            x: kenar.width + 20; y: ust.y + ust.height + 8; width: parent.width - x - 8; height: parent.height - y - 4
            clip: true
            spacing: 6
            model: g.liste
            boundsBehavior: Flickable.StopAtBounds
            C.ScrollBar.vertical: C.ScrollBar { }
            header: Item { width: 1; height: 4 }
            footer: Item { width: 1; height: 16 }
            delegate: Item {
                id: wd
                required property var modelData
                width: govdeListe.width - 14
                readonly property var boyutlar: (modelData.boyutlar || ["k"]).filter(function (b) { return b !== "cb" || g.hedef === "masaustu" })
                readonly property real o: 0.6
                height: baslik.height + 12 + onizlemeler.height + 18
                Column {
                    id: baslik
                    width: parent.width
                    spacing: 2
                    Text { text: wd.modelData.ad; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 15; font.weight: Font.DemiBold }
                    Text { width: parent.width; text: wd.modelData.aciklama || ""; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 12
                           wrapMode: Text.Wrap; maximumLineCount: 2; elide: Text.ElideRight }
                }
                Row {
                    id: onizlemeler
                    y: baslik.height + 12
                    spacing: 22
                    Repeater {
                        model: wd.boyutlar
                        delegate: Column {
                            id: ozc
                            required property string modelData
                            spacing: 6
                            Item {
                                width: on.width; height: on.height
                                WidgetYuva {
                                    id: on
                                    oge: ({ k: "", t: wd.modelData.id, b: ozc.modelData,
                                            ic: wd.modelData.id === "yigin" ? JSON.stringify([{ k: "", t: "takvim" }, { k: "", t: "hava" }, { k: "", t: "fotograflar" }]) : "",
                                            akilli: true })
                                    olcek: wd.o; onizleme: true; hedef: "galeri"
                                    gorunur: g.visible
                                    opacity: g.suruklenen && g.suruklenen.t === wd.modelData.id && g.suruklenen.b === ozc.modelData ? 0.35 : 1
                                    scale: of.pressed ? 0.96 : 1
                                    Behavior on scale { NumberAnimation { duration: 120 } }
                                }
                                // Üstüne gelince (+)
                                Rectangle {
                                    visible: of.containsMouse && !g.suruklenen
                                    x: -7; y: -7; width: 24; height: 24; radius: 12; color: "#30D158"
                                    border.width: 1; border.color: "#33000000"
                                    Simge { anchors.centerIn: parent; kod: Tema.i.arti; boyut: 16; color: "white" }
                                }
                                MouseArea {
                                    id: of
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    preventStealing: true
                                    property point bas
                                    onPressed: (m) => { bas = Qt.point(m.x, m.y) }
                                    onPositionChanged: (m) => {
                                        if (!pressed) return
                                        if (!g.suruklenen && Math.abs(m.x - bas.x) + Math.abs(m.y - bas.y) > 8) {
                                            g.tut = Qt.point(bas.x / wd.o, bas.y / wd.o)
                                            g.suruklenen = { t: wd.modelData.id, b: ozc.modelData }
                                        }
                                        if (g.suruklenen) g.fare = mapToItem(g, m.x, m.y)
                                    }
                                    onReleased: if (g.suruklenen) g.birak()
                                    onClicked: if (!g.suruklenen) kabuk.wd.ekle(g.hedef, wd.modelData.id, ozc.modelData, undefined, undefined, undefined,
                                                                                  g.masaustuKatmani ? g.masaustuKatmani.ekranAd : "")
                                    onCanceled: g.suruklenen = null
                                }
                            }
                            Text { anchors.horizontalCenter: parent.horizontalCenter; text: kabuk.wd.boyutAdlari[ozc.modelData]
                                   color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 11 }
                        }
                    }
                }
                Rectangle { anchors.bottom: parent.bottom; width: parent.width; height: 1; color: Tema.cizgi; opacity: 0.6 }
            }
        }
        Text {
            visible: govdeListe.count === 0
            anchors.centerIn: govdeListe
            text: "“" + ara.text + "” için widget bulunamadı"; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 13
        }
    }

    // Sürüklenen widget hayaleti (hedefin ölçeğinde)
    WidgetYuva {
        visible: !!g.suruklenen
        z: 100
        oge: g.suruklenen ? { k: "", t: g.suruklenen.t, b: g.suruklenen.b, ic: g.suruklenen.t === "yigin" ? JSON.stringify([{ k: "", t: "takvim" }]) : "", akilli: false } : ({ t: "", b: "k" })
        olcek: g.hedefOlcek; onizleme: true; hedef: "galeri"; basili: true; gorunur: false
        x: g.fare.x - g.tut.x * g.hedefOlcek
        y: g.fare.y - g.tut.y * g.hedefOlcek
        opacity: 0.92
    }
}
