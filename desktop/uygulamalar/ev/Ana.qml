import QtQuick
import QtQuick.Controls.Basic as C
import Angora
import AngoraHesap

// Ev: kullanıcının kendi Home Assistant'ını Apple Ev düzeninde yönetir (Ev = ev_arka.py).
// Kenar çubuğu: Ev, kategoriler (İklim, Işıklar, Güvenlik, Medya), Sahneler ve Otomasyonlar, Kameralar, Odalar.
Pencere {
    id: p
    title: "Ev"
    width: 1140; height: 760
    minimumWidth: 820; minimumHeight: 560
    kenarCubuguVar: Ev.durum !== "yok"
    kenarGenislik: 224
    baslikGoster: false

    property string sayfa: "ev"            // ev | isik | iklim | guvenlik | medya | sahneler | kameralar | oda:<kimlik>
    readonly property var y: Ev.yapi
    readonly property var kat: y.kategoriler || ({})
    readonly property bool veriVar: !y.bos

    Component.onCompleted: if (Ev.durum === "yok") Ev.kesfet()
    Connections {
        target: Ev
        function onIslemHatasi(baslik, ileti) { uyari.goster(baslik) }
        function onDurumDegisti() { if (Ev.durum === "yok") { p.sayfa = "ev"; Ev.kesfet() } }
        function onYapiDegisti() {
            if (p.sayfa.indexOf("oda:") === 0 && !p.odaBul(p.sayfa.substring(4))) p.sayfa = "ev"
            if (["isik", "iklim", "guvenlik", "medya"].indexOf(p.sayfa) >= 0 && !(p.kat[p.sayfa] || []).length) p.sayfa = "ev"
        }
    }

    // ── Yardımcılar ───────────────────────────────────────────
    function odaBul(k) { var o = y.odalar || []; for (var i = 0; i < o.length; i++) if (o[i].kimlik === k) return o[i]; return null }
    function odaOzeti(k) {
        var oz = Ev.odaOzetleri[k || "_"] || {}, l = []
        if (oz.sicaklik) l.push(oz.sicaklik)
        if (oz.nem) l.push("Nem " + oz.nem)
        if (oz.isik) l.push(oz.isik + " ışık açık")
        return l.join(" · ")
    }
    function kameraDegil(l) { return l.filter(function (i) { return Ev.karo(i).tur !== "kamera" }) }
    function kameraOlan(l) { return l.filter(function (i) { return Ev.karo(i).tur === "kamera" }) }
    readonly property var katAdlari: ({ isik: "Işıklar", iklim: "İklim", guvenlik: "Güvenlik", medya: "Medya" })
    readonly property var katSimgeleri: ({ isik: Ev.ik.ampul, iklim: Ev.ik.termostat, guvenlik: Ev.ik.kalkan, medya: Ev.ik.hoparlor })

    // Sayfanın bölümleri: [{tur: karolar|sahneler|kameralar|otomasyonlar, baslik, oda, ogeler}]
    readonly property var bolumler: {
        var b = [], o = y.odalar || []
        if (sayfa === "ev") {
            if ((y.kameralar || []).length) b.push({ tur: "kameralar", baslik: "Kameralar", ogeler: y.kameralar.slice(0, 4), git: "kameralar" })
            if ((y.favoriSahneler || []).length) b.push({ tur: "sahneler", baslik: "Sık Kullanılan Sahneler", ogeler: y.favoriSahneler, git: "sahneler" })
            if ((y.favoriler || []).length) b.push({ tur: "karolar", baslik: "Sık Kullanılanlar", ogeler: y.favoriler, odaGoster: true })
            for (var i = 0; i < o.length; i++) {
                var l = kameraDegil(o[i].ogeler)
                if (l.length) b.push({ tur: "karolar", baslik: o[i].ad, oda: o[i].kimlik, ogeler: l, git: "oda:" + o[i].kimlik })
            }
        } else if (katAdlari[sayfa] !== undefined) {
            var ks = kat[sayfa] || []
            if (sayfa === "guvenlik" && (y.kameralar || []).length) b.push({ tur: "kameralar", baslik: "Kameralar", ogeler: y.kameralar, git: "kameralar" })
            for (var j = 0; j < o.length; j++) {
                var lk = o[j].ogeler.filter(function (x) { return ks.indexOf(x) >= 0 && Ev.karo(x).tur !== "kamera" })
                if (lk.length) b.push({ tur: "karolar", baslik: o[j].ad, oda: o[j].kimlik, ogeler: lk, git: "oda:" + o[j].kimlik })
            }
        } else if (sayfa === "sahneler") {
            if ((y.sahneler || []).length) b.push({ tur: "sahneler", baslik: "Sahneler", ogeler: y.sahneler })
            if ((y.betikler || []).length) b.push({ tur: "sahneler", baslik: "Betikler ve Düğmeler", ogeler: y.betikler })
            if ((y.otomasyonlar || []).length) b.push({ tur: "otomasyonlar", baslik: "Otomasyonlar", ogeler: y.otomasyonlar })
        } else if (sayfa === "kameralar") {
            b.push({ tur: "kameralar", baslik: "", ogeler: y.kameralar || [], buyuk: true })
        } else if (sayfa.indexOf("oda:") === 0) {
            var oda = odaBul(sayfa.substring(4))
            if (oda) {
                var kam = kameraOlan(oda.ogeler)
                if (kam.length) b.push({ tur: "kameralar", baslik: "Kameralar", ogeler: kam })
                b.push({ tur: "karolar", baslik: "", ogeler: kameraDegil(oda.ogeler) })
            }
        }
        return b
    }
    readonly property string sayfaBasligi: sayfa === "ev" ? (Ev.etkinEv.ad || "Ev") : katAdlari[sayfa] !== undefined ? katAdlari[sayfa]
                                          : sayfa === "sahneler" ? "Sahneler ve Otomasyonlar" : sayfa === "kameralar" ? "Kameralar"
                                          : sayfa.indexOf("oda:") === 0 ? ((odaBul(sayfa.substring(4)) || {}).ad || "") : ""
    readonly property string sayfaAltBasligi: sayfa === "ev" ? (Ev.ozet.metin || "") : sayfa.indexOf("oda:") === 0 ? odaOzeti(sayfa.substring(4)) : ""

    // ── Eylemler ──────────────────────────────────────────────
    function karoDokun(k) {
        var d = Ev.karo(k)
        if (d.tur === "kilit" && !d.acik) {
            iletisim.soru("“" + d.tamAd + "” kilidi açılsın mı?", d.kodlu ? "Kilidin kodunu girin." : "Kapı kilitsiz kalacak.", "Kilidi Aç",
                          function (kod) { Ev.kilit(k, false, kod || "") }, { alan: !!d.kodlu, parola: true })
            return
        }
        if (d.tur === "kilit" && d.kodlu) { ayrinti.goster(k); return }
        if (d.tur === "perde" && (d.sinif === "garage" || d.sinif === "gate") && !d.acik) {
            iletisim.soru("“" + d.tamAd + "” açılsın mı?", "", "Aç", function () { Ev.dokun(k) })
            return
        }
        Ev.dokun(k)
    }
    function karoMenusu(k, oge) {
        var d = Ev.karo(k), fav = Ev.favoriMi(k)
        var q = oge.mapToItem(menu.parent, oge.width / 2, oge.height / 2)
        var l = [{ yazi: "Ayrıntılar…", simge: Ev.ik.bilgi, eylem: function () { ayrinti.goster(k) } }]
        if (d.degistir && d.tur !== "sahne" && d.tur !== "betik" && d.tur !== "dugme")
            l.push({ yazi: d.acik ? "Kapat" : "Aç", simge: Ev.ik.guc, devre: !!d.yanitYok, eylem: function () { p.karoDokun(k) } })
        if (d.tur === "sahne" || d.tur === "betik" || d.tur === "dugme")
            l.push({ yazi: "Çalıştır", simge: Ev.ik.oynat, eylem: function () { Ev.dokun(k) } })
        l.push({ ayrac: true })
        l.push({ yazi: fav ? "Sık Kullanılanlardan Çıkar" : "Sık Kullanılanlara Ekle", simge: fav ? Ev.ik.yildizCizgi : Ev.ik.yildiz,
                 eylem: function () { Ev.favori(k, !fav) } })
        menu.goster(q.x, q.y, l)
    }
    function evMenusu(oge) {
        var q = oge.mapToItem(menu.parent, 0, oge.height + 4)
        var l = []
        var evler = Ev.evler
        for (var i = 0; i < evler.length; i++) {
            (function (e) { l.push({ yazi: e.ad, tik: e.etkin, simge: 0, eylem: function () { Ev.evSec(e.id); p.sayfa = "ev" } }) })(evler[i])
        }
        l.push({ ayrac: true })
        l.push({ yazi: "Ev Ekle…", simge: Ev.ik.evEkle, eylem: function () { evEkle.ac("liste") } })
        if (Ev.etkinEv.url) {
            l.push({ yazi: "Home Assistant'ı Tarayıcıda Aç", simge: Ev.ik.disAc, eylem: function () { Sistem.ac(Ev.etkinEv.url) } })
            l.push({ ayrac: true })
            l.push({ yazi: "Bu Evi Kaldır…", simge: Ev.ik.evKaldir, tehlike: true, eylem: function () {
                iletisim.soru("“" + (Ev.etkinEv.ad || "Ev") + "” kaldırılsın mı?",
                              "Ev bu bilgisayardan kaldırılır ve Home Assistant'taki girişiniz kapatılır. Home Assistant'ınızdaki aygıtlar ve ayarlar değişmez.",
                              "Kaldır", function () { Ev.evKaldir(Ev.etkinEv.id) }, { tehlike: true }) } })
        }
        menu.goster(Math.max(8, q.x + oge.width - 260), q.y, l)
    }

    // ── Araç çubuğu ───────────────────────────────────────────
    araclar: [
        Item {
            visible: Ev.durum !== "yok"
            width: 30; height: 28
            SimgeDugme { id: zilD; anchors.fill: parent; kod: Ev.bildirimler.length ? Ev.ik.zilRozet : Ev.ik.zil; boyut: 18
                         onTiklandi: bildirimPaneli.opened ? bildirimPaneli.close() : bildirimPaneli.open() }
            Rectangle { visible: Ev.bildirimler.length > 0; width: 15; height: 15; radius: 7.5; color: Tema.kirmizi; x: 17; y: 1
                        Text { anchors.centerIn: parent; text: Ev.bildirimler.length; color: "white"; font.family: Tema.yazi; font.pixelSize: 9; font.weight: Font.Bold } }
        },
        SimgeDugme { id: evD; visible: Ev.durum !== "yok"; kod: Ev.ik.ev; boyut: 18; onTiklandi: p.evMenusu(evD) }
    ]

    // ── Kenar çubuğu ──────────────────────────────────────────
    component KenarOge: Rectangle {
        id: ko
        property string hedef
        property string yazi
        property int kod
        property color simgeRenk: Tema.vurgu
        property string sag: ""
        readonly property bool secili: p.sayfa === hedef
        width: parent ? parent.width : 200; height: 30; radius: 7
        color: secili ? Tema.secim : km.containsMouse ? Tema.uzerinde : "transparent"
        Row { x: 10; anchors.verticalCenter: parent.verticalCenter; spacing: 9
            Simge { kod: ko.kod; boyut: 16; color: ko.secili ? "white" : ko.simgeRenk; anchors.verticalCenter: parent.verticalCenter }
            Text { text: ko.yazi; color: ko.secili ? "white" : Tema.metin; font.family: Tema.yazi; font.pixelSize: 13; anchors.verticalCenter: parent.verticalCenter
                   width: Math.min(implicitWidth, ko.width - 60 - sagY.implicitWidth); elide: Text.ElideRight } }
        Text { id: sagY; anchors.right: parent.right; anchors.rightMargin: 10; anchors.verticalCenter: parent.verticalCenter
               text: ko.sag; color: ko.secili ? "#D0FFFFFF" : Tema.metin3; font.family: Tema.yazi; font.pixelSize: 12 }
        MouseArea { id: km; anchors.fill: parent; hoverEnabled: true; onClicked: p.sayfa = ko.hedef }
    }
    kenarIcerik: [
        Flickable {
            anchors.fill: parent; anchors.bottomMargin: 58
            contentHeight: kcol.height + 12
            clip: true; boundsBehavior: Flickable.StopAtBounds
            Column {
                id: kcol
                x: 8; y: 6; width: parent.width - 16; spacing: 2
                KenarOge { hedef: "ev"; yazi: "Ev"; kod: Ev.ik.ev }
                Repeater {
                    model: ["iklim", "isik", "guvenlik", "medya"].filter(function (k) { return (p.kat[k] || []).length > 0 || (k === "guvenlik" && (p.y.kameralar || []).length > 0) })
                    KenarOge { required property string modelData; hedef: modelData; yazi: p.katAdlari[modelData]; kod: p.katSimgeleri[modelData]
                               simgeRenk: ({ isik: "#FFB800", iklim: "#FF9F0A", guvenlik: "#0A84FF", medya: "#BF5AF2" })[modelData] }
                }
                KenarOge { visible: (p.y.sahneler || []).length + (p.y.betikler || []).length + (p.y.otomasyonlar || []).length > 0
                           hedef: "sahneler"; yazi: "Sahneler ve Otomasyonlar"; kod: Ev.ik.sahne; simgeRenk: "#FFB800" }
                KenarOge { visible: (p.y.kameralar || []).length > 0; hedef: "kameralar"; yazi: "Kameralar"; kod: Ev.ik.kamera; simgeRenk: "#8E8E93"
                           sag: (p.y.kameralar || []).length }
                Item { width: 1; height: 12; visible: (p.y.odalar || []).length > 0 }
                Text { visible: (p.y.odalar || []).length > 0; leftPadding: 10; text: "Odalar"; color: Tema.metin3; font.family: Tema.yazi; font.pixelSize: 11; font.weight: Font.DemiBold }
                Repeater {
                    model: p.y.odalar || []
                    KenarOge { required property var modelData; hedef: "oda:" + modelData.kimlik; yazi: modelData.ad; kod: modelData.simge
                               sag: (Ev.odaOzetleri[modelData.kimlik || "_"] || {}).sicaklik || "" }
                }
            }
        },
        Rectangle {
            id: evSecici
            anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom; anchors.margins: 8
            height: 44; radius: 9
            color: esm.containsMouse ? Tema.uzerinde : "transparent"
            Rectangle { id: hsS; x: 8; anchors.verticalCenter: parent.verticalCenter; width: 28; height: 28; radius: 8; color: "#18BCF2"
                        Image { anchors.centerIn: parent; source: Ev.haLogoBeyaz; width: 18; height: 18; sourceSize.width: 36; sourceSize.height: 36 } }
            Column { anchors.left: hsS.right; anchors.leftMargin: 9; anchors.right: parent.right; anchors.rightMargin: 24; anchors.verticalCenter: parent.verticalCenter
                Text { width: parent.width; elide: Text.ElideRight; text: Ev.etkinEv.ad || "Ev"; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 13; font.weight: Font.DemiBold }
                Row { spacing: 5
                    Rectangle { width: 7; height: 7; radius: 3.5; anchors.verticalCenter: parent.verticalCenter
                                color: Ev.durum === "bagli" ? Tema.yesil : Ev.durum === "yetki" ? Tema.kirmizi : Tema.turuncu }
                    Text { text: Ev.durum === "bagli" ? "Bağlı" : Ev.durum === "yetki" ? "Giriş gerekli" : Ev.durum === "bekliyor" ? "Bağlantı yok" : "Bağlanıyor…"
                           color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 11 } } }
            Simge { anchors.right: parent.right; anchors.rightMargin: 8; anchors.verticalCenter: parent.verticalCenter; kod: Ev.ik.asagiOk; boyut: 16; color: Tema.metin3 }
            MouseArea { id: esm; anchors.fill: parent; hoverEnabled: true; onClicked: p.evMenusu(evSecici) }
        }
    ]

    // ── Arka plan (Apple Ev'in sıcak duvar kâğıdı hissi) ─────
    Canvas {
        id: zemin
        anchors.fill: parent
        property bool koyu: Tema.koyu
        onKoyuChanged: requestPaint()
        onWidthChanged: requestPaint(); onHeightChanged: requestPaint()
        onPaint: {
            var ctx = getContext("2d")
            var g = ctx.createLinearGradient(0, 0, width * 0.4, height)
            if (koyu) { g.addColorStop(0, "#2A2420"); g.addColorStop(0.55, "#1B1A1D"); g.addColorStop(1, "#141418") }
            else { g.addColorStop(0, "#F6EEE4"); g.addColorStop(0.55, "#EEEDF1"); g.addColorStop(1, "#E6E9EF") }
            ctx.fillStyle = g
            ctx.fillRect(0, 0, width, height)
            function parilti(x, y, r, renk) {
                var rg = ctx.createRadialGradient(x, y, 0, x, y, r)
                rg.addColorStop(0, renk); rg.addColorStop(1, "rgba(0,0,0,0)")
                ctx.fillStyle = rg
                ctx.fillRect(x - r, y - r, r * 2, r * 2)
            }
            parilti(width * 0.88, -height * 0.05, width * 0.55, koyu ? "rgba(255,159,10,0.16)" : "rgba(255,190,110,0.30)")
            parilti(width * 0.05, height * 1.05, width * 0.5, koyu ? "rgba(10,132,255,0.10)" : "rgba(140,180,255,0.22)")
        }
    }

    // ── Bölüm parçaları ───────────────────────────────────────
    component BolumBasligi: Item {
        id: bb
        property string baslik
        property string alt
        property string git: ""
        width: parent ? parent.width : 400; height: baslik ? 30 : 0
        visible: baslik !== ""
        Row {
            anchors.left: parent.left; anchors.bottom: parent.bottom; anchors.bottomMargin: 6; spacing: 8
            Text { text: bb.baslik; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 17; font.weight: Font.Bold }
            Simge { visible: bb.git !== ""; kod: Ev.ik.ileri; boyut: 18; color: Tema.metin3; anchors.verticalCenter: parent.verticalCenter }
            Text { visible: bb.alt !== ""; text: bb.alt; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 13; anchors.baseline: parent.children[0].baseline }
        }
        MouseArea { enabled: bb.git !== ""; width: parent.width * 0.6; height: parent.height; cursorShape: Qt.PointingHandCursor; onClicked: p.sayfa = bb.git }
    }
    component Cip: Rectangle {
        id: cp
        property var c: ({})
        height: 52; width: Math.max(118, ccol.implicitWidth + 64); radius: 14
        color: Tema.koyu ? Qt.rgba(0.20, 0.20, 0.22, 0.72) : Qt.rgba(1, 1, 1, 0.62)
        border.color: Tema.koyu ? "#14FFFFFF" : "#0F000000"
        scale: cm.pressed ? 0.97 : 1
        Behavior on scale { NumberAnimation { duration: 120 } }
        Rectangle { id: cs; x: 10; anchors.verticalCenter: parent.verticalCenter; width: 32; height: 32; radius: 16
                    color: cp.c.uyari || cp.c.etkin ? (cp.c.renk || Tema.vurgu) : (Tema.koyu ? "#26FFFFFF" : "#12000000")
                    Simge { anchors.centerIn: parent; kod: cp.c.simge || 0; boyut: 18
                            color: cp.c.uyari || cp.c.etkin ? (cp.c.renk === "#FFCC00" ? "#3D3000" : "white") : (cp.c.renk || Tema.metin2) } }
        Column { id: ccol; anchors.left: cs.right; anchors.leftMargin: 10; anchors.verticalCenter: parent.verticalCenter
            Text { text: cp.c.ad || ""; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 12; font.weight: Font.DemiBold }
            Text { text: cp.c.deger || ""; color: cp.c.uyari ? (cp.c.renk || Tema.turuncu) : Tema.metin2; font.family: Tema.yazi; font.pixelSize: 12 } }
        MouseArea { id: cm; anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: p.sayfa = cp.c.kimlik }
    }

    // ── İçerik ────────────────────────────────────────────────
    Flickable {
        id: icerik
        anchors.fill: parent
        visible: Ev.durum !== "yok" && p.veriVar
        contentWidth: width
        contentHeight: sutun.height + 60
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        C.ScrollBar.vertical: C.ScrollBar { policy: icerik.contentHeight > icerik.height ? C.ScrollBar.AsNeeded : C.ScrollBar.AlwaysOff }
        onVisibleChanged: contentY = 0
        Connections { target: p; function onSayfaChanged() { icerik.contentY = 0 } }

        Column {
            id: sutun
            x: 30; y: 22
            width: icerik.width - 60
            spacing: 22
            readonly property int bosluk: 12
            readonly property int sutunSayisi: Math.max(2, Math.floor((width + bosluk) / (178 + bosluk)))
            readonly property real karoGen: Math.floor((width - bosluk * (sutunSayisi - 1)) / sutunSayisi)

            // Başlık ve özet
            Column {
                width: parent.width; spacing: 4
                Item {
                    width: parent.width; height: 40
                    Text { text: p.sayfaBasligi; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 30; font.weight: Font.Bold
                           width: parent.width - eylemler.width - 12; elide: Text.ElideRight; anchors.verticalCenter: parent.verticalCenter }
                    Row {
                        id: eylemler
                        anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; spacing: 8
                        Dugme {
                            readonly property var acik: { Ev.ozet; return (p.kat.isik || []).filter(function (i) { return Ev.karo(i).acik }) }
                            visible: p.sayfa === "isik"
                            yazi: "Tümünü Kapat"; simge: Ev.ik.ampulCizgi; etkin: acik.length > 0
                            onTiklandi: { for (var i = 0; i < acik.length; i++) Ev.acKapat(acik[i], false) }
                        }
                    }
                }
                Text { visible: text !== ""; text: p.sayfaAltBasligi; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 14
                       width: parent.width; elide: Text.ElideRight }
            }

            // Durum çipleri (yalnız Ev sayfası)
            Flow {
                visible: p.sayfa === "ev" && (Ev.ozet.cipler || []).length > 0
                width: parent.width; spacing: 10
                Repeater { model: Ev.ozet.cipler || []; Cip { required property var modelData; c: modelData } }
            }

            // Bağlantı uyarı şeridi
            Rectangle {
                visible: Ev.durum === "bekliyor" || Ev.durum === "yetki" || (Ev.durum === "baglaniyor" && p.veriVar)
                width: parent.width; height: 48; radius: 12
                color: Tema.koyu ? "#3A2A12" : "#FFF3DC"
                border.color: Tema.saydam(Tema.turuncu, 0.4)
                Row { x: 14; anchors.verticalCenter: parent.verticalCenter; spacing: 10
                    Simge { kod: Ev.durum === "yetki" ? Ev.ik.uyari : Ev.ik.agYok; boyut: 20; color: Tema.turuncu; anchors.verticalCenter: parent.verticalCenter }
                    Text { text: Ev.durum === "baglaniyor" ? "Yeniden bağlanılıyor…" : Ev.durumYazi; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 13
                           anchors.verticalCenter: parent.verticalCenter } }
                Dugme { anchors.right: parent.right; anchors.rightMargin: 10; anchors.verticalCenter: parent.verticalCenter
                        visible: Ev.durum !== "baglaniyor"
                        yazi: Ev.durum === "yetki" ? "Yeniden Bağlan" : "Şimdi Dene"; birincil: Ev.durum === "yetki"
                        onTiklandi: Ev.durum === "yetki" ? Ev.yenidenGiris() : Ev.yenidenDene() }
            }
            Text { visible: Ev.anahtarlikUyari !== ""; width: parent.width; wrapMode: Text.WordWrap; text: Ev.anahtarlikUyari
                   color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 12 }

            Repeater {
                model: p.bolumler
                Column {
                    id: bol
                    required property var modelData
                    width: sutun.width; spacing: 8
                    BolumBasligi { baslik: bol.modelData.baslik; git: bol.modelData.git || ""
                                   alt: bol.modelData.oda !== undefined ? p.odaOzeti(bol.modelData.oda) : "" }
                    // Aygıt karoları
                    Flow {
                        visible: bol.modelData.tur === "karolar"
                        width: parent.width; spacing: sutun.bosluk
                        Repeater {
                            model: bol.modelData.tur === "karolar" ? bol.modelData.ogeler : []
                            EvKaro { required property string modelData; kimlik: modelData; width: sutun.karoGen; height: 70
                                     odaGoster: !!bol.modelData.odaGoster
                                     onDokunuldu: (k) => p.karoDokun(k); onAyrintiIstendi: (k) => ayrinti.goster(k)
                                     onMenuIstendi: (k, o) => p.karoMenusu(k, o) }
                        }
                    }
                    Flow {
                        visible: bol.modelData.tur === "sahneler"
                        width: parent.width; spacing: sutun.bosluk
                        Repeater {
                            model: bol.modelData.tur === "sahneler" ? bol.modelData.ogeler : []
                            SahneKaro { required property string modelData; kimlik: modelData; width: sutun.karoGen; height: 56
                                        onMenuIstendi: (k, o) => p.karoMenusu(k, o) }
                        }
                    }
                    Flow {
                        visible: bol.modelData.tur === "kameralar"
                        width: parent.width; spacing: sutun.bosluk
                        readonly property int n: bol.modelData.buyuk ? Math.max(1, Math.floor((width + 14) / 380)) : Math.max(2, Math.floor((width + 12) / 300))
                        readonly property real kg: (width - spacing * (n - 1)) / n
                        Repeater {
                            model: bol.modelData.tur === "kameralar" ? bol.modelData.ogeler : []
                            KameraKart { required property string modelData; kimlik: modelData; width: parent.kg; height: width * 9 / 16
                                         canli: p.active && icerik.visible; onTiklandi: (k) => ayrinti.goster(k) }
                        }
                    }
                    // Otomasyonlar: açma/kapama listesi
                    Rectangle {
                        visible: bol.modelData.tur === "otomasyonlar"
                        width: parent.width; height: olist.height; radius: 14
                        color: Tema.koyu ? Qt.rgba(0.20, 0.20, 0.22, 0.72) : Qt.rgba(1, 1, 1, 0.66)
                        border.color: Tema.koyu ? "#14FFFFFF" : "#0F000000"
                        Column {
                            id: olist; width: parent.width
                            Repeater {
                                model: bol.modelData.tur === "otomasyonlar" ? bol.modelData.ogeler : []
                                Item {
                                    id: os
                                    required property string modelData
                                    required property int index
                                    property var d: Ev.karo(modelData)
                                    Connections { target: Ev; function onKarolarDegisti(l) { if (l.length === 0 || l.indexOf(os.modelData) >= 0) os.d = Ev.karo(os.modelData) } }
                                    width: olist.width; height: 54
                                    Rectangle { id: osm; x: 14; anchors.verticalCenter: parent.verticalCenter; width: 30; height: 30; radius: 8
                                                color: os.d.acik ? Tema.yesil : (Tema.koyu ? "#3A3A3C" : "#E3E3E8")
                                                Simge { anchors.centerIn: parent; kod: os.d.simge || Ev.ik.otomasyon; boyut: 17; color: os.d.acik ? "white" : Tema.metin2 } }
                                    Column { anchors.left: osm.right; anchors.leftMargin: 12; anchors.right: osag.left; anchors.rightMargin: 12; anchors.verticalCenter: parent.verticalCenter
                                        Text { width: parent.width; elide: Text.ElideRight; text: os.d.ad || ""; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 13 }
                                        Text { width: parent.width; elide: Text.ElideRight; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 11
                                               text: os.d.son ? "Son çalışma " + ayrinti.once(Date.parse(os.d.son) / 1000) : "Henüz çalışmadı" } }
                                    Row { id: osag; anchors.right: parent.right; anchors.rightMargin: 14; anchors.verticalCenter: parent.verticalCenter; spacing: 10
                                        SimgeDugme { kod: Ev.ik.oynat; anchors.verticalCenter: parent.verticalCenter; onTiklandi: Ev.otomasyonCalistir(os.modelData) }
                                        Anahtar { acik: !!os.d.acik; anchors.verticalCenter: parent.verticalCenter; onDegisti: (v) => Ev.otomasyon(os.modelData, v) } }
                                    Rectangle { visible: os.index > 0; width: parent.width - 56; x: 56; height: 1; color: Tema.cizgi }
                                }
                            }
                        }
                    }
                }
            }
            Text {
                visible: p.bolumler.length === 0
                width: parent.width; horizontalAlignment: Text.AlignHCenter; topPadding: 60
                text: "Burada gösterilecek aygıt yok."; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 14
            }
        }
    }

    // ── Bağlanırken (henüz veri yokken) ──────────────────────
    Column {
        anchors.centerIn: parent
        visible: Ev.durum !== "yok" && !p.veriVar
        spacing: 14; width: 380
        Donen { anchors.horizontalCenter: parent.horizontalCenter; visible: Ev.durum === "baglaniyor" || Ev.durum === "bagli"; boyut: 30; color: Tema.metin2 }
        Simge { anchors.horizontalCenter: parent.horizontalCenter; visible: Ev.durum === "bekliyor" || Ev.durum === "yetki"
                kod: Ev.durum === "yetki" ? Ev.ik.uyari : Ev.ik.agYok; boyut: 44; color: Tema.metin3 }
        Text { anchors.horizontalCenter: parent.horizontalCenter; width: parent.width; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.WordWrap
               text: Ev.durum === "bagli" ? "Aygıtlar yükleniyor…" : (Ev.durumYazi || "Bağlanılıyor…"); color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 15 }
        Row {
            anchors.horizontalCenter: parent.horizontalCenter; spacing: 8
            Dugme { visible: Ev.durum === "bekliyor"; yazi: "Şimdi Dene"; onTiklandi: Ev.yenidenDene() }
            Dugme { visible: Ev.durum === "yetki"; yazi: "Yeniden Bağlan"; birincil: true; onTiklandi: Ev.yenidenGiris() }
        }
    }

    // ── Home Assistant yokken: karşılama ─────────────────────
    Item {
        anchors.fill: parent
        visible: Ev.durum === "yok"
        Column {
            anchors.centerIn: parent
            width: Math.min(parent.width - 80, 480)
            spacing: 16
            Rectangle {
                anchors.horizontalCenter: parent.horizontalCenter
                width: 96; height: 96; radius: 24
                gradient: Gradient { GradientStop { position: 0; color: "#FFC93C" } GradientStop { position: 1; color: "#FF8A00" } }
                Simge { anchors.centerIn: parent; kod: Ev.ik.ev; boyut: 58; color: "white" }
            }
            Text { anchors.horizontalCenter: parent.horizontalCenter; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 24; font.weight: Font.Bold
                   text: Ev.kesifler.length ? "Home Assistant bulundu" : Ev.kesfediyor ? "Home Assistant aranıyor…" : "Home Assistant bulunamadı" }
            Text {
                width: parent.width; wrapMode: Text.WordWrap; horizontalAlignment: Text.AlignHCenter; lineHeight: 1.15
                color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 14
                text: Ev.kesifler.length ? "Ev; ışıklarınızı, ısıtmanızı, kilitlerinizi ve kameralarınızı evinizdeki Home Assistant üzerinden tek yerden yönetir."
                      : "Ev, evinizdeki Home Assistant'a bağlanarak ışıklarınızı, ısıtmanızı, kilitlerinizi ve kameralarınızı tek yerden yönetir. Home Assistant'ın açık olduğundan ve bilgisayarın aynı ağda olduğundan emin olun."
            }
            Repeater {
                model: Ev.kesifler
                Rectangle {
                    required property var modelData
                    width: parent.width; height: 68; radius: 14
                    color: Tema.koyu ? Qt.rgba(0.20, 0.20, 0.22, 0.8) : Qt.rgba(1, 1, 1, 0.8)
                    border.color: Tema.koyu ? "#14FFFFFF" : "#0F000000"
                    Rectangle { id: kh; x: 14; anchors.verticalCenter: parent.verticalCenter; width: 40; height: 40; radius: 11; color: "#18BCF2"
                                Image { anchors.centerIn: parent; source: Ev.haLogoBeyaz; width: 25; height: 25; sourceSize.width: 50; sourceSize.height: 50 } }
                    Column { anchors.left: kh.right; anchors.leftMargin: 12; anchors.right: kb.left; anchors.rightMargin: 10; anchors.verticalCenter: parent.verticalCenter
                        Text { width: parent.width; elide: Text.ElideRight; text: modelData.ad; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 15; font.weight: Font.DemiBold }
                        Text { width: parent.width; elide: Text.ElideRight; text: modelData.url.replace(/^https?:\/\//, ""); color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 12 } }
                    Dugme { id: kb; anchors.right: parent.right; anchors.rightMargin: 14; anchors.verticalCenter: parent.verticalCenter
                            yazi: "Bağlan"; birincil: true; implicitHeight: 32; onTiklandi: evEkle.baglan(modelData.url) }
                }
            }
            Donen { anchors.horizontalCenter: parent.horizontalCenter; visible: Ev.kesfediyor && !Ev.kesifler.length; boyut: 22; color: Tema.metin2 }
            Dugme { anchors.horizontalCenter: parent.horizontalCenter; visible: !Ev.kesfediyor && !Ev.kesifler.length; yazi: "Yeniden Ara"; simge: Ev.ik.yenile
                    onTiklandi: Ev.kesfet() }
            Row {
                anchors.horizontalCenter: parent.horizontalCenter; spacing: 22
                Text { text: "Adresi kendim gireceğim"; color: Tema.vurgu; font.family: Tema.yazi; font.pixelSize: 13
                       MouseArea { anchors.fill: parent; anchors.margins: -4; cursorShape: Qt.PointingHandCursor; onClicked: evEkle.ac("adres") } }
                Text { text: "Home Assistant nedir?"; color: Tema.vurgu; font.family: Tema.yazi; font.pixelSize: 13
                       MouseArea { anchors.fill: parent; anchors.margins: -4; cursorShape: Qt.PointingHandCursor; onClicked: Sistem.ac("https://www.home-assistant.io/") } }
            }
            Text {
                width: parent.width; wrapMode: Text.WordWrap; horizontalAlignment: Text.AlignHCenter
                text: "Ev yalnızca evinizdeki Home Assistant ile konuşur. Bilgileriniz başka hiçbir yere gönderilmez."
                color: Tema.metin3; font.family: Tema.yazi; font.pixelSize: 12
            }
        }
    }

    // ── Bildirimler (Home Assistant kalıcı bildirimleri) ─────
    C.Popup {
        id: bildirimPaneli
        x: parent.width - width - 12; y: 6
        width: 340; padding: 8
        height: Math.min(460, bcol.implicitHeight + 16)
        closePolicy: C.Popup.CloseOnEscape | C.Popup.CloseOnPressOutside
        background: Cam { radius: 14 }
        contentItem: Flickable {
            contentHeight: bcol.implicitHeight; clip: true; boundsBehavior: Flickable.StopAtBounds
            Column {
                id: bcol; width: parent.width; spacing: 6
                Text { leftPadding: 8; topPadding: 4; text: "Bildirimler"; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 14; font.weight: Font.Bold }
                Text { visible: Ev.bildirimler.length === 0; leftPadding: 8; bottomPadding: 8; text: "Yeni bildirim yok."; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 13 }
                Repeater {
                    model: Ev.bildirimler
                    Rectangle {
                        required property var modelData
                        width: bcol.width; height: bm.implicitHeight + 20; radius: 10
                        color: Tema.koyu ? "#2CFFFFFF" : "#B3FFFFFF"
                        Column { id: bm; x: 12; y: 10; width: parent.width - 48; spacing: 3
                            Text { width: parent.width; wrapMode: Text.WordWrap; text: modelData.baslik; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 13; font.weight: Font.DemiBold }
                            Text { width: parent.width; wrapMode: Text.WordWrap; maximumLineCount: 6; elide: Text.ElideRight; textFormat: Text.PlainText
                                   text: modelData.ileti; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 12 } }
                        SimgeDugme { anchors.right: parent.right; anchors.rightMargin: 6; y: 6; kod: Ev.ik.kapat; boyut: 15; onTiklandi: Ev.bildirimKapat(modelData.id) }
                    }
                }
            }
        }
    }

    // ── Hata uyarısı (alt orta) ──────────────────────────────
    Rectangle {
        id: uyari
        property string metin
        function goster(m) { metin = m; opacity = 1; uyariZaman.restart() }
        anchors.horizontalCenter: parent.horizontalCenter; anchors.bottom: parent.bottom; anchors.bottomMargin: 22
        height: 38; width: ut.implicitWidth + 48; radius: 19
        color: Tema.koyu ? "#F03A3A3C" : "#F0FFFFFF"; border.color: Tema.cizgi
        opacity: 0; visible: opacity > 0
        Behavior on opacity { NumberAnimation { duration: 200 } }
        Row { anchors.centerIn: parent; spacing: 8
            Simge { kod: Ev.ik.uyari; boyut: 16; color: Tema.kirmizi; anchors.verticalCenter: parent.verticalCenter }
            Text { id: ut; text: uyari.metin; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 13; anchors.verticalCenter: parent.verticalCenter } }
        Timer { id: uyariZaman; interval: 3500; onTriggered: uyari.opacity = 0 }
    }

    AcilirMenu { id: menu; genislik: 260 }
    Iletisim { id: iletisim }
    Ayrinti { id: ayrinti; iletisim: iletisim }
    EvEkle { id: evEkle }
}
