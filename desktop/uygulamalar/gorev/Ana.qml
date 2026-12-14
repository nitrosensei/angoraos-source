import QtQuick
import QtQuick.Controls.Basic as C
import Angora

// Görev Yöneticisi: işlemler, performans, başlangıç uygulamaları, kullanıcılar, ayrıntılar, hizmetler.
// Veriler 'Gorev' arka ucundan gelir (angora/gorev_arka.py); tablolar yerinde güncellenen modellerdir.
Pencere {
    id: p
    title: "Görev Yöneticisi"
    width: 980; height: 640
    minimumWidth: 440; minimumHeight: 400
    kenarCubuguVar: true
    kenarGenislik: 196
    baslikGoster: false

    property string sayfa: "islemler"
    property string secili: ""                // seçili satırın anahtarı (etkin sayfanın modelinde)
    property string perfSecili: "cpu"
    readonly property var perf: Gorev.performans
    readonly property var ozet: perf.ozet || ({})
    readonly property var renk: ({ cpu: "#0A84FF", bellek: Tema.mor, disk: Tema.yesil, ag: Tema.turuncu, gpu: "#64D2FF", pil: "#FFD60A" })
    readonly property var sayfalar: [
        { k: "islemler", ad: "İşlemler", simge: Tema.i.izgara },
        { k: "performans", ad: "Performans", simge: 0xF0430 },
        { k: "baslangic", ad: "Başlangıç", simge: 0xF14DE },
        { k: "kullanicilar", ad: "Kullanıcılar", simge: 0xF000E },
        { k: "ayrintilar", ad: "Ayrıntılar", simge: Tema.i.liste },
        { k: "hizmetler", ad: "Hizmetler", simge: 0xF08D6 }]

    onSayfaChanged: { secili = ""; Gorev.sayfa = sayfa }
    Component.onCompleted: Gorev.sayfa = sayfa

    Connections {
        target: Gorev
        function onYetkiGerekli(pidler, zorla) {
            iletisim.soru("Erişim reddedildi", "Bu işlem başka bir kullanıcıya ait. Yönetici parolasıyla sonlandırmayı deneyebilirsiniz.",
                          "Yönetici Olarak Sonlandır", function () { Gorev.yetkiliSonlandir(pidler, zorla) }, { tehlike: true })
        }
        function onIslemSonucu(basari, baslik, ayrinti) { if (!basari) iletisim.bilgi(baslik, ayrinti) }
    }

    // ── Biçimlendirme ──────────────────────────────────────────
    function ondalik(v, d) { return Number(v).toFixed(d).replace(".", ",") }
    function yuzde(v, d) {
        if (v === undefined || v === null || v < 0) return "—"
        if (d !== undefined) return "%" + ondalik(v, d)
        return "%" + (v === 0 ? "0" : v < 100 ? ondalik(v, 1) : Math.round(v))
    }
    function bellekYazi(b) {
        if (b === undefined || b < 0) return "—"
        if (b < 1048576) return Math.round(b / 1024) + " KB"
        if (b < 1073741824) return ondalik(b / 1048576, 1) + " MB"
        return ondalik(b / 1073741824, 2) + " GB"
    }
    function gbYazi(b) { return ondalik((b || 0) / 1073741824, 1) + " GB" }
    function hizYazi(b) {
        if (b === undefined || b < 0) return "—"
        if (b < 1048576) return Math.round(b / 1024) + " KB/sn"
        if (b < 1073741824) return ondalik(b / 1048576, 1) + " MB/sn"
        return ondalik(b / 1073741824, 2) + " GB/sn"
    }
    function bitYazi(b) {
        var x = (b || 0) * 8
        if (x < 1000) return Math.round(x) + " b/sn"
        if (x < 1e6) return ondalik(x / 1e3, x < 1e4 ? 1 : 0) + " Kb/sn"
        if (x < 1e9) return ondalik(x / 1e6, 1) + " Mb/sn"
        return ondalik(x / 1e9, 2) + " Gb/sn"
    }
    function iki(n) { return (n < 10 ? "0" : "") + n }
    function sureYazi(s) {
        s = Math.floor(s || 0)
        return Math.floor(s / 86400) + ":" + iki(Math.floor(s % 86400 / 3600)) + ":" + iki(Math.floor(s % 3600 / 60)) + ":" + iki(s % 60)
    }
    function ghz(mhz) { return mhz > 0 ? ondalik(mhz / 1000, 2) + " GHz" : "—" }
    function kapasite(b) { return b >= 1e12 ? ondalik(b / 1e12, 1) + " TB" : Math.round(b / 1e9) + " GB" }
    function ikinciRenk(r) { return Tema.koyu ? Qt.lighter(r, 1.5) : Qt.darker(r, 1.6) }
    // Windows gibi ısı rengi: kullanım arttıkça sarıdan turuncuya koyulaşan hafif zemin
    function isi(oran) {
        if (!(oran > 0)) return "transparent"
        var o = Math.min(1, oran)
        return Tema.saydam(o > 0.6 ? Tema.turuncu : Tema.sari, (Tema.koyu ? 0.07 : 0.13) + o * (Tema.koyu ? 0.30 : 0.42))
    }
    function isiOrani(tur, v) {
        if (tur === "cpu") return v / 25
        if (tur === "bellek") return perf.bellek ? v / (perf.bellek.toplam * 0.12) : 0
        if (tur === "disk") return v / 31457280
        if (tur === "gpu") return v / 50
        return 0
    }
    function hucreYazi(tur, v, veri) {
        if (veri.tur === "baslik") return ""
        if (tur === "cpu") return yuzde(v)
        if (tur === "bellek") return bellekYazi(v)
        if (tur === "disk") return v === undefined ? "" : v < 0 ? "—" : hizYazi(v)
        if (tur === "gpu") return v === undefined ? "" : v < 0 ? "—" : yuzde(v)
        if (tur === "sayi") return v > 0 ? String(v) : ""
        return v === undefined || v === null ? "" : String(v)
    }
    // Simgeler: uygulamalar .desktop Icon= değeriyle (yedekli), diğerleri MDI glifi.
    // Doğrulanmış MDI 7 kodları: cpu-64-bit F0EE0, memory F035B, expansion-card F08AE, application-cog F0675,
    // account-circle F0009, account-multiple F000E, pulse F0430, rocket-launch F14DE, cogs F08D6, menu-up/down F0360/F035D,
    // play F040A, stop F04DB, dots-horizontal F01D8.
    readonly property var mdi: ({ cpu: 0xF0EE0, bellek: 0xF035B, gpu: 0xF08AE, uygAyar: 0xF0675, hesap: 0xF0009 })
    // Uygulama satırı mı (simge ya da harfli renkli kare alır); değilse MDI glifi çizilir
    function rozetli(v) {
        return v.tur === "uyg" || v.tur === "baslangic" || (v.tur === "islem" && (!!v.simge || !!v.uyg))
    }
    // Ada göre sabit, sakin bir renk (macOS sistem renkleri)
    readonly property var rozetRenkleri: ["#0A84FF", "#30B0C7", "#34C759", "#FF9F0A", "#FF6482", "#BF5AF2", "#5E5CE6", "#AC8E68", "#FF453A", "#64D2FF"]
    function rozetRengi(ad) {
        var h = 0
        for (var i = 0; i < ad.length; i++) h = (h * 31 + ad.charCodeAt(i)) >>> 0
        return rozetRenkleri[h % rozetRenkleri.length]
    }
    // Uygulama simgesi; simge yoksa ya da yüklenemezse (ör. simge teması olmayan Windows önizlemesi) baş harfli renkli kare
    component Rozet: Item {
        id: rz
        property string simge: ""
        property string ad: ""
        property string anahtar: ad      // renk bu anahtardan: aynı uygulamanın satırları aynı renkte
        property int boyut: 16
        width: boyut; height: boyut
        readonly property bool resimVar: simge !== "" && img.status === Image.Ready && img.implicitWidth > 1
        UygSimge { id: img; anchors.fill: parent; boyut: rz.boyut; ad: rz.simge; visible: rz.resimVar }
        Rectangle {
            anchors.fill: parent; visible: !rz.resimVar
            radius: Math.round(rz.boyut * 0.26)
            id: kare
            readonly property color taban: p.rozetRengi(rz.anahtar || rz.ad || "?")
            gradient: Gradient {
                GradientStop { position: 0; color: Qt.lighter(kare.taban, 1.18) }
                GradientStop { position: 1; color: kare.taban }
            }
            Text {
                anchors.centerIn: parent
                text: (rz.ad || "?").replace(/^[^A-Za-z0-9ÇĞİÖŞÜçğıöşü]+/, "").charAt(0).toLocaleUpperCase(Qt.locale("tr_TR")) || "?"
                color: "white"; font.family: Tema.yazi; font.weight: Font.DemiBold
                font.pixelSize: Math.round(rz.boyut * 0.62)
            }
        }
    }
    function satirIkonu(v) {
        if (v.tur === "islem") return v.uid === Gorev.benimUid ? mdi.uygAyar : Tema.i.ayar
        return v.tur === "hizmet" ? Tema.i.ayar : v.tur === "kullanici" ? mdi.hesap : 0
    }
    function perfIkonu(k, tur) {
        if (k === "cpu") return mdi.cpu
        if (k === "bellek") return mdi.bellek
        if (k.indexOf("disk:") === 0) return Tema.i.disk
        if (k.indexOf("gpu:") === 0) return mdi.gpu
        if (k.indexOf("pil:") === 0) return Tema.i.pil
        return tur === "Wi-Fi" ? Tema.i.wifi : tur === "Ethernet" ? Tema.i.ethernet : Tema.i.ag
    }
    function otoOlcek(seriler) {
        var m = 0
        for (var s = 0; s < seriler.length; s++) {
            var d = seriler[s] || []
            for (var i = 0; i < d.length; i++) m = Math.max(m, d[i])
        }
        if (m <= 0) return 1024
        var us = Math.pow(10, Math.floor(Math.log(m) / Math.LN10)), b = m / us
        return (b <= 1 ? 1 : b <= 2 ? 2 : b <= 5 ? 5 : 10) * us
    }

    // ── Seçim ve eylemler ──────────────────────────────────────
    function aktifModel() {
        return sayfa === "islemler" ? Gorev.islemModeli : sayfa === "ayrintilar" ? Gorev.ayrintiModeli
             : sayfa === "kullanicilar" ? Gorev.kullaniciModeli : sayfa === "hizmetler" ? Gorev.hizmetModeli : Gorev.baslangicModeli
    }
    readonly property var seciliVeri: (perf, Gorev.hizmetYukleniyor, secili === "" || sayfa === "performans" ? ({}) : aktifModel().satir(secili))
    readonly property bool sonlandirilir: !!seciliVeri.pids && seciliVeri.pids.length > 0

    function sonlandirIste(v, zorla) {
        if (!v || !v.pids || v.pids.length === 0) return
        if (v.uid !== undefined && v.uid !== Gorev.benimUid) {
            var pidler = v.pids
            iletisim.soru("“" + v.ad + "” sonlandırılsın mı?",
                          "Bu işlem " + (v.kullanici || "başka bir kullanıcı") + " hesabına ait; yönetici parolası istenecek. "
                          + "Sistem işlemlerini sonlandırmak bilgisayarı kararsız hâle getirebilir.",
                          "Sonlandır", function () { Gorev.yetkiliSonlandir(pidler, zorla) }, { tehlike: true })
            return
        }
        // macOS Etkinlik İzleyici gibi her zaman sorulur: kaydedilmemiş çalışma kaybolmasın
        var p_ = v.pids
        iletisim.soru("“" + v.ad + "” " + (zorla ? "zorla sonlandırılsın mı?" : "sonlandırılsın mı?"),
                      zorla ? "Uygulama hemen kapanır; kaydedilmemiş değişiklikler kaybolur."
                            : "Uygulamadan kapanması istenir. Kaydedilmemiş değişiklikler kaybolabilir.",
                      zorla ? "Zorla Sonlandır" : "Sonlandır",
                      function () { if (zorla) Gorev.zorlaSonlandir(p_); else Gorev.sonlandir(p_) }, { tehlike: true })
    }
    function konumAc(pid) {
        var y = Gorev.konum(pid)
        if (y) Sistem.ac(y.substring(0, y.lastIndexOf("/")) || "/")
    }
    function ayrintiyaGit(pid) {
        sayfa = "ayrintilar"
        secili = "p:" + pid
        Qt.callLater(function () { ayrintiTablo.goster(secili) })
    }
    function yeniGorev() {
        iletisim.soru("Yeni görev çalıştır", "Açmak istediğiniz programın, komutun ya da uygulama kimliğinin adını yazın.", "Çalıştır",
                      function (m) { Gorev.yeniGorev(m) }, { alan: true })
    }
    function oturumKapatIste(v) {
        iletisim.soru("“" + (v.tamAd || v.ad) + "” oturumu kapatılsın mı?",
                      v.ben ? "Tüm uygulamalarınız kapanacak; kaydedilmemiş çalışmalar kaybolur."
                            : "Bu kullanıcının tüm işlemleri sonlandırılacak. Yönetici parolası istenecek.",
                      "Oturumu Kapat", function () { Gorev.oturumuKapat(v.uid) }, { tehlike: true })
    }
    function oncelikMenusu(v) {
        var l = [], d = [["Yüksek", -10], ["Normalin üstünde", -5], ["Normal", 0], ["Normalin altında", 5], ["Düşük", 10], ["En düşük", 19]]
        for (var i = 0; i < d.length; i++)
            (function (x) { l.push({ yazi: x[0] + (v.nice === x[1] ? "  ✓" : ""), eylem: function () { Gorev.oncelikAyarla(v.pid, x[1]) } }) })(d[i])
        return l
    }
    function islemMenusu(v, x, y, ayrintili) {
        if (!v.pids || v.pids.length === 0) return
        var l = [{ yazi: "Görevi Sonlandır", kisayol: "Del", eylem: function () { p.sonlandirIste(v, false) } },
                 { yazi: "Zorla Sonlandır", tehlike: true, eylem: function () { p.sonlandirIste(v, true) } }]
        if (ayrintili) {
            l.push({ yazi: "İşlem Ağacını Sonlandır", eylem: function () { iletisim.soru("“" + v.ad + "” ve alt işlemleri sonlandırılsın mı?", "Bu işlemin başlattığı tüm işlemler de kapanır.", "Ağacı Sonlandır", function () { Gorev.agaciSonlandir(v.pid) }, { tehlike: true }) } })
            l.push({ ayrac: true })
            l.push(v.durum === "Durduruldu" ? { yazi: "Sürdür", eylem: function () { Gorev.askiyaAl(v.pids, false) } }
                                            : { yazi: "Askıya Al", eylem: function () { Gorev.askiyaAl(v.pids, true) } })
            l.push({ yazi: "Öncelik", alt: p.oncelikMenusu(v) })
        }
        l.push({ ayrac: true })
        l.push({ yazi: "Dosya Konumunu Aç", devre: !Gorev.konum(v.pid), eylem: function () { p.konumAc(v.pid) } })
        if (!ayrintili) l.push({ yazi: "Ayrıntılara Git", eylem: function () { p.ayrintiyaGit(v.pid) } })
        else l.push({ yazi: "Komut Satırını Kopyala", eylem: function () { Sistem.panoyaYaz(v.komut || "") } })
        l.push({ yazi: "Özellikler", eylem: function () { ozellik.goster(v.pid) } })
        menu.goster(x, y, l)
    }
    function kullaniciMenusu(v, x, y) {
        if (v.tur !== "kullanici") { islemMenusu(v, x, y, false); return }
        menu.goster(x, y, [{ yazi: v.acik ? "Daralt" : "Genişlet", eylem: function () { Gorev.acKapa("u:" + v.uid) } },
                           { ayrac: true },
                           { yazi: "Oturumu Kapat…", tehlike: true, eylem: function () { p.oturumKapatIste(v) } }])
    }
    function hizmetMenusu(v, x, y) {
        var calisiyor = v.etkinlik === "active" || v.etkinlik === "activating" || v.etkinlik === "reloading"
        var b = v.birim
        menu.goster(x, y, [
            { yazi: "Başlat", devre: calisiyor, eylem: function () { Gorev.hizmetIslem(b, "baslat") } },
            { yazi: "Durdur", devre: !calisiyor, eylem: function () { Gorev.hizmetIslem(b, "durdur") } },
            { yazi: "Yeniden Başlat", eylem: function () { Gorev.hizmetIslem(b, "yeniden") } },
            { ayrac: true },
            v.baslangicHam === "enabled"
                ? { yazi: "Otomatik Başlatmayı Kapat", eylem: function () { Gorev.hizmetIslem(b, "devreDisi") } }
                : { yazi: "Otomatik Başlat", devre: v.baslangicHam !== "disabled", eylem: function () { Gorev.hizmetIslem(b, "etkinlestir") } },
            { ayrac: true },
            { yazi: "Ayrıntılara Git", devre: !(v.pid > 0), eylem: function () { p.ayrintiyaGit(v.pid) } },
            { yazi: "Adı Kopyala", eylem: function () { Sistem.panoyaYaz(b) } }])
    }
    function baslangicMenusu(v, x, y) {
        var k = v.kimlik
        var l = [{ yazi: v.etkin ? "Devre Dışı Bırak" : "Etkinleştir", eylem: function () { Gorev.baslangicAyarla(k, !v.etkin) } },
                 { ayrac: true },
                 { yazi: "Dosya Konumunu Aç", eylem: function () { Sistem.ac(v.yol.substring(0, v.yol.lastIndexOf("/"))) } },
                 { yazi: "Komutu Kopyala", eylem: function () { Sistem.panoyaYaz(v.komut) } }]
        if (v.kaldirilir) {
            l.push({ ayrac: true })
            l.push({ yazi: "Kaldır…", tehlike: true, eylem: function () {
                iletisim.soru("“" + v.ad + "” başlangıçtan kaldırılsın mı?", "Uygulamanın kendisi silinmez; yalnızca oturum açılışında başlatılmaz.",
                              "Kaldır", function () { Gorev.baslangicKaldir(k) }, { tehlike: true }) } })
        }
        menu.goster(x, y, l)
    }
    function hizmetSecili(islem) { if (seciliVeri.birim) Gorev.hizmetIslem(seciliVeri.birim, islem) }

    // ── Kenar çubuğu ───────────────────────────────────────────
    kenarIcerik: [
        Column {
            x: 8; y: 6; width: parent.width - 16; spacing: 2
            Repeater {
                model: p.sayfalar
                delegate: Rectangle {
                    required property var modelData
                    readonly property bool sec: p.sayfa === modelData.k
                    width: parent.width; height: 30; radius: 7
                    color: sec ? Tema.secim : km.containsMouse ? Tema.uzerinde : "transparent"
                    Row {
                        x: 10; anchors.verticalCenter: parent.verticalCenter; spacing: 9
                        Simge { kod: modelData.simge; boyut: 16; color: sec ? "white" : Tema.vurgu; anchors.verticalCenter: parent.verticalCenter }
                        Text { text: modelData.ad; color: sec ? "white" : Tema.metin; font.family: Tema.yazi; font.pixelSize: 13; anchors.verticalCenter: parent.verticalCenter }
                    }
                    MouseArea { id: km; anchors.fill: parent; hoverEnabled: true; onClicked: p.sayfa = modelData.k }
                }
            }
        },
        // Alt köşede küçük özet
        Column {
            x: 16; width: parent.width - 32; spacing: 10
            anchors.bottom: parent.bottom; anchors.bottomMargin: 16
            Repeater {
                model: [["CPU", p.perf.cpu ? p.perf.cpu.yuzde : 0, p.perf.cpu ? p.yuzde(p.perf.cpu.yuzde, 0) : "", p.renk.cpu],
                        ["Bellek", p.perf.bellek ? p.perf.bellek.yuzde : 0,
                         p.perf.bellek ? p.gbYazi(p.perf.bellek.kullanilan) + " / " + p.gbYazi(p.perf.bellek.toplam) : "", p.renk.bellek]]
                delegate: Column {
                    required property var modelData
                    width: parent.width; spacing: 5
                    Item {
                        width: parent.width; height: 14
                        Text { text: modelData[0]; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 11; font.weight: Font.DemiBold }
                        Text { anchors.right: parent.right; text: modelData[2]; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 11 }
                    }
                    Rectangle {
                        width: parent.width; height: 4; radius: 2; color: Tema.saydam(Tema.metin, 0.10)
                        Rectangle { height: parent.height; radius: 2; color: modelData[3]
                                    width: Math.max(4, parent.width * Math.min(1, modelData[1] / 100))
                                    Behavior on width { NumberAnimation { duration: 300; easing.type: Easing.OutCubic } } }
                    }
                }
            }
        }
    ]

    // ── Araç çubuğu ────────────────────────────────────────────
    solAraclar: [
        Column {
            anchors.verticalCenter: parent.verticalCenter
            Text { text: (p.sayfalar.filter(function (s) { return s.k === p.sayfa })[0] || {}).ad || ""
                   color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 14; font.weight: Font.Bold }
            Text { text: p.altYazi; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 11 }
        }
    ]
    readonly property string altYazi: {
        if (Gorev.aralik <= 0) return "Güncelleme duraklatıldı"
        switch (sayfa) {
        case "islemler": return (ozet.islem || 0) + " işlem · " + (ozet.uygulama || 0) + " uygulama"
        case "performans": return "CPU " + yuzde(perf.cpu ? perf.cpu.yuzde : 0, 0) + " · Bellek " + yuzde(perf.bellek ? perf.bellek.yuzde : 0, 0)
        case "baslangic": return Gorev.baslangicModeli.sayi + " öğe"
        case "kullanicilar": return "Oturum açmış kullanıcılar"
        case "ayrintilar": return (ozet.islem || 0) + " işlem · " + (ozet.isParcacigi || 0) + " iş parçacığı"
        case "hizmetler": return Gorev.hizmetModeli.sayi === 0 && Gorev.hizmetYukleniyor ? "Yükleniyor…" : Gorev.hizmetModeli.sayi + " hizmet"
        }
        return ""
    }

    component AracDugme: SimgeDugme {
        property string ipucu
        anchors.verticalCenter: parent ? parent.verticalCenter : undefined
        HoverHandler { id: ah }
        C.ToolTip.visible: ah.hovered && ipucu !== ""
        C.ToolTip.text: ipucu
        C.ToolTip.delay: 600
    }

    araclar: [
        AracDugme { visible: p.sayfa === "islemler" || p.sayfa === "ayrintilar"; kod: Tema.i.arti; ipucu: "Yeni görev çalıştır"; onTiklandi: p.yeniGorev() },
        Dugme {
            anchors.verticalCenter: parent.verticalCenter
            visible: p.sayfa === "islemler" || p.sayfa === "ayrintilar" || (p.sayfa === "kullanicilar" && p.seciliVeri.tur !== "kullanici")
            yazi: "Görevi Sonlandır"; etkin: p.sonlandirilir
            onTiklandi: p.sonlandirIste(p.seciliVeri, false)
        },
        Dugme {
            anchors.verticalCenter: parent.verticalCenter
            visible: p.sayfa === "kullanicilar" && p.seciliVeri.tur === "kullanici"
            yazi: "Oturumu Kapat"; onTiklandi: p.oturumKapatIste(p.seciliVeri)
        },
        Dugme {
            anchors.verticalCenter: parent.verticalCenter
            visible: p.sayfa === "baslangic"
            yazi: p.seciliVeri.etkin === false ? "Etkinleştir" : "Devre Dışı Bırak"; etkin: !!p.seciliVeri.kimlik
            onTiklandi: Gorev.baslangicAyarla(p.seciliVeri.kimlik, p.seciliVeri.etkin === false)
        },
        Sekmeler {
            anchors.verticalCenter: parent.verticalCenter
            visible: p.sayfa === "hizmetler"
            secenekler: ["Sistem", "Kullanıcı"]; secili: Gorev.hizmetKullanici ? 1 : 0
            onSecildi: (i) => { p.secili = ""; Gorev.hizmetTuru(i === 1) }
        },
        AracDugme { visible: p.sayfa === "hizmetler"; kod: 0xF040A; ipucu: "Başlat"; etkin: !!p.seciliVeri.birim && p.seciliVeri.etkinlik !== "active"; onTiklandi: p.hizmetSecili("baslat") },
        AracDugme { visible: p.sayfa === "hizmetler"; kod: 0xF04DB; ipucu: "Durdur"; etkin: p.seciliVeri.etkinlik === "active"; onTiklandi: p.hizmetSecili("durdur") },
        AracDugme { visible: p.sayfa === "hizmetler"; kod: Tema.i.yenidenBaslat; ipucu: "Yeniden başlat"; etkin: !!p.seciliVeri.birim; onTiklandi: p.hizmetSecili("yeniden") },
        Item { width: 4; height: 1; visible: p.sayfa !== "performans" },
        Alan {
            id: ara
            anchors.verticalCenter: parent.verticalCenter
            visible: p.sayfa !== "performans"
            width: p.width < 600 ? 130 : 190; simge: Tema.i.ara
            placeholderText: p.sayfa === "hizmetler" ? "Hizmet ara" : p.sayfa === "baslangic" ? "Uygulama ara" : "Ad, PID ya da komut"
            onTextChanged: Gorev.filtre = text
            Keys.onEscapePressed: { text = ""; p.contentItem.forceActiveFocus() }
        },
        AracDugme {
            id: menuDugmesi
            kod: 0xF01D8; ipucu: "Güncelleme hızı"
            onTiklandi: {
                var q = menuDugmesi.mapToItem(menu.parent, menuDugmesi.width, menuDugmesi.height + 6)
                menu.goster(q.x - menu.genislik, q.y, [
                    { yazi: "Yüksek hız (0,5 sn)", tik: Gorev.aralik === 500, eylem: function () { Gorev.aralik = 500 } },
                    { yazi: "Normal hız (1 sn)", tik: Gorev.aralik === 1000, eylem: function () { Gorev.aralik = 1000 } },
                    { yazi: "Düşük hız (4 sn)", tik: Gorev.aralik === 4000, eylem: function () { Gorev.aralik = 4000 } },
                    { yazi: "Duraklat", tik: Gorev.aralik <= 0, eylem: function () { Gorev.aralik = 0 } },
                    { ayrac: true },
                    { yazi: "Şimdi Yenile", kisayol: "F5", eylem: function () { Gorev.simdiYenile() } }])
            }
        }
    ]

    Shortcut { sequences: [StandardKey.Find]; onActivated: { ara.forceActiveFocus(); ara.selectAll() } }
    Shortcut { sequence: "F5"; onActivated: Gorev.simdiYenile() }
    Shortcut {
        sequences: [StandardKey.Delete]
        enabled: !ara.activeFocus && p.sonlandirilir && (p.sayfa === "islemler" || p.sayfa === "ayrintilar" || p.sayfa === "kullanicilar")
        onActivated: p.sonlandirIste(p.seciliVeri, false)
    }

    // ── Tablo ──────────────────────────────────────────────────
    // sutunlar: [{baslik, alan, en (0 = kalan genişlik), tur: ad|metin|sayi|cpu|bellek|disk|durum, soluk}]
    component Tablo: Item {
        id: t
        property string ad
        property var model
        property var sutunlar: []
        property var ustler: null
        property bool agac: false
        property string bos: "Gösterilecek öğe yok"
        readonly property real sabitEn: { var s = 0; for (var i = 0; i < sutunlar.length; i++) s += sutunlar[i].en; return s }
        readonly property real esnekEn: Math.max(80, lv.width - sabitEn)
        readonly property var sira: Gorev.siralama[ad] || ({})
        signal sagTik(var veri, real x, real y)
        signal ciftTik(var veri)

        function goster(k) { var i = model.sira(k); if (i >= 0) lv.positionViewAtIndex(i, ListView.Center) }
        function adim(yon) {
            var m = t.model, n = m.sayi, i = m.sira(p.secili)
            var j = i < 0 ? (yon > 0 ? 0 : n - 1) : i + yon
            while (j >= 0 && j < n && m.satir(m.anahtar(j)).tur === "baslik") j += yon
            if (j < 0 || j >= n) return
            p.secili = m.anahtar(j)
            lv.positionViewAtIndex(j, ListView.Contain)
        }

        // Başlık: sütun adı, sıralama oku ve (varsa) Windows gibi toplam değer
        Rectangle {
            id: bas
            width: parent.width; height: t.ustler ? 46 : 30
            color: Tema.zemin
            Row {
                Repeater {
                    model: t.sutunlar
                    delegate: Item {
                        id: bh
                        required property var modelData
                        required property int index
                        readonly property bool sag: modelData.tur !== "ad" && modelData.tur !== "metin" && modelData.tur !== "durum"
                        readonly property bool aktif: t.sira.alan === modelData.alan
                        width: modelData.en > 0 ? modelData.en : t.esnekEn; height: bas.height
                        Rectangle { anchors.fill: parent; color: bma.containsMouse ? Tema.uzerinde : "transparent" }
                        Column {
                            anchors.left: parent.left; anchors.right: parent.right; anchors.leftMargin: 10; anchors.rightMargin: 10
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: 1
                            Text {
                                visible: !!t.ustler
                                width: parent.width; horizontalAlignment: bh.sag ? Text.AlignRight : Text.AlignLeft
                                text: t.ustler ? (t.ustler[bh.modelData.alan] || "") : ""
                                color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 14; font.weight: Font.DemiBold
                            }
                            Row {
                                anchors.right: bh.sag ? parent.right : undefined
                                layoutDirection: bh.sag ? Qt.RightToLeft : Qt.LeftToRight
                                spacing: 2
                                Text { text: bh.modelData.baslik; color: bh.aktif ? Tema.metin : Tema.metin2; font.family: Tema.yazi; font.pixelSize: 12
                                       font.weight: bh.aktif ? Font.DemiBold : Font.Medium; anchors.verticalCenter: parent.verticalCenter }
                                Simge { visible: bh.aktif; kod: t.sira.azalan ? 0xF035D : 0xF0360; boyut: 14; color: Tema.metin2; anchors.verticalCenter: parent.verticalCenter }
                            }
                        }
                        Rectangle { visible: bh.index < t.sutunlar.length - 1; width: 1; height: parent.height - 16; anchors.right: parent.right
                                    anchors.verticalCenter: parent.verticalCenter; color: Tema.cizgi }
                        MouseArea { id: bma; anchors.fill: parent; hoverEnabled: true; onClicked: Gorev.siralamaAyarla(t.ad, bh.modelData.alan) }
                    }
                }
            }
            Rectangle { width: parent.width; height: 1; anchors.bottom: parent.bottom; color: Tema.cizgi }
        }

        ListView {
            id: lv
            anchors.top: bas.bottom; anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom
            model: t.model
            clip: true
            focus: true
            currentIndex: -1
            keyNavigationEnabled: false
            boundsBehavior: Flickable.StopAtBounds
            C.ScrollBar.vertical: C.ScrollBar { policy: lv.contentHeight > lv.height ? C.ScrollBar.AsNeeded : C.ScrollBar.AlwaysOff }
            Keys.onPressed: (e) => {
                var v = p.secili ? t.model.satir(p.secili) : ({})
                if (e.key === Qt.Key_Down) { t.adim(1); e.accepted = true }
                else if (e.key === Qt.Key_Up) { t.adim(-1); e.accepted = true }
                else if (e.key === Qt.Key_Right && v.cocukVar && !v.acik) { Gorev.acKapa(p.secili); e.accepted = true }
                else if (e.key === Qt.Key_Left && v.cocukVar && v.acik) { Gorev.acKapa(p.secili); e.accepted = true }
                else if ((e.key === Qt.Key_Return || e.key === Qt.Key_Enter) && v.tur) { t.ciftTik(v); e.accepted = true }
            }

            delegate: Item {
                id: sr
                required property var veri
                required property string k
                required property int index
                readonly property bool baslikSatiri: veri.tur === "baslik"
                readonly property bool sec: p.secili === k && !baslikSatiri
                width: lv.width; height: baslikSatiri ? 32 : 26

                Rectangle {
                    anchors.fill: parent
                    color: sr.sec ? Tema.secim : hov.hovered ? Tema.uzerinde
                         : (!sr.baslikSatiri && sr.index % 2 === 1 ? Tema.saydam(Tema.metin, Tema.koyu ? 0.03 : 0.025) : "transparent")
                }
                HoverHandler { id: hov }
                MouseArea {
                    id: sma
                    anchors.fill: parent
                    acceptedButtons: Qt.LeftButton | Qt.RightButton
                    onPressed: (e) => { lv.forceActiveFocus(); if (!sr.baslikSatiri) p.secili = sr.k }
                    onClicked: (e) => {
                        if (sr.baslikSatiri) { Gorev.acKapa(sr.k); return }
                        if (e.button === Qt.RightButton) {
                            var q = sma.mapToItem(menu.parent, e.x, e.y)
                            t.sagTik(sr.veri, q.x, q.y)
                        }
                    }
                    onDoubleClicked: (e) => {
                        if (e.button !== Qt.LeftButton || sr.baslikSatiri) return
                        if (sr.veri.cocukVar) Gorev.acKapa(sr.k)
                        else t.ciftTik(sr.veri)
                    }
                }

                // Bölüm başlığı (Uygulamalar / Arka plan işlemleri / Sistem işlemleri)
                Row {
                    visible: sr.baslikSatiri
                    x: 8; anchors.verticalCenter: parent.verticalCenter; spacing: 4
                    Simge { kod: Tema.i.ileri; boyut: 15; color: Tema.metin3; rotation: sr.veri.acik ? 90 : 0; anchors.verticalCenter: parent.verticalCenter
                            Behavior on rotation { NumberAnimation { duration: 120 } } }
                    Text { text: (sr.veri.ad || "") + " (" + (sr.veri.sayi || 0) + ")"; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 12
                           font.weight: Font.DemiBold; anchors.verticalCenter: parent.verticalCenter }
                }

                Row {
                    visible: !sr.baslikSatiri
                    height: parent.height
                    Repeater {
                        model: t.sutunlar
                        delegate: Item {
                            id: h
                            required property var modelData
                            readonly property string tur: modelData.tur
                            readonly property var v: sr.veri[modelData.alan]
                            readonly property bool sag: tur !== "ad" && tur !== "metin" && tur !== "durum"
                            readonly property color yaziRengi: sr.sec ? "white" : (modelData.soluk || sr.veri.etkin === false ? Tema.metin2 : Tema.metin)
                            width: modelData.en > 0 ? modelData.en : t.esnekEn; height: sr.height

                            Rectangle {
                                anchors.fill: parent; anchors.leftMargin: 1; anchors.rightMargin: 1
                                visible: !sr.sec && (h.tur === "cpu" || h.tur === "bellek" || h.tur === "disk" || h.tur === "gpu")
                                color: visible ? p.isi(p.isiOrani(h.tur, h.v)) : "transparent"
                            }
                            // Ad hücresi: girinti, aç/kapa oku, simge, ad
                            Item {
                                visible: h.tur === "ad"
                                anchors.fill: parent
                                Item {
                                    id: ok
                                    x: 6 + (sr.veri.derinlik || 0) * 22; width: t.agac ? 16 : 0; height: parent.height
                                    Simge { anchors.centerIn: parent; visible: t.agac && !!sr.veri.cocukVar; kod: Tema.i.ileri; boyut: 15
                                            color: sr.sec ? "white" : Tema.metin2; rotation: sr.veri.acik ? 90 : 0
                                            Behavior on rotation { NumberAnimation { duration: 120 } } }
                                    MouseArea { anchors.fill: parent; enabled: t.agac && !!sr.veri.cocukVar; onClicked: Gorev.acKapa(sr.k) }
                                }
                                Rozet {
                                    id: us
                                    x: ok.x + ok.width + 4; anchors.verticalCenter: parent.verticalCenter
                                    boyut: 16; visible: h.tur === "ad" && p.rozetli(sr.veri)
                                    simge: visible ? (sr.veri.simge || "") : ""; ad: sr.veri.ad || ""
                                    anahtar: sr.veri.uyg || sr.veri.kimlik || sr.veri.ad || ""
                                }
                                Simge {
                                    id: ms
                                    x: us.x; anchors.verticalCenter: parent.verticalCenter
                                    visible: !us.visible && kod !== 0; kod: p.satirIkonu(sr.veri); boyut: 16
                                    color: sr.sec ? "white" : sr.veri.tur === "kullanici" ? Tema.vurgu : Tema.metin2
                                }
                                Text {
                                    x: us.x + (us.visible || ms.visible ? 24 : 2); width: parent.width - x - 8
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: (sr.veri.ad || "") + (sr.veri.tur === "uyg" && sr.veri.sayi > 1 ? "  (" + sr.veri.sayi + ")" : "")
                                          + (sr.veri.tur === "kullanici" && sr.veri.tamAd && sr.veri.tamAd !== sr.veri.ad ? "  —  " + sr.veri.tamAd : "")
                                    color: h.yaziRengi; font.family: Tema.yazi; font.pixelSize: 13
                                    font.weight: sr.veri.tur === "uyg" || sr.veri.tur === "kullanici" ? Font.Medium : Font.Normal
                                    elide: Text.ElideRight
                                }
                            }
                            // Durum noktası (hizmetler)
                            Rectangle {
                                visible: h.tur === "durum"
                                x: 10; anchors.verticalCenter: parent.verticalCenter; width: 7; height: 7; radius: 3.5
                                color: sr.veri.etkinlik === "active" ? Tema.yesil : sr.veri.etkinlik === "failed" ? Tema.kirmizi
                                     : (sr.veri.etkinlik === "activating" || sr.veri.etkinlik === "deactivating") ? Tema.sari : Tema.metin3
                                border.width: sr.sec ? 1 : 0; border.color: "white"
                            }
                            Text {
                                visible: h.tur !== "ad"
                                anchors.fill: parent
                                leftPadding: h.tur === "durum" ? 24 : 10; rightPadding: 10
                                verticalAlignment: Text.AlignVCenter
                                horizontalAlignment: h.sag ? Text.AlignRight : Text.AlignLeft
                                text: h.tur !== "ad" ? p.hucreYazi(h.tur, h.v, sr.veri) : ""
                                color: h.yaziRengi; font.family: Tema.yazi; font.pixelSize: 13
                                elide: Text.ElideRight
                            }
                        }
                    }
                }
            }
        }

        Text {
            visible: t.model && t.model.sayi === 0
            anchors.centerIn: lv
            text: t.bos; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 13
        }
    }

    // ── İşlemler ───────────────────────────────────────────────
    Tablo {
        anchors.fill: parent
        visible: p.sayfa === "islemler"
        ad: "islem"; model: Gorev.islemModeli; agac: true
        bos: ara.text ? "“" + ara.text + "” ile eşleşen işlem yok" : "İşlemler okunuyor…"
        sutunlar: [{ baslik: "Ad", alan: "ad", en: 0, tur: "ad" }, { baslik: "CPU", alan: "cpu", en: 84, tur: "cpu" },
                   { baslik: "Bellek", alan: "bellek", en: 100, tur: "bellek" }, { baslik: "Disk", alan: "disk", en: 96, tur: "disk" },
                   { baslik: "GPU", alan: "gpu", en: 76, tur: "gpu" }]
        ustler: ({ cpu: p.yuzde(p.perf.cpu ? p.perf.cpu.yuzde : 0, 0), bellek: p.yuzde(p.perf.bellek ? p.perf.bellek.yuzde : 0, 0),
                   disk: p.yuzde(p.ozet.diskEtkin || 0, 0), gpu: p.yuzde(p.ozet.gpu || 0, 0) })
        onSagTik: (veri, x, y) => p.islemMenusu(veri, x, y, false)
        onCiftTik: (veri) => ozellik.goster(veri.pid)
    }

    // ── Performans ─────────────────────────────────────────────
    function perfOgeleri() {
        var l = [], d = perf, i
        if (!d.cpu) return l
        l.push({ k: "cpu", baslik: "CPU", alt: yuzde(d.cpu.yuzde, 0) + "  " + ghz(d.cpu.hiz), gecmis: d.cpu.gecmis, renk: renk.cpu, enBuyuk: 100 })
        l.push({ k: "bellek", baslik: "Bellek", alt: gbYazi(d.bellek.kullanilan) + " / " + gbYazi(d.bellek.toplam) + " (" + yuzde(d.bellek.yuzde, 0) + ")",
                 gecmis: d.bellek.gecmis, renk: renk.bellek, enBuyuk: 100 })
        for (i = 0; i < d.diskler.length; i++) {
            var k = d.diskler[i]
            l.push({ k: "disk:" + k.ad, baslik: "Disk " + i + " (" + k.ad + ")", alt: k.tur + "\n" + yuzde(k.etkin, 0), gecmis: k.gecmis, renk: renk.disk, enBuyuk: 100 })
        }
        for (i = 0; i < d.aglar.length; i++) {
            var a = d.aglar[i]
            l.push({ k: "ag:" + a.ad, baslik: a.tur, alt: (a.baglanti || a.ad) + "\nG: " + bitYazi(a.gonder) + "  A: " + bitYazi(a.al),
                     gecmis: a.alGecmis, ikinci: a.gonderGecmis, renk: renk.ag, enBuyuk: 0 })
        }
        for (i = 0; i < d.gpular.length; i++) {
            var g = d.gpular[i]
            l.push({ k: "gpu:" + g.ad, baslik: "GPU " + i + (g.sanal ? " (sanal)" : ""), gecmis: g.gecmis, renk: renk.gpu, enBuyuk: 100,
                     alt: g.isim + "\n" + yuzde(g.yuzde, 0) + (g.sicaklik > 0 ? "  (" + Math.round(g.sicaklik) + " °C)" : "") })
        }
        // Enerji: dizüstü pili (macOS Etkinlik İzleyici → Enerji)
        for (i = 0; i < (d.piller || []).length; i++) {
            var b = d.piller[i]
            l.push({ k: "pil:" + b.ad, baslik: "Pil" + (d.piller.length > 1 ? " " + i : ""), gecmis: b.gecmis, renk: renk.pil, enBuyuk: 100,
                     alt: yuzde(b.yuzde, 0) + "  " + b.durum + (b.guc > 0 ? "\n" + ondalik(b.guc, 1) + " W" : "") })
        }
        return l
    }
    function kalanYazi(s) {
        if (!(s > 0)) return "—"
        var sa = Math.floor(s / 3600), dk = Math.round(s % 3600 / 60)
        return (sa > 0 ? sa + " sa " : "") + dk + " dk"
    }
    readonly property var perfListe: perfOgeleri()
    readonly property var perfSecim: {
        var d = perf, k = perfSecili, i
        if (!d.cpu) return { tur: "", v: ({}), sira: 0 }
        if (k === "bellek") return { tur: "bellek", v: d.bellek, sira: 0 }
        for (i = 0; i < d.diskler.length; i++) if ("disk:" + d.diskler[i].ad === k) return { tur: "disk", v: d.diskler[i], sira: i }
        for (i = 0; i < d.aglar.length; i++) if ("ag:" + d.aglar[i].ad === k) return { tur: "ag", v: d.aglar[i], sira: i }
        for (i = 0; i < d.gpular.length; i++) if ("gpu:" + d.gpular[i].ad === k) return { tur: "gpu", v: d.gpular[i], sira: i }
        for (i = 0; i < (d.piller || []).length; i++) if ("pil:" + d.piller[i].ad === k) return { tur: "pil", v: d.piller[i], sira: i }
        return { tur: "cpu", v: d.cpu, sira: 0 }
    }
    readonly property color perfRenk: perfSecim.tur === "bellek" ? renk.bellek : perfSecim.tur === "disk" ? renk.disk
                                    : perfSecim.tur === "ag" ? renk.ag : perfSecim.tur === "gpu" ? renk.gpu : perfSecim.tur === "pil" ? renk.pil : renk.cpu
    // Ayrıntılar: büyük değerler [etiket, değer, nokta rengi] ve bilgi satırları [etiket, değer]
    readonly property var perfDegerler: {
        var s = perfSecim, v = s.v, b = [], l = []
        if (s.tur === "cpu") {
            b = [["Kullanım", yuzde(v.yuzde, 0)], ["Hız", ghz(v.hiz)]]
            if (v.sicaklik > 0) b.push(["Sıcaklık", ondalik(v.sicaklik, 0) + " °C"])
            b.push(["İşlemler", String(v.islem)], ["İş parçacıkları", String(v.isParcacigi)], ["Tanıtıcılar", String(v.tanitici)],
                   ["Çalışma süresi", sureYazi(v.calisma)])
            l = [["En yüksek hız", ghz(v.enYuksekHiz)], ["Yuvalar", String(v.yuva)], ["Çekirdekler", String(v.cekirdekSayisi)],
                 ["Mantıksal işlemciler", String(v.mantiksal)], ["Sanallaştırma", v.sanallastirma]]
            if (v.sanalMakine) l.push(["Sanal makine", "Evet"])
            l = l.concat(v.onbellek || [])
        } else if (s.tur === "bellek") {
            b = [["Kullanımda", gbYazi(v.kullanilan), renk.bellek], ["Kullanılabilir", gbYazi(v.kullanilabilir)],
                 ["Önbellekte", gbYazi(v.onbellek), Tema.saydam(renk.bellek, 0.4)], ["Takas", gbYazi(v.takasKullanilan) + " / " + gbYazi(v.takasToplam)]]
            l = [["Toplam", gbYazi(v.toplam)], ["Boş", gbYazi(v.bos)], ["Paylaşılan", bellekYazi(v.paylasilan)],
                 ["Arabellek", bellekYazi(v.arabellek)], ["Yazılmayı bekleyen", bellekYazi(v.kirli)]]
        } else if (s.tur === "disk") {
            b = [["Etkin süre", yuzde(v.etkin, 0)], ["Okuma hızı", hizYazi(v.oku), renk.disk], ["Yazma hızı", hizYazi(v.yaz), ikinciRenk(renk.disk)]]
            l = [["Kapasite", kapasite(v.boyut)], ["Model", v.model || "—"], ["Tür", v.tur],
                 ["Bağlama noktaları", (v.bolumler || []).length ? v.bolumler.join(", ") : "Bağlı değil"]]
        } else if (s.tur === "ag") {
            b = [["Al", bitYazi(v.al), renk.ag], ["Gönder", bitYazi(v.gonder), ikinciRenk(renk.ag)]]
            l = [["Bağdaştırıcı", v.ad], ["Bağlantı", v.baglanti || (v.durum === "up" ? "Bağlı" : "Bağlı değil")], ["Bağlantı türü", v.tur],
                 ["IPv4 adresi", v.ipv4 || "—"], ["IPv6 adresi", v.ipv6 || "—"],
                 ["Bağlantı hızı", v.hiz > 0 ? (v.hiz >= 1000 ? ondalik(v.hiz / 1000, v.hiz % 1000 ? 1 : 0) + " Gb/sn" : v.hiz + " Mb/sn") : "—"],
                 ["Fiziksel adres", (v.mac || "—").toUpperCase()]]
        } else if (s.tur === "gpu") {
            b = [["Kullanım", yuzde(v.yuzde, 0)]]
            if (v.ayrilmisToplam > 0 || v.ayrilmisKullanilan > 0)
                b.push(["Ayrılmış GPU belleği", gbYazi(v.ayrilmisKullanilan) + (v.ayrilmisToplam > 0 ? " / " + gbYazi(v.ayrilmisToplam) : "")])
            if (v.paylasilanToplam > 0 || v.paylasilanKullanilan > 0)
                b.push(["Paylaşılan GPU belleği", gbYazi(v.paylasilanKullanilan) + (v.paylasilanToplam > 0 ? " / " + gbYazi(v.paylasilanToplam) : "")])
            if (v.sicaklik > 0) b.push(["Sıcaklık", Math.round(v.sicaklik) + " °C"])
            if (v.saat > 0) b.push(["Saat hızı", v.saat >= 1000 ? ghz(v.saat) : v.saat + " MHz"])
            if (v.guc > 0) b.push(["Güç", ondalik(v.guc, v.guc < 10 ? 1 : 0) + " W"])
            l = [["Ad", v.isim || "—"], ["Sürücü", v.surucu || "—"], ["Konum", v.pci ? "PCI " + v.pci : v.ad],
                 ["Tür", v.sanal ? "Sanal" : "Fiziksel"], ["Aygıt", "/dev/dri/" + v.ad]]
        } else if (s.tur === "pil") {
            b = [["Şarj düzeyi", yuzde(v.yuzde, 0), renk.pil], ["Durum", v.durum], ["Anlık güç", v.guc > 0 ? ondalik(v.guc, 1) + " W" : "—"],
                 [v.sarj ? "Dolmasına kalan" : "Kalan süre", kalanYazi(v.kalan)]]
            l = [["Pil sağlığı", v.saglik > 0 ? "%" + v.saglik + (v.saglik >= 80 ? " (iyi)" : " (servis önerilir)") : "—"],
                 ["Şarj döngüsü", v.dongu > 0 ? String(v.dongu) : "—"], ["Üretici", v.uretici || "—"], ["Model", v.model || "—"],
                 ["Teknoloji", v.teknoloji || "—"]]
        }
        return { buyuk: b, bilgi: l }
    }

    component Grafik: Canvas {
        id: g
        property var seriler: []            // ilki dolgulu çizgi, ikincisi yalnızca çizgi
        property color renk: Tema.vurgu
        property real enBuyuk: 0            // 0: otomatik ölçek
        property bool mini: false
        readonly property real olcek: enBuyuk > 0 ? enBuyuk : p.otoOlcek(seriler)
        readonly property bool koyu: Tema.koyu
        onSerilerChanged: requestPaint()
        onOlcekChanged: requestPaint()
        onKoyuChanged: requestPaint()
        onRenkChanged: requestPaint()
        onWidthChanged: requestPaint()
        onHeightChanged: requestPaint()
        onVisibleChanged: if (visible) requestPaint()
        onPaint: {
            var c = getContext("2d"), w = width, h = height, r = g.renk
            c.reset()
            c.fillStyle = Qt.rgba(r.r, r.g, r.b, g.koyu ? 0.07 : 0.035)
            c.fillRect(0, 0, w, h)
            if (!g.mini) {
                c.strokeStyle = Qt.rgba(r.r, r.g, r.b, g.koyu ? 0.16 : 0.12)
                c.lineWidth = 1
                c.beginPath()
                for (var i = 1; i < 10; i++) { var x = Math.round(w * i / 10) + 0.5; c.moveTo(x, 0); c.lineTo(x, h) }
                for (i = 1; i < 4; i++) { var y = Math.round(h * i / 4) + 0.5; c.moveTo(0, y); c.lineTo(w, y) }
                c.stroke()
            }
            var adim = (w - 1) / 59
            for (var s = g.seriler.length - 1; s >= 0; s--) {
                var d = g.seriler[s]
                if (!d || d.length < 2) continue
                var noktalar = []
                for (var j = 0; j < d.length; j++)
                    noktalar.push([w - 0.5 - (d.length - 1 - j) * adim, h - 1 - Math.min(1, Math.max(0, d[j]) / g.olcek) * (h - 2)])
                if (s === 0) {
                    c.beginPath()
                    c.moveTo(noktalar[0][0], h)
                    for (j = 0; j < noktalar.length; j++) c.lineTo(noktalar[j][0], noktalar[j][1])
                    c.lineTo(noktalar[noktalar.length - 1][0], h)
                    c.closePath()
                    c.fillStyle = Qt.rgba(r.r, r.g, r.b, g.koyu ? 0.26 : 0.18)
                    c.fill()
                }
                c.beginPath()
                c.moveTo(noktalar[0][0], noktalar[0][1])
                for (j = 1; j < noktalar.length; j++) c.lineTo(noktalar[j][0], noktalar[j][1])
                c.strokeStyle = s === 0 ? r : p.ikinciRenk(r)
                c.lineWidth = g.mini ? 1 : 1.5
                c.lineJoin = "round"
                c.stroke()
            }
            c.strokeStyle = Qt.rgba(r.r, r.g, r.b, g.mini ? 0.6 : 0.45)
            c.lineWidth = 1
            c.strokeRect(0.5, 0.5, w - 1, h - 1)
        }
    }

    component Deger: Column {
        property string etiket
        property string deger
        property color nokta: "transparent"
        spacing: 2
        Row {
            spacing: 5
            Rectangle { visible: nokta.a > 0; width: 8; height: 8; radius: 4; color: nokta; anchors.verticalCenter: parent.verticalCenter }
            Text { text: etiket; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 11 }
        }
        Text { text: deger; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 19 }
    }

    Item {
        id: perfAlan
        anchors.fill: parent
        visible: p.sayfa === "performans"

        ListView {
            id: pl
            width: 232; height: parent.height
            topMargin: 10; bottomMargin: 10; spacing: 2
            clip: true; boundsBehavior: Flickable.StopAtBounds
            model: p.perfListe.length
            delegate: Rectangle {
                id: pk
                required property int index
                readonly property var o: p.perfListe[index] || ({})
                readonly property bool sec: p.perfSecili === o.k
                x: 8; width: pl.width - 16; height: 62; radius: 9
                color: sec ? Tema.secimSoluk : pkm.containsMouse ? Tema.uzerinde : "transparent"
                Grafik {
                    x: 8; anchors.verticalCenter: parent.verticalCenter; width: 66; height: 44
                    mini: true; renk: pk.o.renk || Tema.vurgu; enBuyuk: pk.o.enBuyuk || 0
                    seriler: [pk.o.gecmis || [], pk.o.ikinci || []]
                }
                Column {
                    x: 84; width: parent.width - 92; anchors.verticalCenter: parent.verticalCenter; spacing: 1
                    Row {
                        width: parent.width; spacing: 5
                        Simge { kod: p.perfIkonu(pk.o.k || "cpu", pk.o.baslik); boyut: 14; color: pk.o.renk || Tema.vurgu; anchors.verticalCenter: parent.verticalCenter }
                        Text { width: parent.width - 19; text: pk.o.baslik || ""; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 13
                               font.weight: Font.DemiBold; elide: Text.ElideRight; anchors.verticalCenter: parent.verticalCenter }
                    }
                    Text { width: parent.width; text: pk.o.alt || ""; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 11; elide: Text.ElideRight
                           maximumLineCount: 2; lineHeight: 1.1 }
                }
                MouseArea { id: pkm; anchors.fill: parent; hoverEnabled: true; onClicked: p.perfSecili = pk.o.k }
            }
        }
        Rectangle { x: pl.width; width: 1; height: parent.height; color: Tema.cizgi; opacity: 0.6 }

        Kaydirma {
            x: pl.width + 1; width: parent.width - x; height: parent.height
            bosluk: 22
            Column {
                width: parent.width; spacing: 10
                // Başlık
                Item {
                    width: parent.width; height: 34
                    Simge {
                        id: perfSimge
                        anchors.verticalCenter: perfBaslik.verticalCenter
                        kod: p.perfIkonu(p.perfSecim.tur === "cpu" ? "cpu" : p.perfSecim.tur === "bellek" ? "bellek" : p.perfSecim.tur + ":", p.perfSecim.v.tur)
                        boyut: 24; color: p.perfRenk
                    }
                    Text {
                        id: perfBaslik
                        x: perfSimge.width + 8
                        anchors.bottom: parent.bottom
                        text: { var s = p.perfSecim
                                return s.tur === "bellek" ? "Bellek" : s.tur === "disk" ? "Disk " + s.sira + " (" + s.v.ad + ")"
                                     : s.tur === "ag" ? s.v.tur : s.tur === "gpu" ? "GPU " + s.sira : s.tur === "pil" ? "Pil" : "CPU" }
                        color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 26; font.weight: Font.Bold
                    }
                    Text {
                        anchors.right: parent.right; anchors.baseline: perfBaslik.baseline
                        width: Math.min(implicitWidth, parent.width - perfBaslik.x - perfBaslik.width - 24); elide: Text.ElideRight
                        text: { var s = p.perfSecim
                                return s.tur === "bellek" ? p.gbYazi(s.v.toplam) : s.tur === "disk" ? (s.v.model || "")
                                     : s.tur === "ag" ? (s.v.baglanti || s.v.ad || "") : s.tur === "gpu" ? (s.v.isim || "") : s.tur === "pil" ? ((s.v.uretici || "") + " " + (s.v.model || "")).trim()
                                     : (s.v.model || "") }
                        color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 15
                    }
                }
                // Büyük grafik
                Item {
                    width: parent.width; height: 16
                    Text { text: p.perfSecim.tur === "bellek" ? "Bellek kullanımı" : p.perfSecim.tur === "disk" ? "Etkin süre"
                               : p.perfSecim.tur === "ag" ? "Aktarım hızı" : p.perfSecim.tur === "pil" ? "Şarj düzeyi" : "% Kullanım"
                           color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 11 }
                    Text { anchors.right: parent.right
                           text: p.perfSecim.tur === "bellek" ? p.gbYazi(p.perfSecim.v.toplam) : p.perfSecim.tur === "ag" ? p.bitYazi(buyukGrafik.olcek) : "%100"
                           color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 11 }
                }
                Grafik {
                    id: buyukGrafik
                    width: parent.width; height: Math.max(150, Math.min(300, p.height - 380))
                    renk: p.perfRenk
                    enBuyuk: p.perfSecim.tur === "ag" ? 0 : 100
                    seriler: p.perfSecim.tur === "ag" ? [p.perfSecim.v.alGecmis || [], p.perfSecim.v.gonderGecmis || []] : [p.perfSecim.v.gecmis || []]
                }
                Item {
                    width: parent.width; height: 14
                    Text { text: "60 saniye"; color: Tema.metin3; font.family: Tema.yazi; font.pixelSize: 11 }
                    Text { anchors.right: parent.right; text: "0"; color: Tema.metin3; font.family: Tema.yazi; font.pixelSize: 11 }
                }
                // GPU: motor başına kullanım (Windows gibi 3D / Kopyalama / Video kod çözme / Video kodlama)
                Column {
                    id: motorAlani
                    readonly property var motorlar: p.perfSecim.tur === "gpu" ? (p.perfSecim.v.motorlar || []) : []
                    visible: motorlar.length > 0
                    width: parent.width; spacing: 6
                    Grid {
                        width: parent.width; columns: 2; columnSpacing: 16; rowSpacing: 10
                        Repeater {
                            model: motorAlani.motorlar.length
                            delegate: Column {
                                id: mk
                                required property int index
                                readonly property var m: motorAlani.motorlar[index] || ({})
                                width: (motorAlani.width - 16) / 2; spacing: 4
                                Item {
                                    width: parent.width; height: 15
                                    Text { text: mk.m.ad || ""; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 11 }
                                    Text { anchors.right: parent.right; text: p.yuzde(mk.m.yuzde || 0, 0); color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 11 }
                                }
                                Grafik { width: parent.width; height: 64; renk: p.renk.gpu; enBuyuk: 100; seriler: [mk.m.gecmis || []] }
                            }
                        }
                    }
                    Text {
                        visible: p.perfSecim.v.surucu !== "nvidia"
                        width: parent.width; wrapMode: Text.WordWrap
                        text: "Motor kullanımı, bu oturumun okuyabildiği işlemlerin DRM istatistiklerinden hesaplanır."
                        color: Tema.metin3; font.family: Tema.yazi; font.pixelSize: 11
                    }
                }
                // Disk: aktarım hızı grafiği
                Column {
                    visible: p.perfSecim.tur === "disk"
                    width: parent.width; spacing: 6
                    Item { width: parent.width; height: 16
                        Text { text: "Disk aktarım hızı"; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 11 }
                        Text { anchors.right: parent.right; text: p.hizYazi(diskGrafik.olcek); color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 11 } }
                    Grafik {
                        id: diskGrafik
                        width: parent.width; height: 80; renk: p.renk.disk
                        seriler: p.perfSecim.tur === "disk" ? [p.perfSecim.v.okuGecmis || [], p.perfSecim.v.yazGecmis || []] : []
                    }
                }
                // CPU: mantıksal işlemci başına anlık yük
                Column {
                    visible: p.perfSecim.tur === "cpu" && (p.perfSecim.v.cekirdekler || []).length > 1
                    width: parent.width; spacing: 6
                    Text { text: "Mantıksal işlemciler"; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 11 }
                    Row {
                        id: cekirdekSirasi
                        readonly property var liste: p.perfSecim.tur === "cpu" ? (p.perfSecim.v.cekirdekler || []) : []
                        spacing: 3
                        Repeater {
                            model: cekirdekSirasi.liste.length
                            delegate: Rectangle {
                                required property int index
                                width: Math.max(3, Math.min(22, (cekirdekSirasi.parent.width - cekirdekSirasi.liste.length * 3) / Math.max(1, cekirdekSirasi.liste.length)))
                                height: 30; radius: 3; color: Tema.saydam(p.renk.cpu, Tema.koyu ? 0.14 : 0.10)
                                Rectangle {
                                    anchors.bottom: parent.bottom; width: parent.width; radius: 3; color: p.renk.cpu
                                    height: Math.max(2, parent.height * Math.min(1, (cekirdekSirasi.liste[index] || 0) / 100))
                                    Behavior on height { NumberAnimation { duration: 250; easing.type: Easing.OutCubic } }
                                }
                            }
                        }
                    }
                }
                // Bellek bileşimi
                Column {
                    visible: p.perfSecim.tur === "bellek"
                    width: parent.width; spacing: 6
                    readonly property var b: p.perfSecim.tur === "bellek" ? p.perfSecim.v : ({ toplam: 1 })
                    Text { text: "Bellek bileşimi"; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 11 }
                    Rectangle {
                        id: bilesim
                        width: parent.width; height: 24; radius: 6; clip: true
                        color: "transparent"; border.color: Tema.saydam(p.renk.bellek, 0.5)
                        readonly property var b: parent.b
                        Row {
                            x: 1; y: 1; height: parent.height - 2
                            Rectangle { height: parent.height; color: Tema.saydam(p.renk.bellek, 0.75); radius: 5
                                        width: (bilesim.width - 2) * Math.min(1, (bilesim.b.kullanilan || 0) / (bilesim.b.toplam || 1)) }
                            Rectangle { height: parent.height; color: Tema.saydam(p.renk.bellek, 0.28)
                                        width: (bilesim.width - 2) * Math.min(1, (bilesim.b.geriKazanilir || 0) / (bilesim.b.toplam || 1)) }
                        }
                    }
                    Row {
                        spacing: 16
                        Repeater {
                            model: [["Kullanımda", Tema.saydam(p.renk.bellek, 0.75)], ["Önbellek (geri kazanılabilir)", Tema.saydam(p.renk.bellek, 0.28)], ["Boş", "transparent"]]
                            delegate: Row {
                                required property var modelData
                                spacing: 5
                                Rectangle { width: 9; height: 9; radius: 2; color: modelData[1]; border.color: Tema.saydam(p.renk.bellek, 0.5); anchors.verticalCenter: parent.verticalCenter }
                                Text { text: modelData[0]; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 11 }
                            }
                        }
                    }
                }
                Item { width: 1; height: 6 }
                // Değerler ve bilgiler
                Row {
                    width: parent.width; spacing: 24
                    Flow {
                        width: Math.min(360, parent.width * 0.48); spacing: 16
                        Repeater {
                            model: p.perfDegerler.buyuk
                            delegate: Deger {
                                required property var modelData
                                width: Math.max(96, implicitWidth)
                                etiket: modelData[0]; deger: modelData[1]; nokta: modelData[2] || "transparent"
                            }
                        }
                    }
                    Column {
                        width: parent.width - Math.min(360, parent.width * 0.48) - 24; spacing: 6
                        Repeater {
                            model: p.perfDegerler.bilgi
                            delegate: Row {
                                required property var modelData
                                width: parent.width; spacing: 10
                                Text { width: Math.min(150, parent.width * 0.45); text: modelData[0]; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 12; elide: Text.ElideRight }
                                Text { width: parent.width - Math.min(150, parent.width * 0.45) - 10; text: modelData[1]; color: Tema.metin
                                       font.family: Tema.yazi; font.pixelSize: 12; elide: Text.ElideMiddle }
                            }
                        }
                    }
                }
            }
        }
    }

    // ── Başlangıç ──────────────────────────────────────────────
    Tablo {
        anchors.fill: parent
        visible: p.sayfa === "baslangic"
        ad: "baslangic"; model: Gorev.baslangicModeli
        bos: ara.text ? "Eşleşen öğe yok" : "Oturum açılışında başlayan uygulama yok"
        sutunlar: [{ baslik: "Ad", alan: "ad", en: 230, tur: "ad" }, { baslik: "Komut", alan: "komut", en: 0, tur: "metin", soluk: true },
                   { baslik: "Konum", alan: "konum", en: 92, tur: "metin" }, { baslik: "Durum", alan: "durum", en: 120, tur: "metin" }]
        onSagTik: (veri, x, y) => p.baslangicMenusu(veri, x, y)
        onCiftTik: (veri) => Gorev.baslangicAyarla(veri.kimlik, !veri.etkin)
    }

    // ── Kullanıcılar ───────────────────────────────────────────
    Tablo {
        anchors.fill: parent
        visible: p.sayfa === "kullanicilar"
        ad: "kullanici"; model: Gorev.kullaniciModeli; agac: true
        sutunlar: [{ baslik: "Kullanıcı", alan: "ad", en: 0, tur: "ad" }, { baslik: "Durum", alan: "durum", en: 104, tur: "metin" },
                   { baslik: "Oturum", alan: "oturum", en: 140, tur: "metin", soluk: true }, { baslik: "CPU", alan: "cpu", en: 80, tur: "cpu" },
                   { baslik: "Bellek", alan: "bellek", en: 100, tur: "bellek" }, { baslik: "Disk", alan: "disk", en: 96, tur: "disk" },
                   { baslik: "GPU", alan: "gpu", en: 70, tur: "gpu" }]
        ustler: ({ cpu: p.yuzde(p.perf.cpu ? p.perf.cpu.yuzde : 0, 0), bellek: p.yuzde(p.perf.bellek ? p.perf.bellek.yuzde : 0, 0),
                   disk: p.yuzde(p.ozet.diskEtkin || 0, 0), gpu: p.yuzde(p.ozet.gpu || 0, 0) })
        onSagTik: (veri, x, y) => p.kullaniciMenusu(veri, x, y)
        onCiftTik: (veri) => { if (veri.pid) ozellik.goster(veri.pid) }
    }

    // ── Ayrıntılar ─────────────────────────────────────────────
    Tablo {
        id: ayrintiTablo
        anchors.fill: parent
        visible: p.sayfa === "ayrintilar"
        ad: "ayrinti"; model: Gorev.ayrintiModeli
        bos: ara.text ? "“" + ara.text + "” ile eşleşen işlem yok" : "İşlemler okunuyor…"
        sutunlar: [{ baslik: "Ad", alan: "ad", en: 164, tur: "ad" }, { baslik: "PID", alan: "pid", en: 60, tur: "sayi" },
                   { baslik: "Durum", alan: "durum", en: 84, tur: "metin" }, { baslik: "Kullanıcı", alan: "kullanici", en: 84, tur: "metin" },
                   { baslik: "CPU", alan: "cpu", en: 62, tur: "cpu" }, { baslik: "Bellek", alan: "bellek", en: 88, tur: "bellek" },
                   { baslik: "GPU", alan: "gpu", en: 58, tur: "gpu" }, { baslik: "GPU motoru", alan: "gpuMotor", en: 104, tur: "metin", soluk: true },
                   { baslik: "Komut satırı", alan: "komut", en: 0, tur: "metin", soluk: true }]
        onSagTik: (veri, x, y) => p.islemMenusu(veri, x, y, true)
        onCiftTik: (veri) => ozellik.goster(veri.pid)
    }

    // ── Hizmetler ──────────────────────────────────────────────
    Tablo {
        anchors.fill: parent
        visible: p.sayfa === "hizmetler"
        ad: "hizmet"; model: Gorev.hizmetModeli
        bos: Gorev.hizmetYukleniyor ? "Hizmetler yükleniyor…" : ara.text ? "Eşleşen hizmet yok" : "Hizmet bulunamadı"
        sutunlar: [{ baslik: "Ad", alan: "ad", en: 220, tur: "ad" }, { baslik: "PID", alan: "pid", en: 66, tur: "sayi" },
                   { baslik: "Açıklama", alan: "aciklama", en: 0, tur: "metin", soluk: true },
                   { baslik: "Durum", alan: "durum", en: 118, tur: "durum" }, { baslik: "Başlangıç", alan: "baslangic", en: 100, tur: "metin" }]
        onSagTik: (veri, x, y) => p.hizmetMenusu(veri, x, y)
        onCiftTik: (veri) => { if (veri.pid > 0) p.ayrintiyaGit(veri.pid) }
    }

    // ── Özellikler penceresi ───────────────────────────────────
    C.Popup {
        id: ozellik
        property var v: ({})
        readonly property var satirlar: {
            var v = ozellik.v, l = []
            if (!v.pid) return l
            var adaylar = [["Durum", v.durum], ["Üst işlem", v.ustAd ? v.ustAd + " (" + v.ppid + ")" : String(v.ppid)],
                           ["Başlama zamanı", v.baslama], ["İş parçacıkları", String(v.is)], ["Öncelik (nice)", String(v.nice)],
                           ["Özel bellek", p.bellekYazi(v.bellek)],
                           ["GPU", v.gpu > 0 ? p.yuzde(v.gpu) + (v.gpuMotor ? "  ·  " + v.gpuMotor : "") : ""],
                           ["GPU belleği", v.gpuBellek > 0 ? p.bellekYazi(v.gpuBellek) : ""], ["Yerleşik bellek", v.rss], ["Sanal bellek", v.sanal], ["Takas", v.takas],
                           ["Hizmet", v.birim], ["Yürütülebilir dosya", v.exe], ["Çalışma dizini", v.cwd], ["Komut satırı", v.komut]]
            for (var i = 0; i < adaylar.length; i++) if (adaylar[i][1]) l.push(adaylar[i])
            return l
        }
        function goster(pid) { v = Gorev.ozellikler(pid); if (v.pid) open() }
        modal: true; dim: true
        width: Math.min(520, p.width - 80); padding: 22
        x: (parent.width - width) / 2; y: 40
        closePolicy: C.Popup.CloseOnEscape | C.Popup.CloseOnPressOutside
        C.Overlay.modal: Rectangle { color: "#40000000" }
        enter: Transition { NumberAnimation { property: "y"; from: 20; to: 40; duration: 160; easing.type: Easing.OutCubic }
                            NumberAnimation { property: "opacity"; from: 0; to: 1; duration: 140 } }
        background: Rectangle { radius: 12; color: Tema.koyu ? "#2C2C2E" : "#FFFFFF"; border.color: Tema.cizgi }
        contentItem: Column {
            spacing: 14
            Row {
                spacing: 12
                Rozet { boyut: 36; simge: ozellik.v.simge || ""; ad: ozellik.v.ad || ""; anahtar: ozellik.v.uyg || ozellik.v.ad || ""
                        anchors.verticalCenter: parent.verticalCenter }
                Column {
                    anchors.verticalCenter: parent.verticalCenter
                    Text { text: ozellik.v.ad || ""; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 15; font.weight: Font.Bold }
                    Text { text: "PID " + (ozellik.v.pid || "") + " · " + (ozellik.v.kullanici || "") + " · CPU " + p.yuzde(ozellik.v.cpu || 0)
                           color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 12 }
                }
            }
            Rectangle { width: parent.width; height: 1; color: Tema.cizgi }
            Column {
                width: parent.width; spacing: 7
                Repeater {
                    model: ozellik.satirlar
                    delegate: Row {
                        required property var modelData
                        width: parent.width; spacing: 12
                        Text { width: 130; text: modelData[0]; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 12; horizontalAlignment: Text.AlignRight }
                        TextEdit {
                            width: parent.width - 142; text: modelData[1]; readOnly: true; selectByMouse: true
                            wrapMode: TextEdit.WrapAnywhere; color: Tema.metin; selectionColor: Tema.secim; selectedTextColor: "white"
                            font.family: modelData[0] === "Komut satırı" || modelData[0].indexOf("dizin") >= 0 || modelData[0].indexOf("dosya") >= 0 ? Tema.mono : Tema.yazi
                            font.pixelSize: 12
                        }
                    }
                }
            }
            Row {
                anchors.right: parent.right; spacing: 8
                Dugme { yazi: "Dosya Konumunu Aç"; etkin: !!ozellik.v.exe; onTiklandi: { ozellik.close(); p.konumAc(ozellik.v.pid) } }
                Dugme { yazi: "Tamam"; birincil: true; onTiklandi: ozellik.close() }
            }
        }
    }

    AcilirMenu { id: menu; genislik: 230 }
    Iletisim { id: iletisim }
}
