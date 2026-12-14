import QtQuick
import QtQuick.Controls.Basic as C
import QtQuick.Dialogs
import Angora

// Takvim (Apple Takvim gibi): Gün / Hafta / Ay / Yıl görünümleri, takvim listesi, küçük ay takvimi, arama.
// Veriler 'Takvim' arka ucundan (angora/takvim_arka.py): bu bilgisayardaki takvimler + CalDAV hesapları (iCloud,
// Google, Nextcloud, Fastmail…). Hesaplar Sistem Ayarları → İnternet Hesapları'ndan eklenir.
Pencere {
    id: uyg
    title: "Takvim"
    width: 1120; height: 740
    minimumWidth: 820; minimumHeight: 540
    kenarCubuguVar: true
    kenarGenislik: 232
    baslikGoster: false

    // ── Durum ─────────────────────────────────────────────────
    property int gorunum: 2                         // 0 gün, 1 hafta, 2 ay, 3 yıl
    property date odak: new Date()
    property string secili: ""                      // seçili etkinliğin kimliği
    property string arama: ""
    property double simdi: Date.now()
    readonly property var aylar: ["Ocak", "Şubat", "Mart", "Nisan", "Mayıs", "Haziran", "Temmuz", "Ağustos", "Eylül", "Ekim", "Kasım", "Aralık"]
    readonly property var aylarKisa: ["Oca", "Şub", "Mar", "Nis", "May", "Haz", "Tem", "Ağu", "Eyl", "Eki", "Kas", "Ara"]
    readonly property var gunler: ["Pazartesi", "Salı", "Çarşamba", "Perşembe", "Cuma", "Cumartesi", "Pazar"]
    readonly property var gunlerKisa: ["Pzt", "Sal", "Çar", "Per", "Cum", "Cmt", "Paz"]
    readonly property var takvimHarita: { var m = {}; Takvim.takvimler.forEach(function (t) { m[t.kimlik] = t }); return m }
    readonly property var yazilabilir: Takvim.takvimler.filter(function (t) { return !t.saltOkunur })

    Timer { interval: 30000; running: true; repeat: true; triggeredOnStart: true; onTriggered: uyg.simdi = Date.now() }

    // ── Tarih yardımcıları (haftalar pazartesi başlar) ────────
    function gunBasi(d) { return new Date(d.getFullYear(), d.getMonth(), d.getDate()) }
    function gunEkle(d, n) { return new Date(d.getFullYear(), d.getMonth(), d.getDate() + n, d.getHours(), d.getMinutes()) }
    function haftaBasi(d) { var g = gunBasi(d); return gunEkle(g, -((g.getDay() + 6) % 7)) }
    function ayIzgaraBasi(d) { return haftaBasi(new Date(d.getFullYear(), d.getMonth(), 1)) }
    function ayniGun(a, b) { return a.getFullYear() === b.getFullYear() && a.getMonth() === b.getMonth() && a.getDate() === b.getDate() }
    function bugunMu(d) { return ayniGun(d, new Date(simdi)) }
    function iki(n) { return (n < 10 ? "0" : "") + n }
    function saatYazi(ms) { var d = new Date(ms); return iki(d.getHours()) + ":" + iki(d.getMinutes()) }
    function tarihYazi(d) { return d.getDate() + " " + aylar[d.getMonth()] + " " + d.getFullYear() }
    function tarihKisa(d) { return d.getDate() + " " + aylarKisa[d.getMonth()] + " " + d.getFullYear() }
    function gunAdi(d) { return gunler[(d.getDay() + 6) % 7] }
    function anahtar(d) { return d.getFullYear() + "-" + d.getMonth() + "-" + d.getDate() }
    function aralikYazi(e) {
        if (e.tumGun) {
            var son = gunEkle(new Date(e.bit), -1)
            return ayniGun(new Date(e.bas), son) ? "Tüm gün" : tarihKisa(new Date(e.bas)) + " – " + tarihKisa(son)
        }
        var b = new Date(e.bas), s = new Date(e.bit)
        return ayniGun(b, s) ? saatYazi(e.bas) + " – " + saatYazi(e.bit) : tarihKisa(b) + " " + saatYazi(e.bas) + " – " + tarihKisa(s) + " " + saatYazi(e.bit)
    }
    function renkZemin(r) { return Tema.saydam(Qt.color(r), Tema.koyu ? 0.34 : 0.20) }
    function renkYazi(r) { return Tema.koyu ? Qt.lighter(r, 1.35) : Qt.darker(r, 1.55) }

    // Görünür aralık ve etkinlikler (arka uç sürümü değişince yeniden okunur)
    readonly property date aralikBas: gorunum === 0 ? gunBasi(odak) : gorunum === 1 ? haftaBasi(odak)
                                     : gorunum === 2 ? ayIzgaraBasi(odak) : new Date(odak.getFullYear(), 0, 1)
    readonly property date aralikBit: gorunum === 0 ? gunEkle(aralikBas, 1) : gorunum === 1 ? gunEkle(aralikBas, 7)
                                     : gorunum === 2 ? gunEkle(aralikBas, 42) : new Date(odak.getFullYear() + 1, 0, 1)
    readonly property var etkinlikler: { Takvim.surum; return gorunum === 3 ? [] : Takvim.etkinlikler(aralikBas.getTime(), aralikBit.getTime()) }
    readonly property var aramaSonuc: { Takvim.surum; return arama.length >= 2 ? Takvim.ara(arama) : [] }
    readonly property var seciliEtkinlik: { for (var i = 0; i < etkinlikler.length; i++) if (etkinlikler[i].kimlik === secili) return etkinlikler[i]; return null }

    function gunEtkinlikleri(g) {
        var b = gunBasi(g).getTime(), s = gunEkle(gunBasi(g), 1).getTime()
        return etkinlikler.filter(function (e) { return e.bas < s && (e.bit > b || (e.bit === e.bas && e.bas >= b)) })
    }
    function ileri(n) {
        var d = odak
        if (gorunum === 0) odak = gunEkle(d, n)
        else if (gorunum === 1) odak = gunEkle(d, 7 * n)
        else if (gorunum === 2) odak = new Date(d.getFullYear(), d.getMonth() + n, Math.min(d.getDate(), 28))
        else odak = new Date(d.getFullYear() + n, d.getMonth(), 1)
    }
    function bugun() { odak = new Date(); if (gorunum <= 1) Qt.callLater(function () { if (gorunumYukleyici.item && gorunumYukleyici.item.simdiyeKaydir) gorunumYukleyici.item.simdiyeKaydir() }) }
    function gunuAc(d) { odak = d; gorunum = 0 }

    // Yeni etkinlik: başlangıç/bitiş ms; tümGün
    function yeniEtkinlik(bas, bit, tumGun) {
        if (!yazilabilir.length) { iletisim.bilgi("Etkinlik eklenemiyor", "Yazılabilir bir takvim yok."); return }
        if (bas === undefined) {
            var s = new Date(); s.setMinutes(0, 0, 0); s = new Date(s.getTime() + 3600000)
            var g = gunBasi(odak)
            if (!ayniGun(g, new Date())) s = new Date(g.getFullYear(), g.getMonth(), g.getDate(), 9, 0)
            bas = s.getTime(); bit = bas + 3600000; tumGun = false
        }
        duzenleyici.ac({ takvim: Takvim.varsayilanTakvim(), dosya: "", baslik: "", konum: "", not: "", tumGun: !!tumGun,
                         bas: bas, bit: bit, tekrar: "", uyari: tumGun ? -1 : 15, ozgunBas: 0, tekrarli: false })
    }
    function duzenle(e) { if (e) { secili = e.kimlik; duzenleyici.ac(e) } }
    // Sürükle-bırak sonucu: yalnız zaman değişir. Tekrarlanan etkinlikte macOS gibi sorulur.
    signal tasimaBitti()
    function tekrarSor(e, soru, yalnizBu, f, iptal) { tekrarSoru.ac(e, soru, yalnizBu, f, iptal) }
    function zamanDegistir(e, bas, bit, tumGun) {
        if (!e || e.saltOkunur || (bas === e.bas && bit === e.bit && tumGun === e.tumGun)) { tasimaBitti(); return }
        function uygula(kapsam) {
            var h = Takvim.zamanDegistir(e.takvim, e.dosya, e.tekrarli ? e.ozgunBas : 0, bas, bit, tumGun, kapsam)
            tasimaBitti()
            if (h) iletisim.bilgi("Etkinlik taşınamadı", h)
        }
        if (e.tekrarli) tekrarSoru.ac(e, "Taşıma", true, uygula, function () { tasimaBitti() })
        else uygula("seri")
    }
    function silSor(e) {
        if (!e || e.saltOkunur) return
        if (e.tekrarli) tekrarSil.ac(e)
        else
            iletisim.soru("“" + e.baslik + "” silinsin mi?", e.takvimAd + " · " + aralikYazi(e), "Sil",
                          function () { Takvim.sil(e.takvim, e.dosya, false, e.ozgunBas); secili = "" }, { tehlike: true })
    }

    // ── Kısayollar ────────────────────────────────────────────
    Shortcut { sequence: StandardKey.New; onActivated: uyg.yeniEtkinlik() }
    Shortcut { sequence: "Ctrl+T"; onActivated: uyg.bugun() }
    Shortcut { sequence: "Ctrl+1"; onActivated: uyg.gorunum = 0 }
    Shortcut { sequence: "Ctrl+2"; onActivated: uyg.gorunum = 1 }
    Shortcut { sequence: "Ctrl+3"; onActivated: uyg.gorunum = 2 }
    Shortcut { sequence: "Ctrl+4"; onActivated: uyg.gorunum = 3 }
    Shortcut { sequence: "Ctrl+Right"; onActivated: uyg.ileri(1) }
    Shortcut { sequence: "Ctrl+Left"; onActivated: uyg.ileri(-1) }
    Shortcut { sequence: StandardKey.Find; onActivated: aramaAlani.forceActiveFocus() }
    Shortcut { sequence: "Ctrl+R"; onActivated: Takvim.esitle() }
    Shortcut { sequences: [StandardKey.Delete, "Backspace"]; enabled: !!uyg.seciliEtkinlik && !duzenleyici.opened && !aramaAlani.activeFocus
               onActivated: uyg.silSor(uyg.seciliEtkinlik) }

    // ── Araç çubuğu ───────────────────────────────────────────
    solAraclar: [
        SimgeDugme { id: esitleDugme; kod: 0xF0450; anchors.verticalCenter: parent.verticalCenter; etkin: !Takvim.esitleniyor
                     onTiklandi: Takvim.esitle()
                     RotationAnimation on rotation { running: Takvim.esitleniyor; from: 0; to: 360; duration: 900; loops: Animation.Infinite
                                                     onRunningChanged: if (!running) esitleDugme.rotation = 0 } },
        SimgeDugme { kod: Tema.i.arti; anchors.verticalCenter: parent.verticalCenter; onTiklandi: uyg.yeniEtkinlik() }
    ]
    araclar: [
        Sekmeler { anchors.verticalCenter: parent.verticalCenter; secenekler: ["Gün", "Hafta", "Ay", "Yıl"]; secili: uyg.gorunum
                   onSecildi: (i) => uyg.gorunum = i },
        Item { width: 14; height: 1 },
        Alan { id: aramaAlani; width: 190; simge: Tema.i.ara; placeholderText: "Ara"; anchors.verticalCenter: parent.verticalCenter
               onTextChanged: uyg.arama = text.trim()
               Keys.onEscapePressed: { text = ""; focus = false } }
    ]

    // ── Kenar çubuğu ──────────────────────────────────────────
    kenarIcerik: [
        Item {
            anchors.fill: parent
            Kaydirma {
                id: kenarListe
                anchors.top: parent.top; anchors.bottom: kenarAlt.top
                width: parent.width; bosluk: 12
                Column {
                    width: parent.width; spacing: 14
                    // Hesap yok: dürüst bilgi + tek tık hesap ekleme
                    Rectangle {
                        visible: !Takvim.hesapVar
                        width: parent.width; height: hk.height + 24; radius: 10
                        color: Tema.saydam(Tema.vurgu, 0.10); border.color: Tema.saydam(Tema.vurgu, 0.30)
                        Column { id: hk; x: 12; y: 12; width: parent.width - 24; spacing: 8
                            Text { width: parent.width; wrapMode: Text.WordWrap; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 12
                                   text: "Takvimlerinizi iCloud, Google, Nextcloud ya da Fastmail ile eşitlemek için bir hesap ekleyin." }
                            Dugme { yazi: "Hesap Ekle"; birincil: true; onTiklandi: Takvim.hesapEkle() } }
                    }
                    Repeater {
                        model: { var g = []; Takvim.takvimler.forEach(function (t) { if (g.indexOf(t.hesapAd) < 0) g.push(t.hesapAd) }); return g }
                        Column {
                            id: grup
                            required property var modelData
                            width: parent.width; spacing: 2
                            Text { text: grup.modelData; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 11; font.weight: Font.DemiBold
                                   leftPadding: 4; bottomPadding: 3; width: parent.width; elide: Text.ElideRight }
                            Repeater {
                                model: Takvim.takvimler.filter(function (t) { return t.hesapAd === grup.modelData })
                                Rectangle {
                                    id: ts
                                    required property var modelData
                                    width: parent.width; height: 28; radius: 6
                                    color: tm.containsMouse ? Tema.uzerinde : "transparent"
                                    Rectangle {
                                        id: kutu
                                        x: 6; anchors.verticalCenter: parent.verticalCenter
                                        width: 16; height: 16; radius: 4
                                        color: ts.modelData.gorunur ? ts.modelData.renk : "transparent"
                                        border.width: 2; border.color: ts.modelData.renk
                                        Simge { anchors.centerIn: parent; visible: ts.modelData.gorunur; kod: Tema.i.tik; boyut: 13; color: "white" }
                                        MouseArea { anchors.fill: parent; anchors.margins: -4; cursorShape: Qt.PointingHandCursor
                                                    onClicked: Takvim.gorunurAyarla(ts.modelData.kimlik, !ts.modelData.gorunur) }
                                    }
                                    Text { anchors.left: kutu.right; anchors.leftMargin: 9; anchors.right: kilit.left; anchors.rightMargin: 4
                                           anchors.verticalCenter: parent.verticalCenter; elide: Text.ElideRight
                                           text: ts.modelData.ad; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 13 }
                                    Simge { id: kilit; visible: ts.modelData.saltOkunur; kod: Tema.i.kilit; boyut: 12; color: Tema.metin3
                                            anchors.right: parent.right; anchors.rightMargin: 8; anchors.verticalCenter: parent.verticalCenter }
                                    MouseArea {
                                        id: tm; anchors.fill: parent; anchors.leftMargin: 26; hoverEnabled: true
                                        acceptedButtons: Qt.LeftButton | Qt.RightButton
                                        onClicked: (m) => { if (m.button === Qt.RightButton) uyg.takvimMenusu(ts.modelData, ts.mapToItem(null, m.x, m.y))
                                                            else Takvim.gorunurAyarla(ts.modelData.kimlik, !ts.modelData.gorunur) }
                                    }
                                }
                            }
                        }
                    }
                    Text { text: "+ Takvim Ekle"; color: Tema.vurgu; font.family: Tema.yazi; font.pixelSize: 12; leftPadding: 6
                           MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                       onClicked: iletisim.soru("Yeni takvim", "Bu bilgisayarda yeni bir takvim oluşturulur.", "Oluştur",
                                                                function (ad) { Takvim.takvimEkle(ad, "") }, { alan: true, varsayilan: "Takvim" }) } }
                }
            }
            Column {
                id: kenarAlt
                anchors.bottom: parent.bottom; anchors.bottomMargin: 10
                x: 10; width: parent.width - 20; spacing: 8
                MiniAy { width: parent.width; secili: uyg.odak; onSecildi: (d) => uyg.odak = d }
                Text {
                    width: parent.width; elide: Text.ElideRight; horizontalAlignment: Text.AlignHCenter
                    color: Takvim.hatalar.length ? Tema.turuncu : Tema.metin3; font.family: Tema.yazi; font.pixelSize: 11
                    visible: Takvim.hesapVar
                    text: Takvim.esitleniyor ? "Eşitleniyor…" : Takvim.hatalar.length ? "Eşitlenemedi: " + Takvim.hatalar[0]
                          : Takvim.sonEsitleme > 0 ? "Eşitlendi " + uyg.saatYazi(Takvim.sonEsitleme) : ""
                    MouseArea { anchors.fill: parent; enabled: Takvim.hatalar.length > 0
                                onClicked: iletisim.bilgi("Eşitleme sorunları", Takvim.hatalar.join("\n")) }
                }
            }
        }
    ]

    function takvimMenusu(t, nokta) {
        var l = [{ yazi: "Yalnız bu takvimi göster", eylem: function () {
                       Takvim.takvimler.forEach(function (x) { Takvim.gorunurAyarla(x.kimlik, x.kimlik === t.kimlik) }) } },
                 { yazi: "Tümünü göster", eylem: function () { Takvim.takvimler.forEach(function (x) { Takvim.gorunurAyarla(x.kimlik, true) }) } },
                 { ayrac: true },
                 { yazi: "Dışa Aktar…", eylem: function () { disaKaydet.takvim = t.kimlik; disaKaydet.currentFile = "file:///" + t.ad + ".ics"; disaKaydet.open() } }]
        if (t.yerel) {
            l.push({ yazi: "Yeniden Adlandır…", eylem: function () { iletisim.soru("Takvimi yeniden adlandır", "", "Kaydet", function (ad) { Takvim.takvimAdlandir(t.kimlik, ad) }, { alan: true, varsayilan: t.ad }) } })
            l.push({ yazi: "Renk", alt: Takvim.renkler.map(function (r, i) {
                return { yazi: ["Kırmızı", "Turuncu", "Sarı", "Yeşil", "Mavi", "Mor", "Kahverengi", "Açık mavi", "Pembe"][i] || r, tik: r === t.renk,
                         eylem: function () { Takvim.takvimRenk(t.kimlik, r) } } }) })
            l.push({ ayrac: true })
            l.push({ yazi: "Sil…", eylem: function () {
                iletisim.soru("“" + t.ad + "” silinsin mi?", "Bu takvim ve içindeki bütün etkinlikler bu bilgisayardan silinir.", "Sil",
                              function () { Takvim.takvimSil(t.kimlik) }, { tehlike: true }) } })
        }
        menu.goster(nokta.x, nokta.y, l)
    }

    // ── İçerik ────────────────────────────────────────────────
    Item {
        anchors.fill: parent

        // Başlık: "Kasım 2026" ve gezinme
        Item {
            id: baslik
            width: parent.width; height: 58
            Row {
                x: 22; anchors.verticalCenter: parent.verticalCenter; spacing: 8
                Text { text: uyg.gorunum === 3 ? String(uyg.odak.getFullYear())
                             : uyg.gorunum === 0 ? uyg.odak.getDate() + " " + uyg.aylar[uyg.odak.getMonth()]
                             : uyg.aylar[uyg.odak.getMonth()]
                       color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 26; font.weight: Font.Bold }
                Text { visible: uyg.gorunum !== 3; text: uyg.odak.getFullYear() + (uyg.gorunum === 0 ? "  " + uyg.gunAdi(uyg.odak) : "")
                       color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 26; anchors.baseline: parent.children[0].baseline }
            }
            Row {
                anchors.right: parent.right; anchors.rightMargin: 18; anchors.verticalCenter: parent.verticalCenter; spacing: 4
                SimgeDugme { kod: 0xF0141; onTiklandi: uyg.ileri(-1) }
                Dugme { yazi: "Bugün"; implicitWidth: 64; onTiklandi: uyg.bugun() }
                SimgeDugme { kod: 0xF0142; onTiklandi: uyg.ileri(1) }
            }
        }

        Loader {
            id: gorunumYukleyici
            anchors.top: baslik.bottom; anchors.bottom: parent.bottom
            width: parent.width
            visible: uyg.arama.length < 2
            sourceComponent: uyg.gorunum === 3 ? yilBil : uyg.gorunum === 2 ? ayBil : haftaBil
        }
        Component { id: ayBil; AyGorunum {} }
        Component { id: haftaBil; HaftaGorunum { gunSayisi: uyg.gorunum === 0 ? 1 : 7 } }
        Component { id: yilBil; YilGorunum {} }

        // Arama sonuçları
        Item {
            anchors.top: baslik.bottom; anchors.bottom: parent.bottom; width: parent.width
            visible: uyg.arama.length >= 2
            Text { anchors.centerIn: parent; visible: uyg.aramaSonuc.length === 0; text: "“" + uyg.arama + "” için etkinlik bulunamadı"
                   color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 14 }
            ListView {
                anchors.fill: parent; anchors.margins: 12; clip: true; spacing: 2
                model: uyg.aramaSonuc
                C.ScrollBar.vertical: C.ScrollBar {}
                delegate: Rectangle {
                    id: as
                    required property var modelData
                    width: ListView.view.width; height: 52; radius: 8
                    color: am.containsMouse ? Tema.uzerinde : "transparent"
                    Rectangle { x: 10; width: 4; height: 34; radius: 2; anchors.verticalCenter: parent.verticalCenter; color: as.modelData.renk }
                    Column { x: 24; anchors.verticalCenter: parent.verticalCenter; spacing: 2; width: parent.width - 200
                        Text { text: as.modelData.baslik; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 13; font.weight: Font.DemiBold; elide: Text.ElideRight; width: parent.width }
                        Text { text: as.modelData.takvimAd + (as.modelData.konum ? " · " + as.modelData.konum : ""); color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 11; elide: Text.ElideRight; width: parent.width } }
                    Column { anchors.right: parent.right; anchors.rightMargin: 14; anchors.verticalCenter: parent.verticalCenter; spacing: 2
                        Text { anchors.right: parent.right; text: uyg.tarihYazi(new Date(as.modelData.bas)); color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 12 }
                        Text { anchors.right: parent.right; text: as.modelData.tumGun ? "Tüm gün" : uyg.saatYazi(as.modelData.bas); color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 11 } }
                    MouseArea { id: am; anchors.fill: parent; hoverEnabled: true
                                onClicked: { uyg.odak = new Date(as.modelData.bas); uyg.secili = as.modelData.kimlik; uyg.gorunum = 1; aramaAlani.text = "" } }
                }
            }
        }
    }

    // ── Pencereler ────────────────────────────────────────────
    EtkinlikDuzen { id: duzenleyici }
    // Tekrarlanan etkinliği silme: yalnız bu tarih mi, bütün tekrarlar mı (macOS gibi üç düğme)
    C.Popup {
        id: tekrarSil
        property var e: null
        function ac(x) { e = x; open() }
        parent: C.Overlay.overlay
        modal: true; dim: true; width: 420; padding: 22
        x: (parent.width - width) / 2; y: 70
        C.Overlay.modal: Rectangle { color: "#40000000" }
        background: Rectangle { radius: 12; color: Tema.koyu ? "#2C2C2E" : "#FFFFFF"; border.color: Tema.cizgi }
        contentItem: Column {
            spacing: 12
            Text { width: parent.width; wrapMode: Text.WordWrap; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 15; font.weight: Font.Bold
                   text: tekrarSil.e ? "“" + tekrarSil.e.baslik + "” tekrarlanan bir etkinlik" : "" }
            Text { width: parent.width; wrapMode: Text.WordWrap; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 13
                   text: "Yalnız bu tarihteki etkinliği mi, bütün tekrarları mı silmek istiyorsunuz?" }
            Row { anchors.right: parent.right; spacing: 8
                Dugme { yazi: "Vazgeç"; onTiklandi: tekrarSil.close() }
                Dugme { yazi: "Tüm Tekrarları Sil"; tehlike: true
                        onTiklandi: { var e = tekrarSil.e; tekrarSil.close(); Takvim.sil(e.takvim, e.dosya, false, e.ozgunBas); uyg.secili = "" } }
                Dugme { yazi: "Yalnız Bunu Sil"; birincil: true
                        onTiklandi: { var e = tekrarSil.e; tekrarSil.close(); Takvim.sil(e.takvim, e.dosya, true, e.ozgunBas); uyg.secili = "" } } }
        }
    }
    // Tekrarlanan etkinliği değiştirme (sürükleme ya da düzenleme): yalnız bu mu, bundan sonrakiler mi (macOS gibi)
    C.Popup {
        id: tekrarSoru
        property var e: null
        property string soru: ""
        property bool yalnizBuVar: true
        property bool ilk: false          // serinin ilk tekrarı: "gelecekteki" = bütün seri
        property var geri: null
        property var vazgec: null
        property bool secildi: false
        function ac(x, metin, yalnizBu, f, iptal) {
            e = x; soru = metin; yalnizBuVar = yalnizBu; geri = f; vazgec = iptal || null; secildi = false
            var s = Takvim.etkinlik(x.takvim, x.dosya)
            ilk = !!s.ilkTekrar && s.ilkTekrar >= x.ozgunBas
            open()
        }
        function sec(kapsam) { secildi = true; var f = geri; close(); if (f) f(kapsam) }
        onClosed: { if (!secildi && vazgec) vazgec() }
        parent: C.Overlay.overlay
        modal: true; dim: true; width: 440; padding: 22
        x: (parent.width - width) / 2; y: 70
        C.Overlay.modal: Rectangle { color: "#40000000" }
        background: Rectangle { radius: 12; color: Tema.koyu ? "#2C2C2E" : "#FFFFFF"; border.color: Tema.cizgi }
        contentItem: Column {
            spacing: 12
            Text { width: parent.width; wrapMode: Text.WordWrap; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 15; font.weight: Font.Bold
                   text: tekrarSoru.e ? "“" + tekrarSoru.e.baslik + "” tekrarlanan bir etkinlik" : "" }
            Text { width: parent.width; wrapMode: Text.WordWrap; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 13
                   text: tekrarSoru.soru + (tekrarSoru.yalnizBuVar ? " yalnız bu tarihe mi, bundan sonraki bütün tekrarlara mı uygulansın?"
                                                                     : " bundan sonraki bütün tekrarlara uygulanır (tekrar kuralı değişti).") }
            Row { anchors.right: parent.right; spacing: 8
                Dugme { yazi: "Vazgeç"; onTiklandi: tekrarSoru.close() }
                Dugme { yazi: tekrarSoru.ilk ? "Tüm Etkinlikler" : "Gelecekteki Tüm Etkinlikler"; birincil: !tekrarSoru.yalnizBuVar
                        onTiklandi: tekrarSoru.sec("gelecek") }
                Dugme { visible: tekrarSoru.yalnizBuVar; yazi: "Yalnız Bu Etkinlik"; birincil: true; onTiklandi: tekrarSoru.sec("bu") } }
        }
    }
    Iletisim { id: iletisim }
    AcilirMenu { id: menu }
    FileDialog {
        id: disaKaydet
        property string takvim: ""
        title: "Takvimi Dışa Aktar"; fileMode: FileDialog.SaveFile; nameFilters: ["Takvim dosyası (*.ics)"]
        onAccepted: { var h = Takvim.disaAktar(takvim, selectedFile.toString()); if (h) iletisim.bilgi("Dışa aktarılamadı", h) }
    }
    FileDialog {
        id: iceAc
        title: "Takvim Dosyası İçe Aktar"; nameFilters: ["Takvim dosyası (*.ics *.ical *.ifb)", "Tüm dosyalar (*)"]
        onAccepted: uyg.iceAktarSor(selectedFile.toString())
    }
    Shortcut { sequence: "Ctrl+I"; onActivated: iceAc.open() }

    // .ics içe aktarma (Dosyalar'dan açılan dosya ya da Ctrl+I)
    function iceAktarSor(yol) {
        var o = Takvim.iceAktarOnizle(yol)
        if (o.hata) { iletisim.bilgi("İçe aktarılamadı", o.hata); return }
        iceAktarma.bilgi = o
        iceAktarma.open()
    }
    C.Popup {
        id: iceAktarma
        property var bilgi: ({})
        parent: C.Overlay.overlay
        modal: true; dim: true; width: 400; padding: 22
        x: (parent.width - width) / 2; y: 70
        C.Overlay.modal: Rectangle { color: "#40000000" }
        background: Rectangle { radius: 12; color: Tema.koyu ? "#2C2C2E" : "#FFFFFF"; border.color: Tema.cizgi }
        contentItem: Column {
            spacing: 12
            Text { width: parent.width; wrapMode: Text.WordWrap; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 15; font.weight: Font.Bold
                   text: iceAktarma.bilgi.sayi === 1 ? "“" + iceAktarma.bilgi.ilk + "” eklensin mi?" : iceAktarma.bilgi.sayi + " etkinlik eklensin mi?" }
            Text { width: parent.width; wrapMode: Text.WordWrap; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 12
                   text: "“" + (iceAktarma.bilgi.ad || "") + "” dosyasındaki etkinlikler seçtiğiniz takvime eklenir." }
            Secici { id: iceHedef; width: parent.width
                     secenekler: uyg.yazilabilir.map(function (t) { return { ad: t.ad + (t.yerel ? "" : "  —  " + t.hesapAd), deger: t.kimlik } })
                     Component.onCompleted: currentIndex = 0 }
            Row { anchors.right: parent.right; spacing: 8
                Dugme { yazi: "Vazgeç"; onTiklandi: iceAktarma.close() }
                Dugme { yazi: "Ekle"; birincil: true; etkin: iceHedef.currentIndex >= 0
                        onTiklandi: { var h = Takvim.iceAktar(iceAktarma.bilgi.yol, String(iceHedef.currentValue)); iceAktarma.close()
                                      if (h) iletisim.bilgi("İçe aktarılamadı", h); else { var d = new Date(); uyg.gorunum = 2 } } } }
        }
    }
    function argumanlariIsle(l) {
        for (var i = 0; i < l.length; i++) {
            var a = String(l[i])
            if (/\.(ics|ical|ifb)$/i.test(a) || a.indexOf("file://") === 0) { iceAktarSor(a); return }
        }
    }
    Component.onCompleted: Qt.callLater(function () { uyg.argumanlariIsle(Uyg.argumanlar) })
    Connections { target: Uyg; function onIstendi(a) { uyg.argumanlariIsle(a) } }
}
