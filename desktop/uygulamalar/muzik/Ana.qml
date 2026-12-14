import QtQuick
import QtQuick.Controls.Basic as C
import QtQuick.Dialogs
import QtMultimedia
import Angora

// Müzik: yerel kitaplık, oynatıcı, akış servisleri (Spotify, YouTube Music, Deezer…) ve aygıt eşzamanlama.
// Veriler 'Muzik' arka ucundan gelir (angora/muzik_arka.py). Ses çalma burada, MediaPlayer ile.
Pencere {
    id: p
    title: "Müzik"
    width: 1100; height: 700
    minimumWidth: 860; minimumHeight: 520
    kenarCubuguVar: true
    kenarGenislik: 224
    baslikGoster: false

    readonly property color tint: "#FA2D48"
    property string sayfa: "son"
    property var detay: null                  // {tur: "album", anahtar} | {tur: "tur", ad}
    property var gecmis: []
    property string panel: ""                 // "" | kuyruk | soz
    property string seciliSanatci: ""
    property string sorgu: ""
    readonly property alias iletisim: iletisimKutusu
    readonly property var tumSutunlar: [
        { alan: "baslik", ad: "Ad", agirlik: 3 }, { alan: "sanatci", ad: "Sanatçı", agirlik: 2 },
        { alan: "album", ad: "Albüm", agirlik: 2 }, { alan: "tur", ad: "Tür", agirlik: 1 },
        { alan: "sure", ad: "Süre", en: 62, sag: true }, { alan: "calma", ad: "Çalma", en: 58, sag: true }]
    readonly property bool kitaplikSayfasi: ["son", "albumler", "sanatcilar", "sarkilar", "turler"].indexOf(sayfa) >= 0 && !detay

    // ── Gezinme ────────────────────────────────────────────────
    function git(s) {
        if (s === sayfa && !detay) return
        gecmis = []; detay = null; sayfa = s
        gorunumAyarla()
    }
    function ileri(yeniSayfa, yeniDetay) {
        var g = gecmis.slice(); g.push({ sayfa: sayfa, detay: detay, sanatci: seciliSanatci }); gecmis = g
        sayfa = yeniSayfa; detay = yeniDetay
        gorunumAyarla()
    }
    function geri() {
        if (!gecmis.length) return
        var g = gecmis.slice(), x = g.pop(); gecmis = g
        sayfa = x.sayfa; detay = x.detay; seciliSanatci = x.sanatci
        gorunumAyarla()
    }
    // YouTube Music: giriş ve oynatıcı uygulama içinde (QtWebEngine yoksa tarayıcıda açılır)
    function webAc(adres) {
        if (!Muzik.webVar) {
            Muzik.servisIptal("youtube")
            Muzik.disAc("", adres && adres !== "giris" ? adres : "https://music.youtube.com")
            return
        }
        webYuk.active = true
        if (sayfa !== "web") ileri("web", null)
        webYuk.item.ac(adres)
    }
    function albumAc(anahtar) { if (anahtar) ileri(sayfa, { tur: "album", anahtar: anahtar }) }
    function turAc(ad) { ileri(sayfa, { tur: "tur", ad: ad }) }
    function sanatciAc(ad) { ileri("sanatcilar", null); seciliSanatci = ad }
    function gorunumAyarla() {
        if (detay) return
        if (sayfa === "sarkilar") Muzik.sarkilariGoster("hepsi", "")
        else if (sayfa.indexOf("liste:") === 0) Muzik.sarkilariGoster("liste", sayfa.substring(6))
        else if (sayfa.indexOf("akilli:") === 0) Muzik.sarkilariGoster(sayfa.substring(7), "")
    }

    // ── Biçimlendirme ──────────────────────────────────────────
    function iki(n) { return (n < 10 ? "0" : "") + n }
    function sureYaz(sn) {
        sn = Math.max(0, Math.floor(sn || 0))
        var s = Math.floor(sn / 3600), d = Math.floor(sn % 3600 / 60)
        return (s ? s + ":" + iki(d) : d) + ":" + iki(sn % 60)
    }
    function tarihYaz(t) {
        if (!t) return ""
        var d = new Date(t * 1000), simdi = new Date()
        var gun = Math.floor((new Date(simdi.getFullYear(), simdi.getMonth(), simdi.getDate()) - new Date(d.getFullYear(), d.getMonth(), d.getDate())) / 86400000)
        if (gun === 0) return "Bugün " + iki(d.getHours()) + ":" + iki(d.getMinutes())
        if (gun === 1) return "Dün"
        if (gun < 7) return gun + " gün önce"
        return d.toLocaleDateString(Qt.locale("tr_TR"), "d MMM yyyy")
    }
    function hucre(alan, v) {
        if (alan === "sure") return sureYaz(v.sure)
        if (alan === "calma") return v.calma ? String(v.calma) : ""
        if (alan === "sonCalma" || alan === "eklenme") return tarihYaz(v[alan])
        if (alan === "yil") return v.yil ? String(v.yil) : ""
        return v[alan] || ""
    }

    // ── Menüler ────────────────────────────────────────────────
    function listeAltMenusu(ids) {
        var l = [{ yazi: "Yeni Çalma Listesi…", eylem: function () { p.yeniListeIste(ids) } }]
        for (var i = 0; i < Muzik.listeler.length; i++)
            (function (x) { l.push({ yazi: x.ad, eylem: function () { Muzik.listeyeEkle(x.id, ids) } }) })(Muzik.listeler[i])
        return l
    }
    function sarkiMenusu(ids, x, y, b) {
        if (!ids.length) return
        b = b || {}
        var tek = ids.length === 1 ? Muzik.sarki(ids[0]) : null
        var l = [{ yazi: "Çal", simge: 0xF040A, eylem: function () { Muzik.cal(ids, 0) } },
                 { yazi: "Sıradaki Olarak Çal", eylem: function () { Muzik.sonrakiOlarakCal(ids) } },
                 { yazi: "Sıranın Sonuna Ekle", eylem: function () { Muzik.sonaEkle(ids) } },
                 { ayrac: true },
                 { yazi: "Çalma Listesine Ekle", alt: listeAltMenusu(ids) }]
        if (tek) {
            l.push(tek.begeni ? { yazi: "Beğenmekten Vazgeç", eylem: function () { Muzik.begen(tek.id, false) } }
                              : { yazi: "Beğen", simge: 0xF02D5, eylem: function () { Muzik.begen(tek.id, true) } })
            l.push({ ayrac: true })
            l.push({ yazi: "Albüme Git", eylem: function () { p.albumAc(tek.anahtar) } })
            l.push({ yazi: "Sanatçıya Git", eylem: function () { p.sanatciAc(tek.albumSanatci) } })
            l.push({ yazi: "Dosya Konumunu Göster", eylem: function () { Muzik.dosyaKonumunuAc(tek.id) } })
        } else {
            l.push({ yazi: "Beğen", simge: 0xF02D5, eylem: function () { for (var i = 0; i < ids.length; i++) Muzik.begen(ids[i], true) } })
        }
        l.push({ ayrac: true })
        if (b.liste >= 0 && b.liste !== undefined)
            l.push({ yazi: "Çalma Listesinden Kaldır", eylem: function () { Muzik.listedenCikar(b.liste, b.siralar) } })
        l.push({ yazi: "Kitaplıktan Kaldır…", tehlike: true, eylem: function () { p.kitapliktanKaldirIste(ids) } })
        menu.goster(x, y, l)
    }
    function albumMenusu(anahtar, x, y) {
        var ids = Muzik.albumSarkilari(anahtar).map(function (s) { return s.id })
        var a = Muzik.album(anahtar)
        menu.goster(x, y, [{ yazi: "Çal", simge: 0xF040A, eylem: function () { Muzik.cal(ids, 0) } },
                           { yazi: "Karıştır", simge: 0xF049D, eylem: function () { Muzik.calKarisik(ids) } },
                           { yazi: "Sıradaki Olarak Çal", eylem: function () { Muzik.sonrakiOlarakCal(ids) } },
                           { yazi: "Sıranın Sonuna Ekle", eylem: function () { Muzik.sonaEkle(ids) } },
                           { ayrac: true },
                           { yazi: "Çalma Listesine Ekle", alt: listeAltMenusu(ids) },
                           { yazi: "Sanatçıya Git", eylem: function () { p.sanatciAc(a.sanatci) } },
                           { ayrac: true },
                           { yazi: "Kitaplıktan Kaldır…", tehlike: true, eylem: function () { p.kitapliktanKaldirIste(ids) } }])
    }
    function sanatciMenusu(ad, x, y) {
        var ids = Muzik.sanatci(ad).ids
        menu.goster(x, y, [{ yazi: "Çal", simge: 0xF040A, eylem: function () { Muzik.cal(ids, 0) } },
                           { yazi: "Karıştır", simge: 0xF049D, eylem: function () { Muzik.calKarisik(ids) } },
                           { yazi: "Sıranın Sonuna Ekle", eylem: function () { Muzik.sonaEkle(ids) } },
                           { yazi: "Çalma Listesine Ekle", alt: listeAltMenusu(ids) }])
    }
    function listeMenusu(id, x, y) {
        var l = Muzik.liste(id)
        menu.goster(x, y, [{ yazi: "Çal", simge: 0xF040A, eylem: function () { p.listeyiCal(id, false) } },
                           { yazi: "Karıştır", simge: 0xF049D, eylem: function () { p.listeyiCal(id, true) } },
                           { ayrac: true },
                           { yazi: "Yeniden Adlandır…", eylem: function () { p.listeAdlandirIste(id, l.ad) } },
                           { yazi: "Sil…", tehlike: true, eylem: function () {
                               iletisimKutusu.soru("“" + l.ad + "” silinsin mi?", "Çalma listesi silinir; şarkılar kitaplıkta kalır.", "Sil",
                                                   function () { Muzik.listeSil(id) }, { tehlike: true }) } }])
    }
    function listeyiCal(id, karisik) {
        var eski = Muzik.gorunum
        Muzik.sarkilariGoster("liste", String(id))
        var ids = Muzik.sarkiModeli.kimlikler()
        if (karisik) Muzik.calKarisik(ids); else Muzik.cal(ids, 0)
        Muzik.sarkilariGoster(eski.tur, eski.deger)
    }
    function yeniListeIste(ids) {
        iletisimKutusu.soru("Yeni Çalma Listesi", ids && ids.length ? ids.length + " şarkı bu listeye eklenecek." : "", "Oluştur",
                            function (ad) { var i = Muzik.listeOlustur(ad, ids || []); p.git("liste:" + i) },
                            { alan: true, varsayilan: "Yeni Çalma Listesi" })
    }
    function listeAdlandirIste(id, ad) {
        iletisimKutusu.soru("Çalma listesini yeniden adlandır", "", "Adlandır", function (yeni) { Muzik.listeAdlandir(id, yeni) },
                            { alan: true, varsayilan: ad })
    }
    function kitapliktanKaldirIste(ids) {
        iletisimKutusu.soru(ids.length === 1 ? "Bu şarkı kitaplıktan kaldırılsın mı?" : ids.length + " şarkı kitaplıktan kaldırılsın mı?",
                            "Dosyalar diskte kalır ve bir daha kitaplığa eklenmez. Dosyaları da silmek isterseniz Çöp Kutusu'na taşıyın.",
                            "Kaldır", function () { Muzik.kaldir(ids, false) }, { tehlike: true })
    }

    // ── Sürükle-bırak (şarkıları çalma listesine) ──────────────
    function suruklemeBasla(ids, sira, x, y) {
        if (!ids.length) return
        surukle.ids = ids; surukle.kaynakSira = sira
        surukle.x = x + 12; surukle.y = y + 10
        surukle.visible = true
    }
    function suruklemeTasi(x, y) { surukle.x = x + 12; surukle.y = y + 10 }
    function suruklemeBirak() { surukle.Drag.drop(); surukle.visible = false }
    function suruklemeIptal() { surukle.visible = false }

    // ── Oynatıcı ───────────────────────────────────────────────
    MediaPlayer {
        id: oynatici
        property int bekleyenKonum: -1
        audioOutput: AudioOutput { id: cikis; volume: Math.pow(Muzik.ses, 3) }   // algısal (kübik) ses eğrisi
        onPlaybackStateChanged: Muzik.durumBildir(playbackState === MediaPlayer.PlayingState)
        onMediaStatusChanged: {
            if ((mediaStatus === MediaPlayer.LoadedMedia || mediaStatus === MediaPlayer.BufferedMedia) && bekleyenKonum >= 0) {
                setPosition(bekleyenKonum); bekleyenKonum = -1
            }
            if (mediaStatus === MediaPlayer.EndOfMedia) Muzik.parcaBitti()
        }
        onErrorOccurred: (hata, metin) => Muzik.hataBildir(metin)
    }
    Timer { interval: 1000; repeat: true; running: oynatici.playbackState === MediaPlayer.PlayingState
            onTriggered: Muzik.konumBildir(oynatici.position, oynatici.duration) }
    Connections {
        target: Muzik
        function onKomut(ad, d) {
            if (ad === "yukle") {
                oynatici.bekleyenKonum = d.konum > 0 ? d.konum : -1
                oynatici.source = d.url
                if (d.oynat) oynatici.play()
            } else if (ad === "oynat") oynatici.play()
            else if (ad === "duraklat") oynatici.pause()
            else if (ad === "durdur") { oynatici.stop(); oynatici.source = "" }
            else if (ad === "konum") { if (oynatici.mediaStatus === MediaPlayer.LoadingMedia) oynatici.bekleyenKonum = d; else oynatici.setPosition(d) }
        }
        function onIleti(baslik, metin) {
            if (p.active) iletisimKutusu.bilgi(baslik, metin)
            else Sistem.bildir(baslik, metin)
        }
        function onOneGetir() { p.show(); p.raise(); p.requestActivate() }
    }
    Component.onCompleted: { if (Uyg.argumanlar.length) Muzik.dosyalariAc(Uyg.argumanlar, true) }
    Connections { target: Uyg; function onIstendi(a) { if (a.length) Muzik.dosyalariAc(a, true) } }
    onClosing: Muzik.kapaniyor()

    // ── Kısayollar ─────────────────────────────────────────────
    readonly property bool yaziyor: activeFocusItem !== null && activeFocusItem !== undefined && activeFocusItem.cursorPosition !== undefined
    Shortcut { sequence: "Space"; enabled: !p.yaziyor && !iletisimKutusu.opened; onActivated: Muzik.oynatDuraklat() }
    Shortcut { sequences: [StandardKey.Find]; onActivated: { ara.forceActiveFocus(); ara.selectAll() } }
    Shortcut { sequence: "Right"; enabled: !p.yaziyor; onActivated: Muzik.atla(10000) }
    Shortcut { sequence: "Left"; enabled: !p.yaziyor; onActivated: Muzik.atla(-10000) }
    Shortcut { sequence: "Ctrl+Right"; onActivated: Muzik.sonraki() }
    Shortcut { sequence: "Ctrl+Left"; onActivated: Muzik.onceki() }
    Shortcut { sequence: "Ctrl+Up"; onActivated: Muzik.sesAyarla(Muzik.ses + 0.05) }
    Shortcut { sequence: "Ctrl+Down"; onActivated: Muzik.sesAyarla(Muzik.ses - 0.05) }
    Shortcut { sequence: "Ctrl+N"; onActivated: p.yeniListeIste([]) }
    Shortcut { sequence: "Ctrl+Alt+U"; onActivated: p.panel = p.panel === "kuyruk" ? "" : "kuyruk" }
    Shortcut { sequence: "Ctrl+["; onActivated: p.geri() }
    Shortcut { sequence: "Alt+Left"; onActivated: p.geri() }
    Shortcut { sequences: ["Media Play", "Media Pause", "Toggle Media Play/Pause"]; onActivated: Muzik.oynatDuraklat() }
    Shortcut { sequence: "Media Next"; onActivated: Muzik.sonraki() }
    Shortcut { sequence: "Media Previous"; onActivated: Muzik.onceki() }

    // ── Kenar çubuğu ───────────────────────────────────────────
    component Bolum: Text {
        leftPadding: 10; topPadding: 14; bottomPadding: 4
        color: Tema.metin3; font.family: Tema.yazi; font.pixelSize: 11; font.weight: Font.DemiBold
    }
    component KenarOge: Rectangle {
        id: ko
        property string anahtar
        property string yazi
        property int kod: 0
        property string logo: ""
        property int listeKimligi: -1
        property bool yeniListe: false
        property int cikarIcin: 0
        property string sagYazi: ""
        signal cikar
        readonly property bool sec: p.sayfa === anahtar && anahtar !== ""
        width: parent ? parent.width : 200; height: 28; radius: 6
        color: dr.containsDrag ? Tema.saydam(p.tint, 0.25) : sec ? (Tema.koyu ? "#3D3D41" : "#DCDCE0") : kma.containsMouse ? Tema.uzerinde : "transparent"
        border.color: dr.containsDrag ? p.tint : "transparent"
        Row {
            x: 9; anchors.verticalCenter: parent.verticalCenter; spacing: 8
            Simge { visible: ko.logo === ""; kod: ko.kod; boyut: 16; color: ko.yeniListe ? Tema.metin2 : p.tint; width: 18; anchors.verticalCenter: parent.verticalCenter }
            Image { visible: ko.logo !== ""; source: ko.logo; width: 18; height: 18; sourceSize.width: 36; sourceSize.height: 36; smooth: true
                    anchors.verticalCenter: parent.verticalCenter }
            Text { text: ko.yazi; color: ko.yeniListe ? Tema.metin2 : Tema.metin; font.family: Tema.yazi; font.pixelSize: 13
                   width: Math.min(implicitWidth, ko.width - 64); elide: Text.ElideRight; anchors.verticalCenter: parent.verticalCenter }
        }
        Text { visible: ko.sagYazi !== "" && ko.cikarIcin === 0; anchors.right: parent.right; anchors.rightMargin: 10; anchors.verticalCenter: parent.verticalCenter
               text: ko.sagYazi; color: Tema.metin3; font.family: Tema.yazi; font.pixelSize: 11 }
        Simge { visible: ko.cikarIcin !== 0; anchors.right: parent.right; anchors.rightMargin: 8; anchors.verticalCenter: parent.verticalCenter
                kod: ko.cikarIcin; boyut: 15; color: cma.containsMouse ? Tema.metin : Tema.metin3
                MouseArea { id: cma; anchors.fill: parent; anchors.margins: -5; hoverEnabled: true; onClicked: ko.cikar() } }
        MouseArea {
            id: kma; anchors.fill: parent; z: -1; hoverEnabled: true; acceptedButtons: Qt.LeftButton | Qt.RightButton
            onClicked: (m) => {
                if (ko.yeniListe) { p.yeniListeIste([]); return }
                if (m.button === Qt.RightButton && ko.listeKimligi >= 0) { var q = mapToItem(null, m.x, m.y); p.listeMenusu(ko.listeKimligi, q.x, q.y); return }
                if (ko.anahtar) p.git(ko.anahtar)
            }
            onDoubleClicked: if (ko.listeKimligi >= 0) p.listeyiCal(ko.listeKimligi, false)
        }
        DropArea {
            id: dr
            anchors.fill: parent
            enabled: ko.listeKimligi >= 0 || ko.yeniListe
            keys: ["sarki"]
            onDropped: (d) => {
                var ids = d.source ? d.source.ids : []
                if (!ids || !ids.length) return
                if (ko.yeniListe) p.yeniListeIste(ids)
                else Muzik.listeyeEkle(ko.listeKimligi, ids)
            }
        }
    }

    kenarIcerik: [
        Alan {
            id: ara
            x: 12; width: parent.width - 24
            simge: Tema.i.ara; placeholderText: "Ara"
            onTextChanged: araZaman.restart()
            Keys.onEscapePressed: { text = ""; p.contentItem.forceActiveFocus() }
            Timer { id: araZaman; interval: 220
                    onTriggered: { var q = ara.text.trim()
                                   if (q) { if (p.sayfa !== "ara") { p.gecmis = []; p.detay = null; p.sayfa = "ara" } p.sorgu = q }
                                   else if (p.sayfa === "ara") p.git("son") } }
        },
        Flickable {
            id: kenarKay
            y: 44; width: parent.width; height: parent.height - y - altBilgi.height
            contentHeight: kenarSutun.height + 12
            clip: true; boundsBehavior: Flickable.StopAtBounds
            C.ScrollBar.vertical: C.ScrollBar { policy: kenarKay.contentHeight > kenarKay.height ? C.ScrollBar.AsNeeded : C.ScrollBar.AlwaysOff }
            Column {
                id: kenarSutun
                x: 8; width: parent.width - 16; spacing: 1
                Bolum { text: "Kitaplık"; topPadding: 4 }
                KenarOge { anahtar: "son"; yazi: "Son Eklenenler"; kod: 0xF0150 }
                KenarOge { anahtar: "sanatcilar"; yazi: "Sanatçılar"; kod: 0xF0803 }
                KenarOge { anahtar: "albumler"; yazi: "Albümler"; kod: 0xF0025 }
                KenarOge { anahtar: "sarkilar"; yazi: "Şarkılar"; kod: 0xF0387 }
                KenarOge { anahtar: "turler"; yazi: "Türler"; kod: 0xF0832 }

                Bolum { text: "Çalma Listeleri" }
                KenarOge { anahtar: "akilli:begenilen"; yazi: "Beğenilenler"; kod: 0xF02D1 }
                KenarOge { anahtar: "akilli:encok"; yazi: "En Çok Dinlenenler"; kod: 0xF0128 }
                KenarOge { anahtar: "akilli:son"; yazi: "Son Çalınanlar"; kod: 0xF02DA }
                Repeater {
                    model: Muzik.listeler
                    KenarOge { required property var modelData; anahtar: "liste:" + modelData.id; yazi: modelData.ad; kod: 0xF0CB8; listeKimligi: modelData.id }
                }
                KenarOge { yazi: "Yeni Çalma Listesi"; kod: 0xF0415; yeniListe: true }

                Bolum { text: "Servisler" }
                Repeater {
                    model: Muzik.servisler
                    KenarOge { required property var modelData; anahtar: "servis:" + modelData.kimlik; yazi: modelData.ad; logo: modelData.logo }
                }
                KenarOge { anahtar: "servisler"; yazi: "Web Oynatıcıları"; kod: 0xF0163 }

                Bolum { text: "Aygıtlar" }
                Repeater {
                    model: Muzik.aygitlar
                    KenarOge { required property var modelData; anahtar: "aygit:" + modelData.kimlik; yazi: modelData.ad; logo: modelData.logo
                               cikarIcin: modelData.tur !== "angora" && modelData.durum === "hazir" ? 0xF01EA : 0
                               onCikar: Muzik.aygitCikar(modelData.kimlik) }
                }
                Text { visible: Muzik.aygitlar.length === 0; leftPadding: 10; topPadding: 2; text: "Bağlı aygıt yok"
                       color: Tema.metin3; font.family: Tema.yazi; font.pixelSize: 12 }
            }
        },
        // Alt: tarama ilerlemesi / kitaplık klasörleri
        Item {
            id: altBilgi
            anchors.bottom: parent.bottom; width: parent.width; height: 44
            Rectangle { width: parent.width; height: 1; color: Tema.cizgi; opacity: 0.6 }
            Column {
                visible: !!Muzik.tarama.aktif
                x: 16; width: parent.width - 32; anchors.verticalCenter: parent.verticalCenter; spacing: 5
                Text { text: Muzik.tarama.toplam ? "Kitaplık güncelleniyor… " + Muzik.tarama.yapilan + "/" + Muzik.tarama.toplam : "Kitaplık taranıyor…"
                       color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 11 }
                Rectangle { width: parent.width; height: 3; radius: 1.5; color: Tema.saydam(Tema.metin, 0.1)
                            Rectangle { height: parent.height; radius: 1.5; color: p.tint; width: Math.max(6, parent.width * (Muzik.tarama.oran || 0)) } }
            }
            Row {
                visible: !Muzik.tarama.aktif
                x: 14; anchors.verticalCenter: parent.verticalCenter; spacing: 6
                Simge { kod: 0xF135A; boyut: 15; color: Tema.metin2; anchors.verticalCenter: parent.verticalCenter }
                Text { text: Muzik.ozet.sarki ? Muzik.ozet.sarki + " şarkı · " + Muzik.ozet.sureYazi : "Kitaplık klasörleri"
                       color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 11; anchors.verticalCenter: parent.verticalCenter }
            }
            MouseArea { anchors.fill: parent; enabled: !Muzik.tarama.aktif; cursorShape: Qt.PointingHandCursor; onClicked: klasorler.open() }
        }
    ]

    // ── Araç çubuğu ────────────────────────────────────────────
    solAraclar: [
        Row {
            anchors.verticalCenter: parent.verticalCenter
            spacing: 4
            SimgeDugme { id: geriDugme; kod: 0xF0141; boyut: 22; etkin: p.gecmis.length > 0; anchors.verticalCenter: parent.verticalCenter
                         onTiklandi: p.geri() }
            Oynatici { width: p.width - p.kenarGenislik - 28 - geriDugme.width - 4; ana: p; oynatici: oynatici }
        }
    ]

    // ── İçerik ─────────────────────────────────────────────────
    Item {
        id: govde
        anchors.fill: parent

        Loader {
            id: yukleyici
            anchors.top: parent.top; anchors.bottom: parent.bottom; anchors.left: parent.left
            width: parent.width - (p.panel && p.width > 1000 ? yan.width : 0)
            visible: !(Muzik.bos && p.kitaplikSayfasi) && p.sayfa !== "web"
            sourceComponent: p.detay ? (p.detay.tur === "album" ? cAlbum : cTur)
                           : p.sayfa === "son" ? cSon : p.sayfa === "albumler" ? cAlbumler : p.sayfa === "sanatcilar" ? cSanatcilar
                           : p.sayfa === "sarkilar" ? cListe : p.sayfa === "turler" ? cTurler : p.sayfa === "ara" ? cAra
                           : p.sayfa === "servisler" ? cServisler
                           : p.sayfa.indexOf("liste:") === 0 || p.sayfa.indexOf("akilli:") === 0 ? cListe
                           : p.sayfa.indexOf("servis:") === 0 ? cServis : p.sayfa.indexOf("aygit:") === 0 ? cAygit
                           : p.sayfa === "web" ? null : cSon
            onLoaded: { item.opacity = 0; giris.target = item; giris.restart() }
            NumberAnimation { id: giris; property: "opacity"; from: 0; to: 1; duration: 160; easing.type: Easing.OutCubic }
        }
        // Uygulama içi YouTube Music: bir kez açılınca canlı kalır (sayfa değişse de çalan müzik durmaz)
        Loader {
            id: webYuk
            active: false
            anchors.fill: parent
            visible: p.sayfa === "web"
            source: "YouTubeGorunum.qml"
            onLoaded: item.ana = p
        }
        Component { id: cSon; IzgaraSayfa { ana: p; model: Muzik.sonEklenenModeli; baslik: "Son Eklenenler" } }
        Component { id: cAlbumler; IzgaraSayfa { ana: p; model: Muzik.albumModeli; baslik: "Albümler"; altBaslik: Muzik.ozet.album + " albüm" } }
        Component { id: cTurler; IzgaraSayfa { ana: p; model: Muzik.turModeli; tur: "tur"; baslik: "Türler" } }
        Component { id: cTur; IzgaraSayfa { ana: p; model: p.detay ? Muzik.turAlbumleri(p.detay.ad) : []; baslik: p.detay ? (p.detay.ad || "") : ""
                                            altBaslik: (p.detay ? Muzik.turAlbumleri(p.detay.ad).length : 0) + " albüm" } }
        Component { id: cSanatcilar; SanatcilarSayfa { ana: p } }
        Component { id: cAlbum; AlbumSayfa { ana: p; anahtar: p.detay ? p.detay.anahtar : "" } }
        Component { id: cListe; ListeSayfa { ana: p
                                             tur: p.sayfa === "sarkilar" ? "hepsi" : p.sayfa.indexOf("liste:") === 0 ? "liste" : p.sayfa.substring(7)
                                             listeKimligi: p.sayfa.indexOf("liste:") === 0 ? Number(p.sayfa.substring(6)) : -1 } }
        Component { id: cAra; AramaSayfa { ana: p; sorgu: p.sorgu } }
        Component { id: cServis; ServisSayfa { ana: p; kimlik: p.sayfa.substring(7) } }
        Component { id: cAygit; AygitSayfa { ana: p; kimlik: p.sayfa.substring(6) } }
        Component {
            id: cServisler
            Kaydirma {
                id: svk
                bosluk: 28
                readonly property int kolon: width > 760 ? 3 : 2
                Column {
                    width: parent.width; spacing: 18
                    Text { text: "Servisler"; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 28; font.weight: Font.Bold }
                    Text { width: parent.width; wrapMode: Text.WordWrap; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 13
                           text: "Akış servislerindeki müziklerinizi Müzik'te görün. Bağlantılar yalnızca okuma izniyle kurulur." }
                    Grid {
                        width: parent.width; columns: svk.kolon; columnSpacing: 14; rowSpacing: 14
                        Repeater {
                            model: Muzik.servisler
                            Rectangle {
                                required property var modelData
                                width: (parent.width - (parent.columns - 1) * 14) / parent.columns; height: 92; radius: 12
                                color: sma.containsMouse ? (Tema.koyu ? "#333336" : "#F7F7F9") : Tema.yuzey; border.color: Tema.cizgi
                                Image { id: sl; x: 16; anchors.verticalCenter: parent.verticalCenter; width: 48; height: 48; source: modelData.logo
                                        sourceSize.width: 96; sourceSize.height: 96; smooth: true }
                                Column {
                                    anchors.left: sl.right; anchors.leftMargin: 14; anchors.right: parent.right; anchors.rightMargin: 14
                                    anchors.verticalCenter: parent.verticalCenter; spacing: 2
                                    Text { text: modelData.ad; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 15; font.weight: Font.DemiBold }
                                    Text { width: parent.width; elide: Text.ElideRight; font.family: Tema.yazi; font.pixelSize: 12
                                           color: modelData.durum === "bagli" ? Tema.yesil : Tema.metin2
                                           text: modelData.durum === "bagli" ? "Bağlı" + (modelData.hesap && modelData.hesap.ad ? " · " + modelData.hesap.ad : "")
                                                 : modelData.durum === "kimlik" ? "Kurulum gerekli" : "Bağlanmadı" }
                                }
                                MouseArea { id: sma; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                            onClicked: p.git("servis:" + modelData.kimlik) }
                            }
                        }
                    }
                    Item { width: 1; height: 8 }
                    Text { text: "Web Oynatıcıları"; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 18; font.weight: Font.Bold }
                    Text { width: parent.width; wrapMode: Text.WordWrap; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 13
                           text: "Bu servisler kitaplığınızı dışarıya açan bir arayüz sunmuyor; kendi web oynatıcılarında hesabınızla dinleyebilirsiniz." }
                    Grid {
                        width: parent.width; columns: svk.kolon; columnSpacing: 14; rowSpacing: 14
                        Repeater {
                            model: Muzik.webOynaticilar
                            Rectangle {
                                required property var modelData
                                width: (parent.width - (parent.columns - 1) * 14) / parent.columns; height: 64; radius: 12
                                color: wma.containsMouse ? (Tema.koyu ? "#333336" : "#F7F7F9") : Tema.yuzey; border.color: Tema.cizgi
                                Image { id: wl; x: 14; anchors.verticalCenter: parent.verticalCenter; width: 36; height: 36; source: modelData.logo
                                        sourceSize.width: 72; sourceSize.height: 72; smooth: true }
                                Text { anchors.left: wl.right; anchors.leftMargin: 12; anchors.verticalCenter: parent.verticalCenter
                                       text: modelData.ad; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 14; font.weight: Font.DemiBold }
                                Simge { anchors.right: parent.right; anchors.rightMargin: 16; anchors.verticalCenter: parent.verticalCenter
                                        kod: 0xF03CC; boyut: 16; color: Tema.metin2 }
                                MouseArea { id: wma; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                            onClicked: Muzik.disAc("", modelData.url) }
                            }
                        }
                    }
                }
            }
        }

        // ── Boş kitaplık ───────────────────────────────────────
        Column {
            visible: Muzik.bos && p.kitaplikSayfasi
            anchors.centerIn: parent
            width: Math.min(440, parent.width - 80)
            spacing: 10
            Rectangle {
                anchors.horizontalCenter: parent.horizontalCenter
                width: 96; height: 96; radius: 24
                gradient: Gradient { GradientStop { position: 0; color: "#FF6380" } GradientStop { position: 1; color: "#FA233B" } }
                Simge { anchors.centerIn: parent; kod: 0xF0387; boyut: 56; color: "white" }
            }
            Item { width: 1; height: 6 }
            Text { anchors.horizontalCenter: parent.horizontalCenter
                   text: Muzik.tarama.aktif ? "Kitaplık hazırlanıyor" : "Müzik kitaplığınız boş"
                   color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 22; font.weight: Font.Bold }
            Text { width: parent.width; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.WordWrap
                   color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 13; lineHeight: 1.15
                   text: Muzik.tarama.aktif ? "Şarkılarınız okunuyor; kapaklar ve bilgiler birazdan burada."
                         : "Müzik klasörünüzü seçin ya da şarkıları ve klasörleri bu pencereye sürükleyip bırakın. Klasördeki değişiklikler kendiliğinden izlenir." }
            Item { width: 1; height: 8 }
            Row {
                visible: !Muzik.tarama.aktif
                anchors.horizontalCenter: parent.horizontalCenter; spacing: 10
                AnaDugme { ana: p; birincil: true; yazi: "Müzik Klasörünü Seç"; simge: 0xF0B9D; onTiklandi: klasorSec.open() }
                AnaDugme { ana: p; yazi: "Spotify'ı Bağla"; onTiklandi: p.git("servis:spotify") }
            }
        }

        // ── Sağ panel ──────────────────────────────────────────
        Rectangle {
            visible: yan.x < govde.width
            anchors.fill: parent; color: "#000000"; opacity: p.panel && p.width <= 1000 ? 0.12 : 0
            Behavior on opacity { NumberAnimation { duration: 180 } }
            MouseArea { anchors.fill: parent; enabled: !!p.panel && p.width <= 1000; onClicked: p.panel = "" }
        }
        YanPanel {
            id: yan
            ana: p
            property string sonKip: "kuyruk"
            kip: p.panel || sonKip
            Connections { target: p; function onPanelChanged() { if (p.panel) yan.sonKip = p.panel } }
            width: 320; height: parent.height
            x: p.panel ? parent.width - width : parent.width
            Behavior on x { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
        }

        // ── Dışarıdan dosya bırakma ────────────────────────────
        DropArea {
            id: disBirak
            anchors.fill: parent
            keys: ["text/uri-list"]
            onDropped: (d) => { if (d.hasUrls) Muzik.iceAktar(d.urls) }
        }
        Rectangle {
            visible: disBirak.containsDrag
            anchors.fill: parent; anchors.margins: 12; radius: 14
            color: Tema.saydam(p.tint, 0.08); border.color: p.tint; border.width: 2
            Column {
                anchors.centerIn: parent; spacing: 8
                Simge { anchors.horizontalCenter: parent.horizontalCenter; kod: 0xF0DDE; boyut: 44; color: p.tint }
                Text { text: "Kitaplığa eklemek için bırakın"; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 16; font.weight: Font.DemiBold }
            }
        }
    }

    // Sürüklenen şarkı rozeti
    Rectangle {
        id: surukle
        parent: p.contentItem
        z: 1000
        visible: false
        property var ids: []
        property int kaynakSira: -1
        width: sy.implicitWidth + 24; height: 26; radius: 13
        color: p.tint
        Drag.active: visible
        Drag.keys: ["sarki"]
        Drag.hotSpot.x: -12; Drag.hotSpot.y: -10
        Text { id: sy; anchors.centerIn: parent; text: surukle.ids.length === 1 ? (Muzik.sarki(surukle.ids[0]).baslik || "1 şarkı") : surukle.ids.length + " şarkı"
               color: "white"; font.family: Tema.yazi; font.pixelSize: 12; font.weight: Font.DemiBold }
    }

    // ── Kitaplık klasörleri ────────────────────────────────────
    C.Popup {
        id: klasorler
        parent: p.contentItem
        modal: true; dim: true
        width: 440; padding: 22
        x: (parent.width - width) / 2; y: 70
        C.Overlay.modal: Rectangle { color: "#40000000" }
        background: Rectangle { radius: 12; color: Tema.koyu ? "#2C2C2E" : "#FFFFFF"; border.color: Tema.cizgi }
        contentItem: Column {
            spacing: 12
            Text { text: "Kitaplık Klasörleri"; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 15; font.weight: Font.Bold }
            Text { width: parent.width; wrapMode: Text.WordWrap; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 12
                   text: "Bu klasörlerdeki müzikler kitaplıkta görünür; eklenen ve silinen dosyalar kendiliğinden izlenir." }
            Grup {
                Repeater {
                    model: Muzik.klasorler
                    Satir { required property var modelData; required property int index; simge: 0xF135A; simgeRenk: p.tint
                            baslik: modelData.split(/[\\/]/).pop(); aciklama: modelData; cizgi: index < Muzik.klasorler.length - 1
                            Dugme { yazi: "Kaldır"; onTiklandi: Muzik.klasorKaldir(modelData) } }
                }
                Satir { visible: Muzik.klasorler.length === 0; baslik: "Klasör yok"; cizgi: false }
            }
            Item {
                width: parent.width; height: 30
                Dugme { yazi: "Şimdi Tara"; onTiklandi: { Muzik.yenidenTara(); klasorler.close() } }
                Row { anchors.right: parent.right; spacing: 8
                    Dugme { yazi: "Klasör Ekle…"; onTiklandi: klasorSec.open() }
                    Dugme { yazi: "Bitti"; birincil: true; onTiklandi: klasorler.close() } }
            }
        }
    }
    FolderDialog { id: klasorSec; title: "Müzik klasörünü seçin"; onAccepted: Muzik.klasorEkle(String(selectedFolder)) }

    AcilirMenu { id: menu; parent: p.contentItem }
    Iletisim { id: iletisimKutusu }
}
