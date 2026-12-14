import QtQuick
import QtQuick.Controls.Basic as C
import Angora

// Aygıt ayrıntıları (basılı tutunca açılır): parlaklık ve renk, termostat, perde, kilit, medya, algılayıcı geçmişi…
C.Popup {
    id: a
    property string kimlik: ""
    property var d: ({})
    property var iletisim: null            // Ana.qml'deki Iletisim (onay soruları)
    property var gecmis: []
    property bool gecmisYukleniyor: false
    property string renkSekmesi: "beyaz"

    function goster(k) {
        kimlik = k
        tazele()
        gecmis = []
        renkSekmesi = d.renkModu === "hs" || d.renkModu === "xy" || d.renkModu === "rgb" ? "renk" : "beyaz"
        if (d.tur === "sensor") { gecmisYukleniyor = true; Ev.gecmis(k, 24) }
        open()
    }
    function tazele() { d = Ev.karo(kimlik) }
    Connections { target: Ev
        function onKarolarDegisti(l) { if (a.opened && (l.length === 0 || l.indexOf(a.kimlik) >= 0)) a.tazele() }
        function onGecmisHazir(k, l) { if (k === a.kimlik) { a.gecmis = l; a.gecmisYukleniyor = false } } }

    readonly property bool genis: d.tur === "kamera" || d.tur === "medya"
    modal: true; dim: true
    padding: 0
    width: d.tur === "kamera" ? Math.min(parent ? parent.width - 60 : 720, 760) : d.tur === "isik" && (d.renkli || d.sicaklikli) ? 548 : 440
    height: Math.min(govde.implicitHeight, parent ? parent.height - 40 : 700)
    x: parent ? (parent.width - width) / 2 : 0
    y: parent ? Math.max(20, (parent.height - height) / 2) : 40
    closePolicy: C.Popup.CloseOnEscape | C.Popup.CloseOnPressOutside
    C.Overlay.modal: Rectangle { color: Tema.koyu ? "#70000000" : "#40000000" }
    enter: Transition { NumberAnimation { property: "scale"; from: 0.94; to: 1; duration: 200; easing.type: Easing.OutCubic }
                        NumberAnimation { property: "opacity"; from: 0; to: 1; duration: 160 } }
    exit: Transition { NumberAnimation { property: "opacity"; from: 1; to: 0; duration: 120 } }
    background: Rectangle { radius: 22; color: Tema.koyu ? "#F01C1C1E" : "#F7F7F9"; border.color: Tema.koyu ? "#22FFFFFF" : "#14000000" }

    // ── Yardımcılar ───────────────────────────────────────────
    function sayi(v) { return v === undefined || v === null ? "" : (Math.round(v * 10) / 10).toString().replace(".", ",") }
    function once(sn) {
        if (!sn) return ""
        var f = Date.now() / 1000 - sn
        if (f < 60) return "az önce"
        if (f < 3600) return Math.floor(f / 60) + " dk önce"
        if (f < 86400) return Math.floor(f / 3600) + " sa önce"
        return Math.floor(f / 86400) + " gün önce"
    }
    function kelvinRenk(k) {
        var t = k / 100, r, g, b
        if (t <= 66) { r = 255; g = 99.47 * Math.log(t) - 161.12; b = t <= 19 ? 0 : 138.52 * Math.log(t - 10) - 305.04 }
        else { r = 329.7 * Math.pow(t - 60, -0.1332); g = 288.12 * Math.pow(t - 60, -0.0755); b = 255 }
        function s(v) { return Math.max(0, Math.min(255, v)) / 255 }
        return Qt.rgba(s(r), s(g), s(b), 1)
    }
    function hsv(h, s) { return Qt.hsva((h % 360) / 360, s, 1, 1) }
    function sor(baslik, metin, onay, fn, sec) { if (a.iletisim) a.iletisim.soru(baslik, metin, onay, fn, sec || {}); else fn("") }
    function kilitDegistir() {
        if (!d.acik) {
            a.sor("“" + d.tamAd + "” kilidi açılsın mı?", d.kodlu ? "Kilidin kodunu girin." : "Kapı kilitsiz kalacak.", "Kilidi Aç",
                  function (kod) { Ev.kilit(a.kimlik, false, kod || "") }, { alan: !!d.kodlu, parola: true })
        } else Ev.kilit(a.kimlik, true, "")
    }
    function perdeAc() {
        if (d.sinif === "garage" || d.sinif === "gate")
            a.sor("“" + d.tamAd + "” açılsın mı?", "", "Aç", function () { Ev.perde(a.kimlik, "ac") })
        else Ev.perde(a.kimlik, "ac")
    }

    // ── Ortak parçalar ────────────────────────────────────────
    component YuvarlakDugme: Column {
        id: yd
        property int kod
        property string yazi
        property bool secili: false
        property color renk: Tema.vurgu
        property int boyut: 54
        signal tiklandi
        spacing: 6
        width: Math.max(boyut, yt.implicitWidth)
        Rectangle {
            anchors.horizontalCenter: parent.horizontalCenter
            width: yd.boyut; height: yd.boyut; radius: yd.boyut / 2
            color: yd.secili ? yd.renk : (Tema.koyu ? "#3A3A3C" : "#E3E3E8")
            scale: ydm.pressed ? 0.93 : 1
            Behavior on scale { NumberAnimation { duration: 120 } }
            Behavior on color { ColorAnimation { duration: 160 } }
            Simge { anchors.centerIn: parent; kod: yd.kod; boyut: yd.boyut * 0.44; color: yd.secili ? "white" : Tema.metin }
            MouseArea { id: ydm; anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: yd.tiklandi() }
        }
        Text { id: yt; anchors.horizontalCenter: parent.horizontalCenter; visible: yd.yazi !== ""; text: yd.yazi
               color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 11 }
    }
    component BuyukDeger: Text {
        anchors.horizontalCenter: parent ? parent.horizontalCenter : undefined
        color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 30; font.weight: Font.Bold
    }
    component Renkcik: Rectangle {
        id: rc
        property color renk
        property bool secili: false
        signal tiklandi
        width: 34; height: 34; radius: 17
        color: renk
        border.width: secili ? 3 : 1
        border.color: secili ? (Tema.koyu ? "white" : "#1D1D1F") : "#26000000"
        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: rc.tiklandi() }
    }

    // İçerik pencereye sığmazsa kaydırılır
    contentItem: Flickable {
        contentWidth: width
        contentHeight: govde.implicitHeight
        clip: true
        interactive: contentHeight > height
        boundsBehavior: Flickable.StopAtBounds
        C.ScrollBar.vertical: C.ScrollBar { policy: parent.contentHeight > parent.height ? C.ScrollBar.AsNeeded : C.ScrollBar.AlwaysOff }
    Column {
        id: govde
        padding: 22
        spacing: 18
        width: a.width

        // Başlık
        Item {
            width: govde.width - 44; height: 44
            Rectangle {
                id: bsimge; width: 44; height: 44; radius: 22
                color: a.d.acik ? (a.d.renk || "#FFCC00") : (Tema.koyu ? "#3A3A3C" : "#E3E3E8")
                Simge { anchors.centerIn: parent; kod: a.d.simge || 0; boyut: 23
                        color: a.d.acik ? ((0.299 * bsimge.color.r + 0.587 * bsimge.color.g + 0.114 * bsimge.color.b) > 0.62 ? "#3D3000" : "white") : Tema.metin2 }
            }
            Column {
                anchors.left: bsimge.right; anchors.leftMargin: 12; anchors.right: bsag.left; anchors.rightMargin: 8
                anchors.verticalCenter: parent.verticalCenter
                Text { width: parent.width; text: a.d.ad || ""; elide: Text.ElideRight; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 17; font.weight: Font.Bold }
                Text { width: parent.width; elide: Text.ElideRight; color: a.d.yanitYok ? Tema.kirmizi : Tema.metin2; font.family: Tema.yazi; font.pixelSize: 12
                       text: (a.d.odaAd ? a.d.odaAd + " · " : "") + (a.d.durumYazi || "") }
            }
            Row {
                id: bsag; anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; spacing: 4
                SimgeDugme { kod: Ev.favoriMi(a.kimlik) ? Ev.ik.yildiz : Ev.ik.yildizCizgi; boyut: 19; width: 32; height: 32; radius: 16
                             secili: Ev.favoriMi(a.kimlik)
                             onTiklandi: { Ev.favori(a.kimlik, !Ev.favoriMi(a.kimlik)); secili = Ev.favoriMi(a.kimlik); kod = secili ? Ev.ik.yildiz : Ev.ik.yildizCizgi } }
                Rectangle { width: 30; height: 30; radius: 15; color: Tema.koyu ? "#3A3A3C" : "#E3E3E8"
                            Simge { anchors.centerIn: parent; kod: Ev.ik.kapat; boyut: 16; color: Tema.metin2 }
                            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: a.close() } }
            }
        }

        Text {
            visible: !!a.d.yanitYok
            width: govde.width - 44; wrapMode: Text.WordWrap; horizontalAlignment: Text.AlignHCenter
            text: "Bu aygıt şu an Home Assistant'a yanıt vermiyor. Aygıtın açık ve ağa bağlı olduğundan emin olun."
            color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 13
        }

        Loader {
            width: govde.width - 44
            active: a.opened || a.visible
            sourceComponent: ({ isik: isikC, anahtar: anahtarC, fan: fanC, iklim: iklimC, perde: perdeC, kilit: kilitC, medya: medyaC,
                                sensor: sensorC, ikili: ikiliC, supurge: supurgeC, alarm: alarmC, kamera: kameraC, nem: nemC,
                                vana: vanaC, otomasyon: otomasyonC, sahne: sahneC, betik: sahneC, dugme: sahneC })[a.d.tur] || digerC
        }
        // Aygıtın geldiği tümleştirme: resmî marka simgesi, adı, üretici ve model
        Rectangle {
            visible: !!(a.d.markaAd || a.d.uretici)
            width: govde.width - 44; height: 54; radius: 12
            color: Tema.koyu ? "#2C2C2E" : "#ECECF0"
            Rectangle {
                id: mz; x: 10; anchors.verticalCenter: parent.verticalCenter
                width: 34; height: 34; radius: 9
                color: "white"                  // marka simgeleri açık zemin için çizilmiştir
                border.color: Tema.koyu ? "transparent" : "#14000000"
                MarkaSimge { koyu: false; yedekRenk: "#6E6E73"; anchors.centerIn: parent; width: 24; height: 24; alan: a.d.marka || ""; yedekSimge: a.d.simge || 0 }
            }
            Column {
                anchors.left: mz.right; anchors.leftMargin: 11; anchors.right: parent.right; anchors.rightMargin: 12
                anchors.verticalCenter: parent.verticalCenter; spacing: 1
                Text { width: parent.width; elide: Text.ElideRight; text: a.d.markaAd || a.d.uretici || ""
                       color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 13; font.weight: Font.DemiBold }
                Text { width: parent.width; elide: Text.ElideRight; visible: !!a.d.markaAd && !!a.d.uretici; text: a.d.uretici || ""
                       color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 11 }
            }
        }
    }
    }

    // ── Işık: solda büyük parlaklık kaydırıcısı, sağda renk / renk sıcaklığı ──
    Component {
        id: isikC
        Row {
            id: ir
            readonly property bool renkVar: !!a.d.renkli || !!a.d.sicaklikli
            readonly property bool renkSekmesinde: !!a.d.renkli && (a.renkSekmesi === "renk" || !a.d.sicaklikli)
            spacing: renkVar ? 28 : 0
            Column {
                width: ir.renkVar ? 130 : (parent ? parent.width : 400)
                spacing: 14
                BuyukDeger { text: a.d.acik ? (a.d.kisilebilir ? "%" + Math.max(1, Math.round(a.d.parlaklik * 100)) : "Açık") : "Kapalı" }
                BuyukKaydirici {
                    visible: !!a.d.kisilebilir
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: 112; height: 290
                    deger: a.d.acik ? a.d.parlaklik : 0
                    renk: a.d.renk || "#FFCC00"
                    simgeRenk: (0.299 * renk.r + 0.587 * renk.g + 0.114 * renk.b) > 0.62 ? "#3D3000" : "white"
                    simge: a.d.simge || 0
                    etkin: !a.d.yanitYok
                    onSurukleniyor: (v) => Ev.parlaklik(a.kimlik, v)
                }
                YuvarlakDugme {
                    visible: !a.d.kisilebilir
                    anchors.horizontalCenter: parent.horizontalCenter
                    boyut: 120; kod: a.d.simge || Ev.ik.ampul; secili: !!a.d.acik; renk: a.d.renk || "#FFCC00"
                    onTiklandi: Ev.dokun(a.kimlik)
                }
            }
            Column {
                visible: ir.renkVar
                width: 300
                spacing: 16
                anchors.verticalCenter: parent.verticalCenter
                Sekmeler {
                    visible: !!a.d.renkli && !!a.d.sicaklikli
                    anchors.horizontalCenter: parent.horizontalCenter
                    secenekler: ["Beyaz", "Renk"]
                    secili: a.renkSekmesi === "renk" ? 1 : 0
                    onSecildi: (i) => a.renkSekmesi = i === 1 ? "renk" : "beyaz"
                }
                // Renk sıcaklığı: sıcaktan soğuğa degrade çubuk ve hazır tonlar
                Item {
                    visible: !ir.renkSekmesinde
                    width: parent.width; height: 220
                    Rectangle {
                        id: kcubuk
                        anchors.horizontalCenter: parent.horizontalCenter
                        width: 220; height: 220; radius: 110
                        gradient: Gradient {
                            GradientStop { position: 0; color: a.kelvinRenk(a.d.maxKelvin || 6500) }
                            GradientStop { position: 0.5; color: a.kelvinRenk(((a.d.minKelvin || 2000) + (a.d.maxKelvin || 6500)) / 2) }
                            GradientStop { position: 1; color: a.kelvinRenk(a.d.minKelvin || 2000) } }
                        border.color: "#1A000000"
                        Rectangle {
                            readonly property real o: a.d.kelvin ? Math.max(0, Math.min(1, (a.d.kelvin - a.d.minKelvin) / Math.max(1, a.d.maxKelvin - a.d.minKelvin))) : 0.5
                            anchors.horizontalCenter: parent.horizontalCenter
                            y: (1 - o) * (parent.height - height)
                            width: 30; height: 30; radius: 15; color: "transparent"; border.width: 3; border.color: "white"
                            visible: a.d.renkModu === "color_temp" || !a.d.renkli
                        }
                        MouseArea {
                            anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                            function sec(m) { var o = Math.max(0, Math.min(1, 1 - m.y / height)); Ev.renkSicakligi(a.kimlik, Math.round((a.d.minKelvin + o * (a.d.maxKelvin - a.d.minKelvin)) / 50) * 50) }
                            onPressed: (m) => sec(m); onPositionChanged: (m) => { if (pressed) sec(m) }
                        }
                    }
                }
                Row {
                    visible: !ir.renkSekmesinde
                    anchors.horizontalCenter: parent.horizontalCenter; spacing: 10
                    Repeater {
                        model: [2200, 2700, 3000, 4000, 5000, 6500].filter(function (k) { return k >= (a.d.minKelvin || 2000) - 1 && k <= (a.d.maxKelvin || 6500) + 1 })
                        Renkcik { required property int modelData; renk: a.kelvinRenk(modelData)
                                  secili: a.d.renkModu === "color_temp" && Math.abs((a.d.kelvin || 0) - modelData) < 120
                                  onTiklandi: Ev.renkSicakligi(a.kimlik, modelData) }
                    }
                }
                RenkCarki {
                    visible: ir.renkSekmesinde
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: 220; height: 220
                    ton: a.d.ton || 0; doygunluk: a.d.renkModu === "color_temp" ? 0 : (a.d.doygunluk || 0)
                    onSecildi: (t, s) => Ev.renk(a.kimlik, t, s)
                }
                Row {
                    visible: ir.renkSekmesinde
                    anchors.horizontalCenter: parent.horizontalCenter; spacing: 8
                    Repeater {
                        model: [[0, 1], [28, 1], [50, 1], [120, 0.85], [195, 1], [235, 0.9], [285, 0.85]]
                        Renkcik { required property var modelData; renk: a.hsv(modelData[0], modelData[1])
                                  secili: (a.d.renkModu === "hs" || a.d.renkModu === "xy" || a.d.renkModu === "rgb") && Math.abs((a.d.ton || 0) - modelData[0]) < 6 && Math.abs((a.d.doygunluk || 0) - modelData[1]) < 0.08
                                  onTiklandi: Ev.renk(a.kimlik, modelData[0], modelData[1]) }
                    }
                }
            }
        }
    }

    // ── Anahtar / priz ────────────────────────────────────────
    Component {
        id: anahtarC
        Column {
            spacing: 14
            YuvarlakDugme { anchors.horizontalCenter: parent.horizontalCenter; boyut: 132; kod: Ev.ik.guc; secili: !!a.d.acik; renk: a.d.renk || "#30D158"
                            onTiklandi: Ev.dokun(a.kimlik) }
            BuyukDeger { text: a.d.acik ? "Açık" : "Kapalı"; font.pixelSize: 20 }
        }
    }

    // ── Fan ───────────────────────────────────────────────────
    Component {
        id: fanC
        Column {
            spacing: 18
            BuyukDeger { text: a.d.acik ? (a.d.hizli ? "%" + (a.d.yuzde || 0) : "Açık") : "Kapalı" }
            BuyukKaydirici {
                visible: !!a.d.hizli
                anchors.horizontalCenter: parent.horizontalCenter
                deger: a.d.acik ? (a.d.yuzde || 0) / 100 : 0
                adim: (a.d.adim || 1) / 100
                renk: "#64D2FF"; simgeRenk: "#00344A"; simge: Ev.ik.fan
                onSurukleniyor: (v) => Ev.fanHizi(a.kimlik, Math.round(v * 100))
            }
            YuvarlakDugme { visible: !a.d.hizli; anchors.horizontalCenter: parent.horizontalCenter; boyut: 120; kod: Ev.ik.fan; secili: !!a.d.acik
                            renk: "#64D2FF"; onTiklandi: Ev.dokun(a.kimlik) }
            Rectangle {
                visible: a.d.salinim !== undefined && a.d.salinim !== null
                width: parent.width; height: 46; radius: 12; color: Tema.koyu ? "#2C2C2E" : "#FFFFFF"
                Row { x: 14; anchors.verticalCenter: parent.verticalCenter; spacing: 10
                    Simge { kod: Ev.ik.salinim; boyut: 18; color: Tema.metin2 }
                    Text { text: "Salınım"; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 14 } }
                Anahtar { anchors.right: parent.right; anchors.rightMargin: 14; anchors.verticalCenter: parent.verticalCenter
                          acik: !!a.d.salinim; onDegisti: (v) => Ev.salinim(a.kimlik, v) }
            }
        }
    }

    // ── İklim (termostat, sıcak su) ───────────────────────────
    Component {
        id: iklimC
        Column {
            id: ik
            spacing: 16
            readonly property bool aralikli: a.d.mod === "heat_cool" && a.d.hedef === null && a.d.hedefAlt !== null && a.d.hedefAlt !== undefined
            readonly property bool hedefVar: a.d.hedef !== null && a.d.hedef !== undefined
            Row {
                anchors.horizontalCenter: parent.horizontalCenter; spacing: 14
            YuvarlakDugme { anchors.verticalCenter: parent.verticalCenter; boyut: 40; kod: Tema.i.eksi; visible: !ik.aralikli && a.d.mod !== "off"
                            enabled: ik.hedefVar; opacity: enabled ? 1 : 0.35
                            onTiklandi: Ev.hedefSicaklik(a.kimlik, Math.max(a.d.enAz, a.d.hedef - (a.d.adim || 0.5))) }
            Termostat {
                width: 250; height: 250
                hedef: ik.aralikli ? (typeof a.d.hedefUst === "number" ? a.d.hedefUst : NaN) : (ik.hedefVar ? a.d.hedef : NaN)
                simdiki: a.d.sicaklik !== null && a.d.sicaklik !== undefined ? a.d.sicaklik : NaN
                enAz: a.d.enAz || 7; enCok: a.d.enCok || 35; adim: a.d.adim || 0.5
                renk: a.d.renk || "#FF9F0A"
                kapali: a.d.mod === "off" || ik.aralikli
                ustYazi: ik.aralikli ? "Şu an" : ({ heating: "Isıtılıyor", cooling: "Soğutuluyor", idle: "Hedef", drying: "Nem alınıyor", fan: "Fan" })[a.d.eylem] || "Hedef"
                altYazi: ik.aralikli ? "" : (a.d.sicaklik !== null && a.d.sicaklik !== undefined ? "Şu an " + a.sayi(a.d.sicaklik) + "°" : "")
                onDegisti: (v) => Ev.hedefSicaklik(a.kimlik, v)
            }
            YuvarlakDugme { anchors.verticalCenter: parent.verticalCenter; boyut: 40; kod: Tema.i.arti; visible: !ik.aralikli && a.d.mod !== "off"
                            enabled: ik.hedefVar; opacity: enabled ? 1 : 0.35
                            onTiklandi: Ev.hedefSicaklik(a.kimlik, Math.min(a.d.enCok, a.d.hedef + (a.d.adim || 0.5))) }
            }
            // Isıtma-soğutma aralığı
            Repeater {
                model: ik.aralikli ? [["En düşük", "hedefAlt"], ["En yüksek", "hedefUst"]] : []
                Rectangle {
                    required property var modelData
                    width: ik.width; height: 46; radius: 12; color: Tema.koyu ? "#2C2C2E" : "#FFFFFF"
                    Text { x: 14; anchors.verticalCenter: parent.verticalCenter; text: modelData[0]; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 14 }
                    Row { anchors.right: parent.right; anchors.rightMargin: 10; anchors.verticalCenter: parent.verticalCenter; spacing: 10
                        SimgeDugme { kod: Tema.i.eksi; onTiklandi: { var alt = a.d.hedefAlt, ust = a.d.hedefUst, s = a.d.adim || 0.5
                                     if (modelData[1] === "hedefAlt") alt -= s; else ust = Math.max(alt + s, ust - s); Ev.hedefAraligi(a.kimlik, alt, ust) } }
                        Text { text: a.sayi(a.d[modelData[1]]) + "°"; width: 54; horizontalAlignment: Text.AlignHCenter; anchors.verticalCenter: parent.verticalCenter
                               color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 16; font.weight: Font.DemiBold }
                        SimgeDugme { kod: Tema.i.arti; onTiklandi: { var alt = a.d.hedefAlt, ust = a.d.hedefUst, s = a.d.adim || 0.5
                                     if (modelData[1] === "hedefAlt") alt = Math.min(ust - s, alt + s); else ust += s; Ev.hedefAraligi(a.kimlik, alt, ust) } } }
                }
            }
            Row {
                spacing: 8
                anchors.horizontalCenter: parent.horizontalCenter
                Repeater {
                    model: (a.d.modlar || [])
                    YuvarlakDugme {
                        required property string modelData
                        boyut: 42
                        kod: ({ off: Ev.ik.guc, heat: Ev.ik.ates, cool: Ev.ik.kar, heat_cool: Ev.ik.otomatik, auto: Ev.ik.otomatik, dry: Ev.ik.nem,
                                fan_only: Ev.ik.fan, eco: Ev.ik.yaprak, electric: Ev.ik.ates, gas: Ev.ik.ates, heat_pump: Ev.ik.isi,
                                high_demand: Ev.ik.ates, performance: Ev.ik.ates })[modelData] || Ev.ik.termostat
                        yazi: ({ off: "Kapalı", heat: "Isıtma", cool: "Soğutma", heat_cool: "Otomatik", auto: "Otomatik", dry: "Nem Alma",
                                 fan_only: "Fan", eco: "Eko", electric: "Elektrik", gas: "Gaz", heat_pump: "Isı Pompası",
                                 high_demand: "Yüksek", performance: "Performans" })[modelData] || modelData
                        secili: a.d.mod === modelData
                        renk: modelData === "cool" ? "#64D2FF" : modelData === "off" ? "#8E8E93" : modelData === "dry" || modelData === "fan_only" || modelData === "eco" ? "#30D158" : "#FF9F0A"
                        onTiklandi: Ev.iklimModu(a.kimlik, modelData)
                    }
                }
            }
            Text {
                visible: a.d.nem !== null && a.d.nem !== undefined
                anchors.horizontalCenter: parent.horizontalCenter
                text: "İç nem %" + a.sayi(a.d.nem); color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 13
            }
        }
    }

    // ── Perde / panjur / garaj ───────────────────────────────
    Component {
        id: perdeC
        Column {
            spacing: 18
            BuyukDeger { text: a.d.konumlu ? (a.d.konum > 0 ? "%" + a.d.konum + " açık" : "Kapalı") : (a.d.durumYazi || "") }
            BuyukKaydirici {
                visible: !!a.d.konumlu
                anchors.horizontalCenter: parent.horizontalCenter
                deger: (a.d.konum || 0) / 100
                renk: "#0A84FF"; simgeRenk: "white"; simge: a.d.simge || 0
                onSurukleniyor: (v) => Ev.perdeKonumu(a.kimlik, Math.round(v * 100))
            }
            Row {
                anchors.horizontalCenter: parent.horizontalCenter; spacing: 26
                YuvarlakDugme { kod: Ev.ik.yukari; yazi: "Aç"; secili: a.d.durum === "opening"; onTiklandi: a.perdeAc() }
                YuvarlakDugme { visible: !!a.d.durdur; kod: Ev.ik.dur; yazi: "Durdur"; onTiklandi: Ev.perde(a.kimlik, "dur") }
                YuvarlakDugme { kod: Ev.ik.asagi; yazi: "Kapat"; secili: a.d.durum === "closing"; onTiklandi: Ev.perde(a.kimlik, "kapat") }
            }
        }
    }

    // ── Kilit ─────────────────────────────────────────────────
    Component {
        id: kilitC
        Column {
            spacing: 14
            YuvarlakDugme { anchors.horizontalCenter: parent.horizontalCenter; boyut: 132
                            kod: a.d.acik ? Ev.ik.kilitAcik : Ev.ik.kilit; secili: true
                            renk: a.d.durum === "jammed" ? "#FF453A" : a.d.acik ? "#FF9F0A" : "#0A84FF"
                            onTiklandi: a.kilitDegistir() }
            BuyukDeger { text: a.d.durumYazi || ""; font.pixelSize: 20 }
            Text { anchors.horizontalCenter: parent.horizontalCenter; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 13
                   text: a.d.acik ? "Kilitlemek için dokunun" : "Kilidi açmak için dokunun" }
        }
    }

    // ── Medya ─────────────────────────────────────────────────
    Component {
        id: medyaC
        Column {
            spacing: 16
            YuvarlakResim { anchors.horizontalCenter: parent.horizontalCenter; width: 200; height: 200; radius: 18
                            kaynak: a.d.kapak || ""; yedekSimge: a.d.simge || Ev.ik.hoparlor }
            Column {
                width: parent.width; spacing: 2
                Text { width: parent.width; horizontalAlignment: Text.AlignHCenter; elide: Text.ElideRight; color: Tema.metin
                       text: a.d.baslik || (a.d.acik ? "Hiçbir şey çalmıyor" : "Kapalı"); font.family: Tema.yazi; font.pixelSize: 17; font.weight: Font.Bold }
                Text { width: parent.width; horizontalAlignment: Text.AlignHCenter; elide: Text.ElideRight; color: Tema.metin2; visible: text !== ""
                       text: [a.d.sanatci, a.d.album].filter(function (x) { return !!x }).join(" — "); font.family: Tema.yazi; font.pixelSize: 13 }
            }
            Row {
                visible: !!a.d.acik
                anchors.horizontalCenter: parent.horizontalCenter; spacing: 26
                YuvarlakDugme { boyut: 48; kod: Ev.ik.onceki; onTiklandi: Ev.medya(a.kimlik, "onceki") }
                YuvarlakDugme { boyut: 64; kod: a.d.calan ? Ev.ik.duraklat : Ev.ik.oynat; secili: true; renk: "#BF5AF2"; onTiklandi: Ev.medya(a.kimlik, "oynat") }
                YuvarlakDugme { boyut: 48; kod: Ev.ik.sonraki; onTiklandi: Ev.medya(a.kimlik, "sonraki") }
            }
            Row {
                visible: !!a.d.acik && a.d.ses !== null && a.d.ses !== undefined
                width: parent.width; spacing: 10
                SimgeDugme { kod: a.d.sessiz ? Ev.ik.sesKapali : Ev.ik.sesAcik; anchors.verticalCenter: parent.verticalCenter; onTiklandi: Ev.medya(a.kimlik, "sessiz") }
                Kaydirici { width: parent.width - 40; anchors.verticalCenter: parent.verticalCenter; deger: a.d.ses || 0
                            onSurukleniyor: (v) => Ev.sesDuzeyi(a.kimlik, v) }
            }
            Item {
                width: parent.width; height: 30
                Secici {
                    visible: !!a.d.acik && (a.d.kaynaklar || []).length > 0
                    anchors.left: parent.left; width: 220
                    secenekler: a.d.kaynaklar || []
                    currentIndex: (a.d.kaynaklar || []).indexOf(a.d.kaynak)
                    onActivated: (i) => Ev.kaynak(a.kimlik, (a.d.kaynaklar || [])[i])
                }
                Dugme { anchors.right: parent.right; simge: Ev.ik.guc; yazi: a.d.acik ? "Kapat" : "Aç"
                        onTiklandi: Ev.medya(a.kimlik, a.d.acik ? "kapat" : "ac") }
            }
        }
    }

    // ── Algılayıcı ────────────────────────────────────────────
    Component {
        id: sensorC
        Column {
            spacing: 14
            BuyukDeger { text: a.d.buyuk || "—"; font.pixelSize: 44 }
            Text { anchors.horizontalCenter: parent.horizontalCenter; text: a.d.durumYazi || ""; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 13 }
            Rectangle {
                width: parent.width; height: 196; radius: 14; color: Tema.koyu ? "#2C2C2E" : "#FFFFFF"
                Text { x: 14; y: 12; text: "Son 24 saat"; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 13; font.weight: Font.DemiBold }
                Cizelge { x: 14; y: 38; width: parent.width - 28; height: parent.height - 50; noktalar: a.gecmis; birim: a.d.birim || ""
                          yukleniyor: a.gecmisYukleniyor
                          renk: a.d.sinif === "temperature" ? "#FF9F0A" : a.d.sinif === "humidity" ? "#64D2FF" : a.d.sinif === "power" ? "#FFD60A" : Tema.vurgu }
            }
        }
    }

    // ── İkili algılayıcı (kapı, hareket, su…) ────────────────
    Component {
        id: ikiliC
        Column {
            spacing: 10
            YuvarlakDugme { anchors.horizontalCenter: parent.horizontalCenter; boyut: 110; kod: a.d.simge || 0; secili: !!a.d.acik; renk: a.d.renk || "#FF9F0A" }
            BuyukDeger { text: a.d.durumYazi || ""; font.pixelSize: 22 }
            Text { anchors.horizontalCenter: parent.horizontalCenter; visible: !!a.d.degisim; text: "Son değişim " + a.once(a.d.degisim)
                   color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 13 }
        }
    }

    // ── Robot süpürge / çim biçme ─────────────────────────────
    Component {
        id: supurgeC
        Column {
            spacing: 16
            YuvarlakDugme { anchors.horizontalCenter: parent.horizontalCenter; boyut: 110; kod: a.d.simge || Ev.ik.supurge; secili: !!a.d.acik; renk: "#30D158" }
            BuyukDeger { text: a.d.durumYazi || ""; font.pixelSize: 20 }
            Text { anchors.horizontalCenter: parent.horizontalCenter; visible: a.d.pil !== undefined && a.d.pil !== null; text: "Pil %" + a.d.pil
                   color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 13 }
            Row {
                visible: a.d.alan === "vacuum"
                anchors.horizontalCenter: parent.horizontalCenter; spacing: 22
                YuvarlakDugme { kod: Ev.ik.oynat; yazi: "Başlat"; secili: a.d.durum === "cleaning"; renk: "#30D158"; onTiklandi: Ev.supurge(a.kimlik, "basla") }
                YuvarlakDugme { kod: Ev.ik.duraklat; yazi: "Duraklat"; secili: a.d.durum === "paused"; onTiklandi: Ev.supurge(a.kimlik, "duraklat") }
                YuvarlakDugme { kod: Ev.ik.sarj; yazi: "Üsse Dön"; secili: a.d.durum === "returning" || a.d.durum === "docked"; onTiklandi: Ev.supurge(a.kimlik, "us") }
                YuvarlakDugme { kod: Ev.ik.zil; yazi: "Bul"; onTiklandi: Ev.supurge(a.kimlik, "bul") }
            }
            Row {
                visible: a.d.alan === "lawn_mower"
                anchors.horizontalCenter: parent.horizontalCenter; spacing: 22
                YuvarlakDugme { kod: Ev.ik.oynat; yazi: "Biçmeye Başla"; secili: a.d.durum === "mowing"; renk: "#30D158"
                                onTiklandi: Ev.servisCagir("lawn_mower", "start_mowing", { entity_id: a.kimlik }) }
                YuvarlakDugme { kod: Ev.ik.duraklat; yazi: "Duraklat"; onTiklandi: Ev.servisCagir("lawn_mower", "pause", { entity_id: a.kimlik }) }
                YuvarlakDugme { kod: Ev.ik.sarj; yazi: "Üsse Dön"; onTiklandi: Ev.servisCagir("lawn_mower", "dock", { entity_id: a.kimlik }) }
            }
        }
    }

    // ── Alarm paneli ──────────────────────────────────────────
    Component {
        id: alarmC
        Column {
            id: al
            spacing: 16
            function kur(kip) {
                if (a.d.kodlu && (kip === "disarm" || a.d.kodKurulum))
                    a.sor(kip === "disarm" ? "Alarm devre dışı bırakılsın mı?" : "Alarm kurulsun mu?", "Alarm kodunu girin.", "Tamam",
                          function (kod) { Ev.alarm(a.kimlik, kip, kod || "") }, { alan: true, parola: true })
                else Ev.alarm(a.kimlik, kip, "")
            }
            YuvarlakDugme { anchors.horizontalCenter: parent.horizontalCenter; boyut: 110; kod: a.d.simge || Ev.ik.kalkan; secili: true
                            renk: a.d.durum === "triggered" ? "#FF453A" : a.d.durum === "disarmed" ? "#8E8E93" : "#0A84FF" }
            BuyukDeger { text: a.d.durumYazi || ""; font.pixelSize: 20 }
            Row {
                anchors.horizontalCenter: parent.horizontalCenter; spacing: 18
                YuvarlakDugme { visible: ((a.d.ozellik || 0) & 1) !== 0; kod: Ev.ik.ev; yazi: "Evde"; secili: a.d.durum === "armed_home"; onTiklandi: al.kur("arm_home") }
                YuvarlakDugme { visible: ((a.d.ozellik || 0) & 2) !== 0; kod: Ev.ik.kalkan; yazi: "Dışarıda"; secili: a.d.durum === "armed_away"; onTiklandi: al.kur("arm_away") }
                YuvarlakDugme { visible: ((a.d.ozellik || 0) & 4) !== 0; kod: 0xF0594; yazi: "Gece"; secili: a.d.durum === "armed_night"; onTiklandi: al.kur("arm_night") }
                YuvarlakDugme { kod: Ev.ik.kalkanTamam; yazi: "Devre Dışı"; secili: a.d.durum === "disarmed"; renk: "#8E8E93"; onTiklandi: al.kur("disarm") }
            }
        }
    }

    // ── Kamera ────────────────────────────────────────────────
    Component {
        id: kameraC
        KameraKart { width: parent ? parent.width : 600; height: width * 9 / 16; kimlik: a.kimlik; aralik: 2000; adGoster: false; canli: a.opened }
    }

    // ── Nem cihazı ────────────────────────────────────────────
    Component {
        id: nemC
        Column {
            spacing: 18
            BuyukDeger { text: a.d.acik ? "%" + (a.d.nemHedef || 0) : "Kapalı" }
            BuyukKaydirici { anchors.horizontalCenter: parent.horizontalCenter; deger: (a.d.nemHedef || 0) / 100; renk: "#64D2FF"; simgeRenk: "#00344A"
                             simge: a.d.simge || 0; onSurukleniyor: (v) => Ev.nemHedefi(a.kimlik, Math.round(v * 100)) }
            Dugme { anchors.horizontalCenter: parent.horizontalCenter; simge: Ev.ik.guc; yazi: a.d.acik ? "Kapat" : "Aç"; onTiklandi: Ev.dokun(a.kimlik) }
        }
    }

    // ── Vana ──────────────────────────────────────────────────
    Component {
        id: vanaC
        Row {
            spacing: 26
            YuvarlakDugme { kod: Ev.ik.yukari; yazi: "Aç"; secili: !!a.d.acik; onTiklandi: Ev.servisCagir("valve", "open_valve", { entity_id: a.kimlik }) }
            YuvarlakDugme { kod: Ev.ik.asagi; yazi: "Kapat"; secili: !a.d.acik; onTiklandi: Ev.servisCagir("valve", "close_valve", { entity_id: a.kimlik }) }
        }
    }

    // ── Otomasyon ─────────────────────────────────────────────
    Component {
        id: otomasyonC
        Column {
            spacing: 12
            Rectangle {
                width: parent.width; height: 46; radius: 12; color: Tema.koyu ? "#2C2C2E" : "#FFFFFF"
                Text { x: 14; anchors.verticalCenter: parent.verticalCenter; text: "Etkin"; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 14 }
                Anahtar { anchors.right: parent.right; anchors.rightMargin: 14; anchors.verticalCenter: parent.verticalCenter
                          acik: !!a.d.acik; onDegisti: (v) => Ev.otomasyon(a.kimlik, v) }
            }
            Text { visible: !!a.d.son; text: "Son çalışma " + a.once(Date.parse(a.d.son) / 1000); color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 13 }
            Dugme { simge: Ev.ik.oynat; yazi: "Şimdi Çalıştır"; onTiklandi: Ev.otomasyonCalistir(a.kimlik) }
        }
    }

    // ── Sahne / betik / düğme ────────────────────────────────
    Component {
        id: sahneC
        Column {
            spacing: 12
            YuvarlakDugme { anchors.horizontalCenter: parent.horizontalCenter; boyut: 110; kod: a.d.simge || Ev.ik.sahne; secili: !!a.d.acik; renk: "#FFCC00"
                            yazi: a.d.tur === "dugme" ? "Bas" : "Çalıştır"; onTiklandi: Ev.dokun(a.kimlik) }
        }
    }

    Component {
        id: digerC
        BuyukDeger { text: a.d.durumYazi || a.d.durum || ""; font.pixelSize: 20 }
    }
}
