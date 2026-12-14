import QtQuick
import QtQuick.Window
import Angora

// Ekran görüntüsü düzenleyici: kalem, fosforlu kalem, ok, dikdörtgen, metin, kırpma; geri al / yinele; kopyala / kaydet.
// Çizimler resim pikseli koordinatlarında tutulur; ekranda Canvas çizer, kaydederken Python (QPainter) aynı kurallarla işler.
Pencere {
    id: d
    property string yol: ""
    property int en: 1
    property int boy: 1
    property int sira: 0
    property var sekiller: []
    property var kirp: null                     // {x, y, en, boy} | null
    property var gecmis: []
    property var ileri: []
    property string arac: "kalem"               // kalem | fosforlu | ok | dikdortgen | metin
    property bool kirpModu: false
    property var taslak: null                   // kırpma taslağı
    property string renk: "#FF3B30"
    property int kalinlikSira: 1
    property var aktif: null
    property var metinYeri: null                // {x, y} resim pikseli
    property bool degisti: false
    property string bildiri: ""

    readonly property var renkler: ["#FF3B30", "#FF9F0A", "#FFD60A", "#30D158", "#0A84FF", "#BF5AF2", "#1D1D1F", "#FFFFFF"]
    readonly property var gor: kirpModu || !kirp ? { x: 0, y: 0, en: en, boy: boy } : kirp
    readonly property real olc: Math.max(0.02, Math.min((alan.width - 64) / gor.en, (alan.height - 112) / gor.boy, 1 / Math.max(1, Screen.devicePixelRatio)))
    readonly property string dosyaAdi: yol.substring(yol.lastIndexOf("/") + 1)

    title: "Ekran Alıntısı"
    kayitAdi: "ekran-duzenleyici"
    baslikGoster: false
    width: 1040; height: 720
    minimumWidth: 780; minimumHeight: 480

    function yukle(y) {
        yol = y
        var b = Ekran.duzenBilgi()
        en = Math.max(1, b.en); boy = Math.max(1, b.boy); sira = b.sira
        sekiller = []; kirp = null; gecmis = []; ileri = []; aktif = null; metinYeri = null
        kirpModu = false; degisti = false
        tuval.requestPaint()
    }
    onSekillerChanged: tuval.requestPaint()
    onOlcChanged: tuval.requestPaint()
    Component.onCompleted: {
        yukle(yol)
        var r = Math.max(1, Screen.devicePixelRatio)
        width = Math.max(minimumWidth, Math.min(en / r + 96, Screen.desktopAvailableWidth * 0.86))
        height = Math.max(minimumHeight, Math.min(boy / r + 52 + 140, Screen.desktopAvailableHeight * 0.86))
    }

    // ── Durum / geçmiş ────────────────────────────────────────
    function anlik() { return { sekiller: sekiller, kirp: kirp } }
    function kaydetGecmis() { gecmis = gecmis.concat([anlik()]).slice(-80); ileri = []; degisti = true }
    function geriAl() {
        metinBitir()
        if (!gecmis.length) return
        ileri = ileri.concat([anlik()])
        var s = gecmis[gecmis.length - 1]
        gecmis = gecmis.slice(0, -1)
        sekiller = s.sekiller; kirp = s.kirp; degisti = true
        tuval.requestPaint()
    }
    function yinele() {
        if (!ileri.length) return
        gecmis = gecmis.concat([anlik()])
        var s = ileri[ileri.length - 1]
        ileri = ileri.slice(0, -1)
        sekiller = s.sekiller; kirp = s.kirp; degisti = true
        tuval.requestPaint()
    }
    function ekle(s) { kaydetGecmis(); sekiller = sekiller.concat([s]); tuval.requestPaint() }
    function kalinlik() {
        var k = [3, 5, 9][kalinlikSira] / olc
        return arac === "fosforlu" ? k * 3.6 : k
    }
    function yaziBoyutu() { return [16, 24, 36][kalinlikSira] / olc }
    function aracSec(a) {
        metinBitir()
        if (kirpModu) kirpVazgec()
        arac = a
    }
    function goster(m) { bildiri = m; bildiriSayac.restart() }

    // ── Metin ─────────────────────────────────────────────────
    function metinBitir() {
        if (!metinYeri) return
        var t = metinGirdi.text.trim()
        if (t !== "") ekle({ tur: "metin", renk: renk, boyut: metinYeri.boyut, noktalar: [metinYeri.x, metinYeri.y], metin: metinGirdi.text })
        metinYeri = null
        metinGirdi.text = ""
    }

    // ── Kırpma ────────────────────────────────────────────────
    function kirpAc() {
        metinBitir()
        taslak = kirp ? { x: kirp.x, y: kirp.y, en: kirp.en, boy: kirp.boy } : { x: 0, y: 0, en: en, boy: boy }
        kirpModu = true
    }
    function kirpUygula() {
        var t = taslak
        kirpModu = false
        if (!t || t.en < 4 || t.boy < 4) return
        kaydetGecmis()
        kirp = (t.x <= 0 && t.y <= 0 && t.en >= en && t.boy >= boy) ? null
             : { x: Math.round(t.x), y: Math.round(t.y), en: Math.round(t.en), boy: Math.round(t.boy) }
    }
    function kirpVazgec() { kirpModu = false; taslak = null }

    // ── Dışa aktar ────────────────────────────────────────────
    function disaAktar(hedef, panoya) {
        metinBitir()
        return Ekran.duzenKaydet(hedef, JSON.stringify(sekiller), kirp, panoya)
    }
    function kopyala() { if (disaAktar("", true)) goster("Panoya kopyalandı") }
    function kaydet() {
        if (disaAktar(yol, true)) { degisti = false; goster("Kaydedildi ve panoya kopyalandı") }
        else goster("Kaydedilemedi")
    }

    // macOS Ekran Resmi gibi: pencere kapanınca yapılan çizimler resme kaydedilir (kaybolmaz)
    onClosing: if (degisti) disaAktar(yol, false)
    Shortcut { sequences: [StandardKey.Undo]; onActivated: d.geriAl() }
    Shortcut { sequences: [StandardKey.Redo, "Ctrl+Y"]; onActivated: d.yinele() }
    Shortcut { sequences: [StandardKey.Copy]; enabled: !d.metinYeri; onActivated: d.kopyala() }
    Shortcut { sequences: [StandardKey.Save]; onActivated: d.kaydet() }
    Shortcut { sequence: "Esc"; onActivated: { if (d.metinYeri) { d.metinYeri = null; metinGirdi.text = "" } else if (d.kirpModu) d.kirpVazgec() } }
    Shortcut { sequences: ["Return", "Enter"]; enabled: d.kirpModu; onActivated: d.kirpUygula() }

    // ── Başlık çubuğu araçları ────────────────────────────────
    component Arac: Rectangle {
        id: a
        property int kod
        property string aciklama
        property bool secili: false
        property bool etkin: true
        signal tik
        width: 34; height: 30; radius: 7
        opacity: etkin ? 1 : 0.35
        color: secili ? Tema.secimSoluk : (am.containsMouse && etkin ? Tema.uzerinde : "transparent")
        Simge { anchors.centerIn: parent; kod: a.kod; boyut: 18; color: a.secili ? Tema.vurgu : Tema.metin2 }
        MouseArea { id: am; anchors.fill: parent; hoverEnabled: true; enabled: a.etkin; onClicked: a.tik() }
        Rectangle {
            visible: am.containsMouse
            z: 10
            y: parent.height + 6; anchors.horizontalCenter: parent.horizontalCenter
            width: ai.implicitWidth + 14; height: 22; radius: 5
            color: Tema.koyu ? "#F0444448" : "#F01D1D1F"
            Text { id: ai; anchors.centerIn: parent; text: a.aciklama; color: "white"; font.family: Tema.yazi; font.pixelSize: 11 }
        }
    }
    component Ayrac: Rectangle { width: 1; height: 20; color: Tema.cizgi; anchors.verticalCenter: parent.verticalCenter }

    solAraclar: [
        Arac { kod: 0xF0CB6; aciklama: "Kalem"; secili: d.arac === "kalem" && !d.kirpModu; onTik: d.aracSec("kalem") },
        Arac { kod: 0xF0652; aciklama: "Fosforlu kalem"; secili: d.arac === "fosforlu" && !d.kirpModu; onTik: d.aracSec("fosforlu") },
        Arac { kod: 0xF005C; aciklama: "Ok"; secili: d.arac === "ok" && !d.kirpModu; onTik: d.aracSec("ok") },
        Arac { kod: 0xF0E5F; aciklama: "Dikdörtgen"; secili: d.arac === "dikdortgen" && !d.kirpModu; onTik: d.aracSec("dikdortgen") },
        Arac { kod: 0xF0284; aciklama: "Metin"; secili: d.arac === "metin" && !d.kirpModu; onTik: d.aracSec("metin") },
        Arac { kod: 0xF019E; aciklama: "Kırp"; secili: d.kirpModu; onTik: d.kirpModu ? d.kirpVazgec() : d.kirpAc() },
        Item { width: 6; height: 1 },
        Ayrac { },
        Item { width: 6; height: 1 },
        Arac { kod: 0xF054C; aciklama: "Geri al (Ctrl+Z)"; etkin: d.gecmis.length > 0; onTik: d.geriAl() },
        Arac { kod: 0xF044E; aciklama: "Yinele (Ctrl+Y)"; etkin: d.ileri.length > 0; onTik: d.yinele() }
    ]
    araclar: [
        Arac { kod: 0xF0256; aciklama: "Klasörde göster"; anchors.verticalCenter: parent.verticalCenter; onTik: Ekran.klasoruAc(d.yol) },
        Dugme { yazi: "Kopyala"; simge: 0xF018F; anchors.verticalCenter: parent.verticalCenter; onTiklandi: d.kopyala() },
        Dugme { yazi: "Kaydet"; simge: 0xF0818; birincil: true; anchors.verticalCenter: parent.verticalCenter; onTiklandi: d.kaydet() }
    ]

    // ── Çalışma alanı ─────────────────────────────────────────
    Item {
        id: alan
        anchors.fill: parent

        Rectangle { anchors.fill: parent; color: Tema.koyu ? "#161618" : "#E9E9EC" }

        // Resim gölgesi
        Rectangle {
            x: cerceve.x - 1; y: cerceve.y; width: cerceve.width + 2; height: cerceve.height + 3
            radius: 3; color: "#33000000"
        }
        Item {
            id: cerceve
            width: Math.round(d.gor.en * d.olc); height: Math.round(d.gor.boy * d.olc)
            x: Math.round((alan.width - width) / 2)
            y: Math.round((alan.height - 84 - height) / 2) + 12
            clip: true

            Item {
                id: sahne
                x: -d.gor.x * d.olc; y: -d.gor.y * d.olc
                width: d.en * d.olc; height: d.boy * d.olc

                Image {
                    anchors.fill: parent
                    source: d.sira > 0 ? "image://ekran/dosya/" + d.sira : ""
                    smooth: true; mipmap: true; cache: false
                    fillMode: Image.Stretch
                }
                Canvas {
                    id: tuval
                    anchors.fill: parent
                    renderStrategy: Canvas.Cooperative
                    onWidthChanged: requestPaint()
                    onHeightChanged: requestPaint()
                    function yolCiz(c, n) {
                        c.beginPath()
                        c.moveTo(n[0], n[1])
                        if (n.length === 2) c.lineTo(n[0] + 0.01, n[1])
                        for (var i = 2; i < n.length - 2; i += 2)
                            c.quadraticCurveTo(n[i], n[i + 1], (n[i] + n[i + 2]) / 2, (n[i + 1] + n[i + 3]) / 2)
                        if (n.length >= 4) c.lineTo(n[n.length - 2], n[n.length - 1])
                    }
                    function ciz(c, s) {
                        var n = s.noktalar, k = s.kalinlik
                        c.globalAlpha = 1
                        c.strokeStyle = s.renk; c.fillStyle = s.renk; c.lineWidth = k
                        c.lineJoin = "round"; c.lineCap = "round"
                        if (s.tur === "kalem" || s.tur === "fosforlu") {
                            if (s.tur === "fosforlu") { c.globalAlpha = 0.38; c.lineCap = "square" }
                            yolCiz(c, n)
                            c.stroke()
                        } else if (s.tur === "ok" && n.length >= 4) {
                            var aci = Math.atan2(n[3] - n[1], n[2] - n[0]), bas = k * 3.2 + 8
                            c.beginPath()
                            c.moveTo(n[0], n[1])
                            c.lineTo(n[2] - Math.cos(aci) * bas * 0.8, n[3] - Math.sin(aci) * bas * 0.8)
                            c.stroke()
                            c.lineWidth = Math.max(1, k * 0.5)
                            c.beginPath()
                            c.moveTo(n[2], n[3])
                            c.lineTo(n[2] - bas * Math.cos(aci - 0.45), n[3] - bas * Math.sin(aci - 0.45))
                            c.lineTo(n[2] - bas * Math.cos(aci + 0.45), n[3] - bas * Math.sin(aci + 0.45))
                            c.closePath()
                            c.fill(); c.stroke()
                        } else if (s.tur === "dikdortgen" && n.length >= 4) {
                            c.beginPath()
                            c.roundedRect(Math.min(n[0], n[2]), Math.min(n[1], n[3]), Math.abs(n[2] - n[0]), Math.abs(n[3] - n[1]), k, k)
                            c.stroke()
                        }
                    }
                    onPaint: {
                        var c = getContext("2d")
                        c.reset()
                        c.save()
                        c.scale(d.olc, d.olc)
                        var l = d.aktif ? d.sekiller.concat([d.aktif]) : d.sekiller
                        for (var i = 0; i < l.length; i++) if (l[i].tur !== "metin") ciz(c, l[i])
                        c.restore()
                    }
                }
                Repeater {
                    model: d.sekiller.filter(function (s) { return s.tur === "metin" })
                    Text {
                        required property var modelData
                        x: modelData.noktalar[0] * d.olc; y: modelData.noktalar[1] * d.olc
                        text: modelData.metin
                        color: modelData.renk
                        font.family: Tema.yazi; font.weight: Font.DemiBold
                        font.pixelSize: Math.max(1, modelData.boyut * d.olc)
                    }
                }

                MouseArea {
                    id: cizim
                    anchors.fill: parent
                    enabled: !d.kirpModu
                    cursorShape: d.arac === "metin" ? Qt.IBeamCursor : Qt.CrossCursor
                    onPressed: function (o) {
                        var x = o.x / d.olc, y = o.y / d.olc
                        if (d.metinYeri) { d.metinBitir(); if (d.arac === "metin") return }
                        if (d.arac === "metin") {
                            d.metinYeri = { x: x, y: y, boyut: d.yaziBoyutu() }
                            metinGirdi.forceActiveFocus()
                            return
                        }
                        d.aktif = { tur: d.arac, renk: d.renk, kalinlik: d.kalinlik(),
                                    noktalar: (d.arac === "ok" || d.arac === "dikdortgen") ? [x, y, x, y] : [x, y] }
                        tuval.requestPaint()
                    }
                    onPositionChanged: function (o) {
                        if (!d.aktif) return
                        var x = Math.max(0, Math.min(d.en, o.x / d.olc)), y = Math.max(0, Math.min(d.boy, o.y / d.olc))
                        var n = d.aktif.noktalar
                        if (d.aktif.tur === "ok" || d.aktif.tur === "dikdortgen") { n[2] = x; n[3] = y }
                        else if (Math.abs(x - n[n.length - 2]) + Math.abs(y - n[n.length - 1]) >= 1.5 / d.olc) n.push(x, y)
                        tuval.requestPaint()
                    }
                    onReleased: {
                        var s = d.aktif
                        d.aktif = null
                        if (!s) return
                        var n = s.noktalar
                        if ((s.tur === "ok" || s.tur === "dikdortgen") && Math.abs(n[2] - n[0]) + Math.abs(n[3] - n[1]) < 4 / d.olc) {
                            tuval.requestPaint(); return
                        }
                        d.ekle(s)
                    }
                }

                // Metin girişi
                Rectangle {
                    visible: !!d.metinYeri
                    x: d.metinYeri ? d.metinYeri.x * d.olc - 6 : 0
                    y: d.metinYeri ? d.metinYeri.y * d.olc - 4 : 0
                    width: Math.max(80, metinGirdi.contentWidth + 14); height: metinGirdi.contentHeight + 8
                    color: "transparent"; radius: 4
                    border.width: 1; border.color: Tema.vurgu
                    TextInput {
                        id: metinGirdi
                        x: 6; y: 4
                        width: Math.max(60, contentWidth + 4)
                        color: d.renk
                        font.family: Tema.yazi; font.weight: Font.DemiBold
                        font.pixelSize: Math.max(1, (d.metinYeri ? d.metinYeri.boyut : 24) * d.olc)
                        selectByMouse: true
                        onAccepted: d.metinBitir()
                    }
                }

                // Kırpma taslağı
                Item {
                    id: kirpKatman
                    anchors.fill: parent
                    visible: d.kirpModu && !!d.taslak
                    readonly property real tx: d.taslak ? d.taslak.x * d.olc : 0
                    readonly property real ty: d.taslak ? d.taslak.y * d.olc : 0
                    readonly property real tw: d.taslak ? d.taslak.en * d.olc : 0
                    readonly property real th: d.taslak ? d.taslak.boy * d.olc : 0
                    Rectangle { x: 0; y: 0; width: parent.width; height: kirpKatman.ty; color: "#8C000000" }
                    Rectangle { x: 0; y: kirpKatman.ty + kirpKatman.th; width: parent.width; height: parent.height - y; color: "#8C000000" }
                    Rectangle { x: 0; y: kirpKatman.ty; width: kirpKatman.tx; height: kirpKatman.th; color: "#8C000000" }
                    Rectangle { x: kirpKatman.tx + kirpKatman.tw; y: kirpKatman.ty; width: parent.width - x; height: kirpKatman.th; color: "#8C000000" }
                    Rectangle {
                        x: kirpKatman.tx; y: kirpKatman.ty; width: kirpKatman.tw; height: kirpKatman.th
                        color: "transparent"; border.width: 1; border.color: "white"
                        // Üçte bir kılavuz çizgileri
                        Repeater {
                            model: 2
                            Rectangle { required property int index; x: parent.width * (index + 1) / 3; width: 1; height: parent.height; color: "#59FFFFFF" }
                        }
                        Repeater {
                            model: 2
                            Rectangle { required property int index; y: parent.height * (index + 1) / 3; height: 1; width: parent.width; color: "#59FFFFFF" }
                        }
                    }
                    // Köşe tutamakları (L biçiminde)
                    Repeater {
                        model: [[0, 0], [1, 0], [0, 1], [1, 1]]
                        Item {
                            required property var modelData
                            x: kirpKatman.tx + kirpKatman.tw * modelData[0] - 3
                            y: kirpKatman.ty + kirpKatman.th * modelData[1] - 3
                            Rectangle { x: modelData[0] ? -15 : 0; width: 18; height: 4; radius: 2; color: "white" }
                            Rectangle { y: modelData[1] ? -15 : 0; width: 4; height: 18; radius: 2; color: "white" }
                        }
                    }
                    MouseArea {
                        anchors.fill: parent
                        property string tut: ""
                        property point bas
                        property var basT
                        function bul(x, y) {
                            var e = 14, k = kirpKatman
                            var sol = Math.abs(x - k.tx) < e, sag = Math.abs(x - k.tx - k.tw) < e
                            var ust = Math.abs(y - k.ty) < e, alt = Math.abs(y - k.ty - k.th) < e
                            if (ust && sol) return "kb"; if (ust && sag) return "kd"
                            if (alt && sol) return "gb"; if (alt && sag) return "gd"
                            var icX = x > k.tx && x < k.tx + k.tw, icY = y > k.ty && y < k.ty + k.th
                            if (ust && icX) return "k"; if (alt && icX) return "g"
                            if (sol && icY) return "b"; if (sag && icY) return "d"
                            if (icX && icY) return "tasi"
                            return "yeni"
                        }
                        hoverEnabled: true
                        cursorShape: {
                            var t = pressed ? tut : bul(mouseX, mouseY)
                            return t === "tasi" ? Qt.SizeAllCursor : (t === "k" || t === "g") ? Qt.SizeVerCursor
                                 : (t === "b" || t === "d") ? Qt.SizeHorCursor : (t === "kb" || t === "gd") ? Qt.SizeFDiagCursor
                                 : (t === "kd" || t === "gb") ? Qt.SizeBDiagCursor : Qt.CrossCursor
                        }
                        onPressed: function (o) { tut = bul(o.x, o.y); bas = Qt.point(o.x / d.olc, o.y / d.olc); basT = d.taslak }
                        onPositionChanged: function (o) {
                            if (!pressed) return
                            var x = Math.max(0, Math.min(d.en, o.x / d.olc)), y = Math.max(0, Math.min(d.boy, o.y / d.olc))
                            var s = basT, dx = x - bas.x, dy = y - bas.y
                            if (tut === "yeni") {
                                d.taslak = { x: Math.min(bas.x, x), y: Math.min(bas.y, y), en: Math.abs(x - bas.x), boy: Math.abs(y - bas.y) }
                            } else if (tut === "tasi") {
                                d.taslak = { x: Math.max(0, Math.min(d.en - s.en, s.x + dx)), y: Math.max(0, Math.min(d.boy - s.boy, s.y + dy)), en: s.en, boy: s.boy }
                            } else {
                                var l = s.x, t = s.y, r = s.x + s.en, a = s.y + s.boy
                                if (tut.indexOf("b") >= 0) l = Math.min(r - 8, l + dx)
                                if (tut.indexOf("d") >= 0) r = Math.max(l + 8, r + dx)
                                if (tut.indexOf("k") >= 0) t = Math.min(a - 8, t + dy)
                                if (tut.indexOf("g") >= 0) a = Math.max(t + 8, a + dy)
                                d.taslak = { x: Math.max(0, l), y: Math.max(0, t), en: Math.min(d.en, r) - Math.max(0, l), boy: Math.min(d.boy, a) - Math.max(0, t) }
                            }
                        }
                    }
                }
            }
        }

        // Bildiri ("Panoya kopyalandı")
        Rectangle {
            anchors.horizontalCenter: parent.horizontalCenter
            y: 14
            width: bildiriYazi.implicitWidth + 36; height: 32; radius: 16
            color: Tema.koyu ? "#F0333336" : "#F01D1D1F"
            opacity: d.bildiri !== "" ? 1 : 0
            visible: opacity > 0
            Behavior on opacity { NumberAnimation { duration: 180 } }
            Row {
                anchors.centerIn: parent; spacing: 8
                Simge { kod: 0xF012C; boyut: 16; color: Tema.yesil; anchors.verticalCenter: parent.verticalCenter }
                Text { id: bildiriYazi; text: d.bildiri; color: "white"; font.family: Tema.yazi; font.pixelSize: 13; font.weight: Font.Medium
                       anchors.verticalCenter: parent.verticalCenter }
            }
        }
        Timer { id: bildiriSayac; interval: 1800; onTriggered: d.bildiri = "" }

        // Alt çubuk: renk, kalınlık, boyut  |  kırpmada: Vazgeç / Uygula
        Rectangle {
            id: altCubuk
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.bottom: parent.bottom; anchors.bottomMargin: 18
            width: altSatir.implicitWidth + 24; height: 46; radius: 14
            color: Tema.koyu ? "#F22B2B2E" : "#FAFFFFFF"
            border.width: 1; border.color: Tema.koyu ? "#30FFFFFF" : "#1A000000"
            Rectangle { z: -1; anchors.fill: parent; anchors.topMargin: 3; anchors.bottomMargin: -4; radius: parent.radius + 1; color: "#24000000" }

            Row {
                id: altSatir
                anchors.centerIn: parent
                spacing: 6

                Repeater {
                    model: d.kirpModu ? [] : d.renkler
                    Item {
                        required property var modelData
                        width: 28; height: 28
                        anchors.verticalCenter: parent.verticalCenter
                        Rectangle {
                            anchors.centerIn: parent
                            width: 26; height: 26; radius: 13
                            color: "transparent"
                            border.width: 2; border.color: d.renk === modelData ? Tema.vurgu : "transparent"
                        }
                        Rectangle {
                            anchors.centerIn: parent
                            width: 18; height: 18; radius: 9
                            color: modelData
                            border.width: 1; border.color: Tema.koyu ? "#40FFFFFF" : "#26000000"
                        }
                        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                    onClicked: { d.renk = modelData; if (d.metinYeri) metinGirdi.forceActiveFocus() } }
                    }
                }
                Rectangle { visible: !d.kirpModu; width: 1; height: 22; color: Tema.cizgi; anchors.verticalCenter: parent.verticalCenter }
                Repeater {
                    model: d.kirpModu ? [] : [0, 1, 2]
                    Rectangle {
                        required property int modelData
                        width: 30; height: 30; radius: 8
                        anchors.verticalCenter: parent.verticalCenter
                        color: d.kalinlikSira === modelData ? Tema.secimSoluk : (km.containsMouse ? Tema.uzerinde : "transparent")
                        Rectangle {
                            anchors.centerIn: parent
                            width: [5, 8, 12][modelData]; height: width; radius: width / 2
                            color: d.kalinlikSira === modelData ? Tema.vurgu : Tema.metin2
                        }
                        MouseArea { id: km; anchors.fill: parent; hoverEnabled: true; onClicked: d.kalinlikSira = modelData }
                    }
                }
                Rectangle { visible: !d.kirpModu; width: 1; height: 22; color: Tema.cizgi; anchors.verticalCenter: parent.verticalCenter }
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    leftPadding: 4; rightPadding: 4
                    text: {
                        var r = d.kirpModu && d.taslak ? d.taslak : (d.kirp || { en: d.en, boy: d.boy })
                        return (d.kirpModu ? "Kırp  " : "") + Math.round(r.en) + " × " + Math.round(r.boy)
                    }
                    color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 12; font.weight: Font.Medium
                    font.features: { "tnum": 1 }
                }
                Dugme { visible: d.kirpModu; yazi: "Vazgeç"; anchors.verticalCenter: parent.verticalCenter; onTiklandi: d.kirpVazgec() }
                Dugme { visible: d.kirpModu; yazi: "Kırp"; simge: 0xF012C; birincil: true; anchors.verticalCenter: parent.verticalCenter
                        onTiklandi: d.kirpUygula() }
            }
        }
    }
}
