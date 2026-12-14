import QtQuick
import QtQuick.Controls.Basic as C
import QtCore
import Angora

// Fotoğraflar: iPadOS Fotoğraflar düzeni. Kenar çubuğunda Kitaplık, Anılar, Favoriler, ortam türleri, albümler ve
// Son Silinenler; Kitaplık'ta altta Yıllar / Aylar / Günler / Tüm Fotoğraflar seçicisi. Arka uç 'Fotograflar'
// (angora/fotograflar_arka.py): klasör izleme, küçük resim önbelleği, albümler, 30 günlük Son Silinenler, düzenleme.
Pencere {
    id: p
    title: gorunum === "kitaplik" ? "Kitaplık" : gorunum === "albumler" ? "Albümler" : Fotograflar.secimBasligi
    altBaslik: secMod ? (seciliSayi ? seciliSayi + " öğe seçildi" : "Öğe seçin")
               : gorunum === "albumler" ? "" : aktifModel.sayi === 0 ? "" : sayiYazi(aktifModel.sayi)
    width: 1180; height: 760
    minimumWidth: 480; minimumHeight: 420
    kenarCubuguVar: true
    kenarGenislik: 232

    property string gorunum: "kitaplik"          // kitaplik | albumler | secim
    property string kitaplikKip: "tum"           // yillar | aylar | gunler | tum
    property string secimKimlik: ""
    property bool secMod: false
    property var secili: ({})
    property int seciliSayi: 0
    property var _secimTaban: ({})
    readonly property bool duzenlemeVar: Fotograflar.duzenlemeVar()
    readonly property var aktifModel: gorunum === "secim" ? Fotograflar.secim : Fotograflar.kitaplik
    readonly property bool silinenler: gorunum === "secim" && secimKimlik === "silinenler"
    readonly property bool izgaraGorunur: (gorunum === "kitaplik" && kitaplikKip === "tum") || gorunum === "secim"
    readonly property var aktifIzgara: gorunum === "secim" ? secimIzgara : tumIzgara

    Settings { category: "fotograflar"; property alias kitaplikKip: p.kitaplikKip; property alias seviye: tumIzgara.seviye }

    function sayiYazi(n) { return n + " öğe" }
    function secimAc(kimlik) {
        secModKapat()
        secimKimlik = kimlik
        Fotograflar.goster(kimlik)
        gorunum = "secim"
        secimIzgara._ilk = true
        Qt.callLater(secimIzgara.sonaGit)
    }
    function kitapligaGit(kip) { secModKapat(); gorunum = "kitaplik"; if (kip) kitaplikKip = kip }
    function ac(model, i, hucre) {
        gor.geriYazi = p.title
        gor.silinenler = p.silinenler
        gor.ac(model, i, hucre)
    }
    function goruntuleyiciKapandi() { icerik.forceActiveFocus() }
    function hucreBul(i) {
        if (gorunum === "secim") return secimIzgara.hucre(i)
        if (gorunum === "kitaplik" && kitaplikKip === "tum") return tumIzgara.hucre(i)
        if (gorunum === "kitaplik" && kitaplikKip === "gunler") return gunler.gunHucresi(i)
        return null
    }
    // Dışarıdan açılan dosya (ekran görüntüsü önizlemesi, Kamera'nın son çekimi): kitaplıktaysa orada açılır
    property string _bekleyen: ""
    function disaridanAc(yol) {
        if (!yol) return
        if (yol.indexOf("file://") === 0) yol = decodeURIComponent(yol.substring(7))
        if (Fotograflar.yukleniyor) { _bekleyen = yol; return }
        Fotograflar.tara()
        var i = Fotograflar.kitaplik.indeks(yol)
        if (i >= 0) { kitapligaGit("tum"); Qt.callLater(function () { p.ac(Fotograflar.kitaplik, i, tumIzgara.hucre(i)) }) }
        else { secimAc("dosya:" + yol); Qt.callLater(function () { if (Fotograflar.secim.sayi) p.ac(Fotograflar.secim, 0, null) }) }
    }
    Connections {
        target: Fotograflar
        function onYukleniyorDegisti() { if (!Fotograflar.yukleniyor && p._bekleyen) { var y = p._bekleyen; p._bekleyen = ""; p.disaridanAc(y) } }
        function onBildirim(b, m) { iletisim.bilgi(b, m) }
    }
    Connections { target: Uyg; function onIstendi(a) { if (a.length) p.disaridanAc(a[0]) } }
    Component.onCompleted: { icerik.forceActiveFocus(); if (Uyg.argumanlar.length) disaridanAc(Uyg.argumanlar[0]) }

    // ── Seçim ──────────────────────────────────────────────────
    function secModAc() { secMod = true; secili = ({}); seciliSayi = 0 }
    function secModKapat() { secMod = false; secili = ({}); seciliSayi = 0 }
    function secDegistir(yol) {
        var s = Object.assign({}, secili)
        if (s[yol]) delete s[yol]; else s[yol] = true
        secili = s; seciliSayi = Object.keys(s).length
    }
    function aralikSec(model, a, b) {
        if (!_aralikta) { _aralikta = true; _secimTaban = Object.assign({}, secili); _aralikDurum = !secili[model.oge(a).yol] }
        var s = Object.assign({}, _secimTaban), l = model.aralik(a, b)
        for (var i = 0; i < l.length; i++) { if (_aralikDurum) s[l[i]] = true; else delete s[l[i]] }
        secili = s; seciliSayi = Object.keys(s).length
    }
    property bool _aralikta: false
    property bool _aralikDurum: true
    function tumunuSec() {
        var l = aktifModel.tumYollar(), s = {}
        for (var i = 0; i < l.length; i++) s[l[i]] = true
        secili = s; seciliSayi = l.length
    }
    function seciliYollar() { return Object.keys(secili) }

    // ── Eylemler ───────────────────────────────────────────────
    function soru(b, m, onay, fn, sec) { iletisim.soru(b, m, onay, fn, sec) }
    function favoriDegistir(yollar, acik) { Fotograflar.favori(yollar, acik) }
    function silSor(yollar) {
        if (!yollar.length) return
        var n = yollar.length
        iletisim.soru(n === 1 ? "Bu öğe silinsin mi?" : n + " öğe silinsin mi?",
                      "Son Silinenler'e taşınır; 30 gün içinde oradan kurtarabilirsiniz.", n === 1 ? "Sil" : n + " Öğeyi Sil",
                      function () { Fotograflar.sil(yollar); p.secModKapat() }, { tehlike: true })
    }
    function kaliciSor(yollar) {
        if (!yollar.length) return
        var n = yollar.length
        iletisim.soru(n === 1 ? "Bu öğe kalıcı olarak silinsin mi?" : n + " öğe kalıcı olarak silinsin mi?",
                      "Bu işlem geri alınamaz.", "Kalıcı Olarak Sil",
                      function () { Fotograflar.kaliciSil(yollar); p.secModKapat() }, { tehlike: true })
    }
    function duzenle(yol) { duz.ac(yol) }
    function yeniAlbum(yollar) {
        iletisim.soru("Yeni Albüm", yollar.length ? yollar.length + " öğe bu albüme eklenecek." : "", "Kaydet", function (ad) {
            var k = Fotograflar.albumOlustur(ad)
            if (yollar.length) Fotograflar.albumeEkle(k, yollar)
            p.secModKapat()
        }, { alan: true, varsayilan: "Yeni Albüm" })
    }
    function albumHedefleri(yollar) {
        var l = Fotograflar.kullaniciAlbumleri().map(function (a) {
            return { yazi: a.ad, simge: 0xF02F9, eylem: function () { Fotograflar.albumeEkle(a.kimlik, yollar); p.secModKapat() } } })
        if (l.length) l.push({ ayrac: true })
        l.push({ yazi: "Yeni Albüm…", simge: Tema.i.arti, eylem: function () { p.yeniAlbum(yollar) } })
        return l
    }
    function albumMenusu(a, x, y) {
        menu.goster(x, y, [
            { yazi: "Yeniden Adlandır…", simge: Tema.i.duzenle, eylem: function () {
                iletisim.soru("Albümü yeniden adlandır", "", "Kaydet", function (ad) { Fotograflar.albumAdi(a.kimlik, ad) }, { alan: true, varsayilan: a.ad }) } },
            { ayrac: true },
            { yazi: "Albümü Sil…", simge: Tema.i.cop, eylem: function () {
                iletisim.soru("“" + a.ad + "” albümü silinsin mi?", "İçindeki fotoğraflar silinmez; kitaplıkta kalır.", "Albümü Sil",
                              function () { if (p.secimKimlik === a.kimlik) p.kitapligaGit(); Fotograflar.albumSil(a.kimlik) }, { tehlike: true }) } }])
    }
    // Paylaş: NitroDrop ile yakındaki aygıtlar (Dosyalar ile aynı hizmet); düzenlenmiş fotoğrafın işlenmiş hâli gider
    function nitroDropHedefleri(yollar) {
        var drop = Dosya.drop, l = []
        if (!drop || !drop.hazir) return [{ yazi: "NitroDrop kapalı — Ayarlar'dan açın", eylem: function () { Sistem.ayarlariAc("nitrodrop") } }]
        var cl = drop.cihazlar, dr = drop.durum || {}
        if (dr.apple === true && dr.apple_istege_bagli === true) drop.appleAra(120)
        var dosyalar = Fotograflar.gorunenler(yollar)
        for (var c = 0; c < cl.length; c++) (function (h) {
            l.push({ yazi: h.ad, simge: h.logo || 0, uygSimge: h.logo ? "" : h.logoYol, eylem: function () { drop.gonder(h.kimlik, dosyalar) } }) })(cl[c])
        if (dr.apple === true && dr.apple_durum !== "ready" && dr.kart_uygun === true)
            l.push({ yazi: "iPhone ve Mac aranıyor… menüyü az sonra yeniden açın", devre: true })
        if (l.length === 0) l.push({ yazi: "Yakınlarda aygıt bulunamadı", devre: true })
        return l
    }
    function paylasMenusu(yollar, x, y) {
        var tek = yollar.length === 1, o = tek ? Fotograflar.bilgi(yollar[0]) : null
        var l = [{ yazi: "NitroDrop", simge: Tema.i.paylas, alt: nitroDropHedefleri(yollar) },
                 { yazi: "Albüme Ekle", simge: 0xF02F9, alt: albumHedefleri(yollar) }]
        if (tek && o && !o.video) {
            l.push({ ayrac: true })
            l.push({ yazi: "Fotoğrafı Kopyala", simge: Tema.i.kopyala, eylem: function () { Fotograflar.resmiKopyala(yollar[0]) } })
            l.push({ yazi: "Duvar Kâğıdı Yap", simge: Tema.i.resim, eylem: function () { Sistem.ayarla("duvar", Fotograflar.gorunenler(yollar)[0]) } })
        }
        if (tek) l.push({ yazi: "Dosyalar'da Göster", simge: Tema.i.klasor, eylem: function () { Sistem.calistir(["angora-dosyalar", "--bilgi", yollar[0]]) } })
        menu.goster(x, y, l)
    }
    function ogeMenusu(model, i, x, y) {
        var o = model.oge(i), yollar = secMod && secili[o.yol] ? seciliYollar() : [o.yol]
        if (silinenler) {
            menu.goster(x, y, [{ yazi: "Kurtar", simge: 0xF099B, eylem: function () { Fotograflar.kurtar(yollar); p.secModKapat() } },
                               { ayrac: true },
                               { yazi: "Kalıcı Olarak Sil…", simge: Tema.i.cop, eylem: function () { p.kaliciSor(yollar) } }])
            return
        }
        var l = [{ yazi: "Paylaş", simge: Tema.i.paylas, alt: nitroDropHedefleri(yollar) },
                 { yazi: o.favori ? "Favorilerden Çıkar" : "Favorilere Ekle", simge: o.favori ? 0xF02D5 : 0xF02D1,
                   eylem: function () { Fotograflar.favori(yollar, !o.favori) } },
                 { yazi: "Albüme Ekle", simge: 0xF02F9, alt: albumHedefleri(yollar) }]
        if (secimKimlik.indexOf("a:") === 0 && gorunum === "secim")
            l.push({ yazi: "Albümden Çıkar", simge: 0xF0374, eylem: function () { Fotograflar.albumdenCikar(p.secimKimlik, yollar); p.secModKapat() } })
        if (yollar.length === 1 && !o.video) {
            l.push({ ayrac: true })
            l.push({ yazi: "Fotoğrafı Kopyala", simge: Tema.i.kopyala, eylem: function () { Fotograflar.resmiKopyala(o.yol) } })
            if (duzenlemeVar) l.push({ yazi: "Düzenle", simge: 0xF062E, eylem: function () { p.duzenle(o.yol) } })
        }
        if (yollar.length === 1) l.push({ yazi: "Dosyalar'da Göster", simge: Tema.i.klasor, eylem: function () { Sistem.calistir(["angora-dosyalar", "--bilgi", o.yol]) } })
        l.push({ ayrac: true })
        l.push({ yazi: "Sil", simge: Tema.i.cop, eylem: function () { p.silSor(yollar) } })
        menu.goster(x, y, l)
    }

    Shortcut { sequence: "Ctrl+F"; onActivated: { aramaAlani.forceActiveFocus(); aramaAlani.selectAll() } }
    Shortcut { sequence: "Ctrl+A"; enabled: p.izgaraGorunur && !gor.visible; onActivated: { if (!p.secMod) p.secModAc(); p.tumunuSec() } }
    Shortcut { sequence: "Escape"; enabled: p.secMod && !gor.visible && !duz.visible; onActivated: p.secModKapat() }
    Shortcut { sequence: "Delete"; enabled: p.secMod && p.seciliSayi > 0 && !gor.visible; onActivated: p.silinenler ? p.kaliciSor(p.seciliYollar()) : p.silSor(p.seciliYollar()) }
    Shortcut { sequence: "Ctrl+1"; onActivated: p.kitapligaGit("yillar") }
    Shortcut { sequence: "Ctrl+2"; onActivated: p.kitapligaGit("aylar") }
    Shortcut { sequence: "Ctrl+3"; onActivated: p.kitapligaGit("gunler") }
    Shortcut { sequence: "Ctrl+4"; onActivated: p.kitapligaGit("tum") }
    Shortcut { sequences: ["Ctrl++", "Ctrl+="]; enabled: p.izgaraGorunur; onActivated: p.aktifIzgara.yakinlas(-1) }
    Shortcut { sequence: "Ctrl+-"; enabled: p.izgaraGorunur; onActivated: p.aktifIzgara.yakinlas(1) }
    Shortcut { sequence: "Ctrl+Shift+N"; onActivated: p.yeniAlbum(p.secMod ? p.seciliYollar() : []) }

    menuler: [
        { baslik: "Dosya", ogeler: [{ yazi: "Yeni Albüm…", kisayol: "Ctrl+Shift+N", eylem: function () { p.yeniAlbum(p.secMod ? p.seciliYollar() : []) } }] },
        { baslik: "Düzen", ogeler: [
            { yazi: p.secMod ? "Seçimi Bitir" : "Seç", eylem: function () { p.secMod ? p.secModKapat() : p.secModAc() }, devre: !p.izgaraGorunur },
            { yazi: "Tümünü Seç", kisayol: "Ctrl+A", eylem: function () { if (!p.secMod) p.secModAc(); p.tumunuSec() }, devre: !p.izgaraGorunur },
            { ayrac: true },
            { yazi: "Ara", kisayol: "Ctrl+F", eylem: function () { aramaAlani.forceActiveFocus() } }] },
        { baslik: "Görünüm", ogeler: [
            { yazi: "Yıllar", kisayol: "Ctrl+1", tik: p.gorunum === "kitaplik" && p.kitaplikKip === "yillar", eylem: function () { p.kitapligaGit("yillar") } },
            { yazi: "Aylar", kisayol: "Ctrl+2", tik: p.gorunum === "kitaplik" && p.kitaplikKip === "aylar", eylem: function () { p.kitapligaGit("aylar") } },
            { yazi: "Günler", kisayol: "Ctrl+3", tik: p.gorunum === "kitaplik" && p.kitaplikKip === "gunler", eylem: function () { p.kitapligaGit("gunler") } },
            { yazi: "Tüm Fotoğraflar", kisayol: "Ctrl+4", tik: p.gorunum === "kitaplik" && p.kitaplikKip === "tum", eylem: function () { p.kitapligaGit("tum") } },
            { ayrac: true },
            { yazi: "Yakınlaştır", kisayol: "Ctrl++", devre: !p.izgaraGorunur, eylem: function () { p.aktifIzgara.yakinlas(-1) } },
            { yazi: "Uzaklaştır", kisayol: "Ctrl+-", devre: !p.izgaraGorunur, eylem: function () { p.aktifIzgara.yakinlas(1) } }] }
    ]

    // ── Araç çubuğu ────────────────────────────────────────────
    araclar: [
        Alan {
            id: aramaAlani
            visible: !p.secMod
            width: p.width >= 760 ? 220 : 150
            simge: Tema.i.ara; placeholderText: "Ara"
            anchors.verticalCenter: parent ? parent.verticalCenter : undefined
            onTextChanged: aramaZaman.restart()
            onActiveFocusChanged: if (activeFocus && text) oneriKutusu.ac()
            Keys.onEscapePressed: { text = ""; focus = false; if (p.secimKimlik.indexOf("ara:") === 0) p.kitapligaGit() }
            Keys.onReturnPressed: { oneriKutusu.close(); if (text.trim()) p.secimAc("ara:" + text.trim()) }
            Keys.onDownPressed: oneriKutusu.ac()
            Timer {
                id: aramaZaman; interval: 260
                onTriggered: {
                    var t = aramaAlani.text.trim()
                    if (t) { p.secimAc("ara:" + t); oneriKutusu.ac() }
                    else { oneriKutusu.close(); if (p.secimKimlik.indexOf("ara:") === 0) p.kitapligaGit() }
                }
            }
        },
        Dugme {
            visible: p.secMod
            yazi: "Tümünü Seç"
            anchors.verticalCenter: parent ? parent.verticalCenter : undefined
            onTiklandi: p.tumunuSec()
        },
        Dugme {
            visible: p.izgaraGorunur && (p.aktifModel.sayi > 0 || p.secMod)
            yazi: p.secMod ? "Vazgeç" : "Seç"
            birincil: p.secMod
            anchors.verticalCenter: parent ? parent.verticalCenter : undefined
            onTiklandi: p.secMod ? p.secModKapat() : p.secModAc()
        }
    ]

    // ── Kenar çubuğu ───────────────────────────────────────────
    kenarIcerik: Flickable {
        anchors.fill: parent; anchors.margins: 8
        contentHeight: kk.height + 16; clip: true
        boundsBehavior: Flickable.StopAtBounds
        Column {
            id: kk
            width: parent.width; spacing: 1
            component KenarBaslik: Text { leftPadding: 10; topPadding: 14; bottomPadding: 4; color: Tema.metin3; font.family: Tema.yazi; font.pixelSize: 11; font.weight: Font.DemiBold }
            component KenarOge: Rectangle {
                id: ko
                property int kod
                property string yazi
                property int sayi: -1
                property bool sec: false
                property var menuFn: null
                signal tik()
                width: kk.width; height: p.tabletKipi ? 40 : 30; radius: 7
                color: sec ? Tema.secimSoluk : km.containsMouse ? Tema.uzerinde : "transparent"
                Simge { x: 9; width: 20; anchors.verticalCenter: parent.verticalCenter; kod: ko.kod; boyut: p.tabletKipi ? 20 : 17; color: Tema.vurgu }
                Text { x: 38; width: parent.width - 38 - 34; anchors.verticalCenter: parent.verticalCenter; text: ko.yazi; elide: Text.ElideRight
                       color: Tema.metin; font.family: Tema.yazi; font.pixelSize: p.tabletKipi ? 15 : 13 }
                Text { visible: ko.sayi >= 0; anchors.right: parent.right; anchors.rightMargin: 9; anchors.verticalCenter: parent.verticalCenter
                       text: ko.sayi; color: Tema.metin3; font.family: Tema.yazi; font.pixelSize: 12 }
                MouseArea { id: km; anchors.fill: parent; hoverEnabled: true; acceptedButtons: Qt.LeftButton | Qt.RightButton
                            onClicked: (m) => { if (m.button === Qt.RightButton && ko.menuFn) { var q = mapToItem(null, m.x, m.y); ko.menuFn(q.x, q.y) } else ko.tik() }
                            onPressAndHold: (m) => { if (ko.menuFn) { var q = mapToItem(null, m.x, m.y); ko.menuFn(q.x, q.y) } } }
                Accessible.role: Accessible.Button; Accessible.name: yazi
            }
            Item { width: 1; height: 4 }
            KenarOge { kod: 0xF0976; yazi: "Kitaplık"; sec: p.gorunum === "kitaplik"; onTik: p.kitapligaGit() }
            KenarOge { kod: 0xF02F9; yazi: "Albümler"; sec: p.gorunum === "albumler"; onTik: { p.secModKapat(); p.gorunum = "albumler" } }
            Repeater {
                model: Fotograflar.albumler.filter(function (a) { return a.kimlik === "favoriler" || a.kimlik === "son" })
                KenarOge { required property var modelData; kod: modelData.simge; yazi: modelData.ad; sayi: modelData.sayi
                           sec: p.gorunum === "secim" && p.secimKimlik === modelData.kimlik; onTik: p.secimAc(modelData.kimlik) }
            }
            KenarBaslik { text: "Ortam Türleri"; visible: ortam.count > 0 }
            Repeater {
                id: ortam
                model: Fotograflar.albumler.filter(function (a) { return a.otomatik && a.kimlik !== "favoriler" && a.kimlik !== "son" })
                KenarOge { required property var modelData; kod: modelData.simge; yazi: modelData.ad; sayi: modelData.sayi
                           sec: p.gorunum === "secim" && p.secimKimlik === modelData.kimlik; onTik: p.secimAc(modelData.kimlik) }
            }
            Item {
                width: kk.width; height: ab.height
                KenarBaslik { id: ab; text: "Albümlerim" }
                SimgeDugme { anchors.right: parent.right; anchors.bottom: parent.bottom; kod: Tema.i.arti; boyut: 15; width: 26; height: 24
                             ad: "Yeni Albüm"; onTiklandi: p.yeniAlbum([]) }
            }
            Repeater {
                model: Fotograflar.albumler.filter(function (a) { return !a.otomatik })
                KenarOge {
                    id: ka
                    required property var modelData
                    kod: 0xF024B; yazi: modelData.ad; sayi: modelData.sayi
                    sec: p.gorunum === "secim" && p.secimKimlik === modelData.kimlik
                    onTik: p.secimAc(modelData.kimlik)
                    menuFn: function (x, y) { p.albumMenusu(ka.modelData, x, y) }
                }
            }
            KenarBaslik { text: "Diğer" }
            KenarOge { kod: Tema.i.cop; yazi: "Son Silinenler"; sayi: Fotograflar.silinenSayi
                       sec: p.gorunum === "secim" && p.secimKimlik === "silinenler"; onTik: p.secimAc("silinenler") }
        }
    }

    // ── İçerik ─────────────────────────────────────────────────
    Item {
        id: icerik
        anchors.fill: parent
        focus: true
        readonly property real altBosluk: 76

        Izgara {
            id: tumIzgara
            anchors.fill: parent
            visible: p.gorunum === "kitaplik" && p.kitaplikKip === "tum"
            model: Fotograflar.kitaplik
            altBosluk: icerik.altBosluk
            secMod: p.secMod && visible
            secili: p.secili
            onAc: (i, h) => p.ac(Fotograflar.kitaplik, i, h)
            onSec: (i) => p.secDegistir(Fotograflar.kitaplik.oge(i).yol)
            onAralik: (a, b) => p.aralikSec(Fotograflar.kitaplik, a, b)
            onAralikBitti: p._aralikta = false
            onMenu: (i, x, y) => p.ogeMenusu(Fotograflar.kitaplik, i, x, y)
        }
        Gunler {
            id: gunler
            anchors.fill: parent
            visible: p.gorunum === "kitaplik" && p.kitaplikKip === "gunler"
            altBosluk: icerik.altBosluk
            onAc: (i, h) => p.ac(Fotograflar.kitaplik, i, h)
            onTumuneGit: (i) => { p.kitaplikKip = "tum"; Qt.callLater(function () { tumIzgara.grid.positionViewAtIndex(i, GridView.Beginning) }) }
        }
        Aylar {
            id: aylar
            anchors.fill: parent
            visible: p.gorunum === "kitaplik" && p.kitaplikKip === "aylar"
            altBosluk: icerik.altBosluk
            onSecildi: (d) => { p.kitaplikKip = "gunler"
                                var a = d.yil + "-" + ("0" + (["Ocak", "Şubat", "Mart", "Nisan", "Mayıs", "Haziran", "Temmuz", "Ağustos", "Eylül", "Ekim", "Kasım", "Aralık"].indexOf(d.ay) + 1)).slice(-2)
                                Qt.callLater(function () { gunler.aya(a) }) }
        }
        Aylar {
            id: yillar
            yillar: true
            anchors.fill: parent
            visible: p.gorunum === "kitaplik" && p.kitaplikKip === "yillar"
            altBosluk: icerik.altBosluk
            onSecildi: (d) => { p.kitaplikKip = "aylar"; Qt.callLater(function () { aylar.yila(d.yil) }) }
        }
        Izgara {
            id: secimIzgara
            anchors.fill: parent
            visible: p.gorunum === "secim"
            model: Fotograflar.secim
            ustBosluk: p.silinenler && Fotograflar.secim.sayi > 0 ? 58 : 0
            altBosluk: p.secMod ? icerik.altBosluk : 12
            tarihBasligi: !p.silinenler
            seviye: tumIzgara.seviye
            secMod: p.secMod && visible
            secili: p.secili
            onAc: (i, h) => p.ac(Fotograflar.secim, i, h)
            onSec: (i) => p.secDegistir(Fotograflar.secim.oge(i).yol)
            onAralik: (a, b) => p.aralikSec(Fotograflar.secim, a, b)
            onAralikBitti: p._aralikta = false
            onMenu: (i, x, y) => p.ogeMenusu(Fotograflar.secim, i, x, y)
        }
        AlbumlerSayfa {
            anchors.fill: parent
            visible: p.gorunum === "albumler"
            p: p
        }

        // Son Silinenler açıklaması ve toplu eylemler
        Rectangle {
            visible: p.silinenler && Fotograflar.secim.sayi > 0
            width: parent.width; height: 58
            color: Tema.koyu ? "#F21E1E20" : "#F2F5F5F7"
            Text { x: 16; width: parent.width - 32 - sr.width; anchors.verticalCenter: parent.verticalCenter; wrapMode: Text.WordWrap
                   text: "Öğeler silinmeden önce burada 30 gün kalır; sonra kalıcı olarak silinir."
                   color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 12 }
            Row {
                id: sr
                visible: !p.secMod
                anchors.right: parent.right; anchors.rightMargin: 14; anchors.verticalCenter: parent.verticalCenter
                spacing: 8
                Dugme { yazi: "Tümünü Kurtar"; onTiklandi: Fotograflar.kurtar(Fotograflar.secim.tumYollar()) }
                Dugme { yazi: "Tümünü Sil"; tehlike: true; onTiklandi: p.kaliciSor(Fotograflar.secim.tumYollar()) }
            }
        }

        // Boş durumlar
        Column {
            anchors.centerIn: parent
            width: Math.min(parent.width - 48, 420)
            spacing: 8
            visible: p.gorunum !== "albumler" && (Fotograflar.yukleniyor || (p.gorunum === "kitaplik" ? Fotograflar.kitaplik.sayi === 0 : Fotograflar.secim.sayi === 0))
            Simge { anchors.horizontalCenter: parent.horizontalCenter; kod: p.bosSimge(); boyut: 54; color: Tema.metin3 }
            Text { width: parent.width; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.WordWrap
                   text: p.bosBaslik(); color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 20; font.weight: Font.Bold }
            Text { width: parent.width; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.WordWrap
                   text: p.bosMetin(); color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 14 }
        }

        // Kitaplık görünüm seçici (iPadOS: altta yüzen)
        Rectangle {
            id: secici
            visible: p.gorunum === "kitaplik" && !p.secMod && Fotograflar.kitaplik.sayi > 0
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.bottom: parent.bottom; anchors.bottomMargin: 16
            width: sr2.width + 8; height: p.tabletKipi ? 44 : 38; radius: height / 2
            color: Tema.koyu ? "#E6303033" : "#EBFFFFFF"
            border.color: Tema.koyu ? "#40FFFFFF" : "#1F000000"
            Rectangle {
                id: isaret
                readonly property Item hedef: sr2.children[["yillar", "aylar", "gunler", "tum"].indexOf(p.kitaplikKip)] || null
                y: 4; height: parent.height - 8; radius: height / 2
                x: hedef ? hedef.x + 4 : 4; width: hedef ? hedef.width : 0
                color: Tema.koyu ? "#66FFFFFF" : "#1A000000"
                Behavior on x { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }
                Behavior on width { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }
            }
            Row {
                id: sr2
                x: 4; anchors.verticalCenter: parent.verticalCenter
                Repeater {
                    model: [["yillar", "Yıllar"], ["aylar", "Aylar"], ["gunler", "Günler"], ["tum", "Tüm Fotoğraflar"]]
                    Item {
                        required property var modelData
                        width: st.implicitWidth + (p.tabletKipi ? 32 : 26); height: secici.height - 8
                        Text { id: st; anchors.centerIn: parent; text: parent.modelData[1]; color: Tema.metin
                               font.family: Tema.yazi; font.pixelSize: p.tabletKipi ? 14 : 13
                               font.weight: p.kitaplikKip === parent.modelData[0] ? Font.Bold : Font.Normal }
                        MouseArea { anchors.fill: parent; onClicked: p.kitaplikKip = parent.modelData[0] }
                        Accessible.role: Accessible.PageTab; Accessible.name: modelData[1]
                    }
                }
            }
        }

        // Seçim kipi eylem çubuğu
        Rectangle {
            visible: p.secMod
            anchors.bottom: parent.bottom
            width: parent.width; height: 60
            color: Tema.koyu ? "#F21E1E20" : "#F2F5F5F7"
            Rectangle { width: parent.width; height: 1; color: Tema.cizgi }
            component Eylem: Item {
                id: e
                property int kod; property string yazi; property color renk: Tema.vurgu
                signal tik()
                width: 74; height: 56
                opacity: p.seciliSayi > 0 ? 1 : 0.35
                Column { anchors.centerIn: parent; spacing: 2
                    Simge { anchors.horizontalCenter: parent.horizontalCenter; kod: e.kod; boyut: 22; color: e.renk }
                    Text { anchors.horizontalCenter: parent.horizontalCenter; text: e.yazi; color: e.renk; font.family: Tema.yazi; font.pixelSize: 11 } }
                MouseArea { anchors.fill: parent; enabled: p.seciliSayi > 0; onClicked: e.tik() }
                Accessible.role: Accessible.Button; Accessible.name: yazi
            }
            Row {
                visible: !p.silinenler
                anchors.left: parent.left; anchors.leftMargin: 8; anchors.verticalCenter: parent.verticalCenter
                Eylem { id: paylasE; kod: Tema.i.paylas; yazi: "Paylaş"
                        onTik: { var q = mapToItem(null, 0, 0); p.paylasMenusu(p.seciliYollar(), q.x, q.y - 120) } }
                Eylem { kod: 0xF02D1; yazi: "Favori"; onTik: { Fotograflar.favori(p.seciliYollar(), true); p.secModKapat() } }
                Eylem { id: albumE; kod: 0xF02F9; yazi: "Albüme Ekle"
                        onTik: { var q = mapToItem(null, 0, 0); menu.goster(q.x, q.y - 40 - 30 * (Fotograflar.kullaniciAlbumleri().length + 1), p.albumHedefleri(p.seciliYollar())) } }
                Eylem { visible: p.secimKimlik.indexOf("a:") === 0 && p.gorunum === "secim"; kod: 0xF0374; yazi: "Çıkar"
                        onTik: { Fotograflar.albumdenCikar(p.secimKimlik, p.seciliYollar()); p.secModKapat() } }
            }
            Text {
                anchors.centerIn: parent
                text: p.seciliSayi ? p.seciliSayi + " öğe seçildi" : "Öğe seçin"
                color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 14; font.weight: Font.DemiBold
                visible: parent.width > 560
            }
            Row {
                anchors.right: parent.right; anchors.rightMargin: 8; anchors.verticalCenter: parent.verticalCenter
                Eylem { visible: p.silinenler; kod: 0xF099B; yazi: "Kurtar"; onTik: { Fotograflar.kurtar(p.seciliYollar()); p.secModKapat() } }
                Eylem { kod: Tema.i.cop; yazi: "Sil"; renk: Tema.kirmizi
                        onTik: p.silinenler ? p.kaliciSor(p.seciliYollar()) : p.silSor(p.seciliYollar()) }
            }
        }
    }
    function bosSimge() {
        if (Fotograflar.yukleniyor) return 0xF0976
        if (gorunum === "secim") {
            if (secimKimlik === "silinenler") return Tema.i.cop
            if (secimKimlik === "favoriler") return 0xF02D5
            if (secimKimlik.indexOf("ara:") === 0) return Tema.i.ara
            return 0xF02F9
        }
        return 0xF0976
    }
    function bosBaslik() {
        if (Fotograflar.yukleniyor) return "Fotoğraflar yükleniyor…"
        if (gorunum === "secim") {
            if (secimKimlik === "silinenler") return "Silinen öğe yok"
            if (secimKimlik === "favoriler") return "Favori yok"
            if (secimKimlik.indexOf("ara:") === 0) return "Sonuç yok"
            return "Bu albüm boş"
        }
        return "Henüz fotoğraf yok"
    }
    function bosMetin() {
        if (Fotograflar.yukleniyor) return ""
        if (gorunum === "secim") {
            if (secimKimlik === "silinenler") return "Sildiğiniz fotoğraf ve videolar 30 gün boyunca burada kalır."
            if (secimKimlik === "favoriler") return "Bir fotoğrafı açıp kalbe dokunduğunuzda burada görünür."
            if (secimKimlik.indexOf("ara:") === 0) return "Ay adı (“kasım”), yıl, albüm adı, dosya adı, “video” ya da “ekran görüntüsü” yazmayı deneyin."
            return "Fotoğrafları seçip “Albüme Ekle” ile bu albüme ekleyebilirsiniz."
        }
        return "Kamerayla çektiğiniz fotoğraflar, ekran görüntüleri ve Resimler, Videolar ve İndirilenler klasörlerinizdeki her şey burada kendiliğinden görünür."
    }

    // Arama önerileri (aylar, yıllar, albümler, türler)
    C.Popup {
        id: oneriKutusu
        parent: C.Overlay.overlay
        property var liste: []
        function ac() {
            liste = Fotograflar.oneriler(aramaAlani.text)
            if (!liste.length) { close(); return }
            var q = aramaAlani.mapToItem(null, 0, aramaAlani.height + 6)
            x = Math.min(q.x, parent.width - width - 8); y = q.y
            open()
        }
        width: 260; padding: 6
        closePolicy: C.Popup.CloseOnEscape | C.Popup.CloseOnPressOutsideParent
        background: Rectangle { radius: 10; color: Tema.koyu ? "#F22C2C2E" : "#F7FFFFFF"; border.color: Tema.cizgi }
        contentItem: Column {
            Repeater {
                model: oneriKutusu.liste
                Rectangle {
                    required property var modelData
                    width: 248; height: 34; radius: 6
                    color: om.containsMouse ? Tema.secimSoluk : "transparent"
                    Simge { x: 8; anchors.verticalCenter: parent.verticalCenter; kod: Tema.i.ara; boyut: 14; color: Tema.metin3 }
                    Text { x: 30; anchors.verticalCenter: parent.verticalCenter; text: parent.modelData.metin; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 13 }
                    Text { anchors.right: parent.right; anchors.rightMargin: 10; anchors.verticalCenter: parent.verticalCenter
                           text: parent.modelData.sayi; color: Tema.metin3; font.family: Tema.yazi; font.pixelSize: 12 }
                    MouseArea { id: om; anchors.fill: parent; hoverEnabled: true
                                onClicked: { aramaAlani.text = parent.modelData.metin; aramaZaman.stop(); p.secimAc("ara:" + parent.modelData.metin); oneriKutusu.close() } }
                }
            }
        }
    }

    Goruntuleyici { id: gor; parent: p.contentItem; p: p; hucreBul: p.hucreBul }
    Duzenleyici { id: duz; parent: p.contentItem; p: p }
    AcilirMenu { id: menu; genislik: 230; parent: C.Overlay.overlay }
    Iletisim { id: iletisim; parent: C.Overlay.overlay }
}
