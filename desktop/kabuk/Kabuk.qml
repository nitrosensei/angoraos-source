import QtQuick
import QtQuick.Window
import Angora

// Angora Kabuk: masaüstü, menü çubuğu, Dock, açılır katman ve bildirimler ayrı layer-shell pencereleridir.
QtObject {
    id: kabuk

    // ── Ortak durum ───────────────────────────────────────────
    // panel: "", "logo", "uygulama", "pencere", "denetim", "merkez", "launchpad", "spotlight", "menu", "wifi", "ses",
    //        "bugun" (soldaki widget'lar), "galeri" (Widget'ları Düzenle), "widget-ayar"
    property string panel: ""
    property real panelX: 0
    property var menuOgeleri: []
    property point menuYeri: Qt.point(0, 0)
    property var bildirimler: []      // gösterilen bildirimler (anlık)
    property var gecmis: []           // Bildirim Merkezi geçmişi
    property bool menuDock: false
    property var menuHiza: null       // { ortaX, altY }: menü bu noktaya ortalanır, alt kenarı burada (Dock)

    readonly property var a: Sistem.ayarlar
    readonly property var d: Sistem.durum
    readonly property int ustYukseklik: 30
    property real panelAlt: 0          // açık sağ panelin (Denetim/Bildirim Merkezi) alt kenarı
    // Tablette (dokunmatik) Dock simgeleri parmak hedefi olarak en az 50 px (Apple: en az 44)
    // Dock boyutu ekranın yüksekliğiyle sınırlı (en kısa ekrana göre, mantıksal piksel): 1440 → 75, 1080 → 56,
    // 900 → 47, 768 → 40. Küçük ve ölçekli ekranlarda (1366×768, %125'lik 1080p dizüstü) Dock pencerelere ayrılan
    // alanı daraltmasın (forum #49). Büyük ekranlarda kullanıcının seçtiği boyut olduğu gibi kalır.
    readonly property int enKisaEkran: {
        var l = ekranlar, h = 0
        for (var i = 0; i < l.length; i++) if (l[i].height > 0 && (h === 0 || l[i].height < h)) h = l[i].height
        return h
    }
    readonly property int dockTavan: enKisaEkran > 0 ? Math.max(36, Math.round(enKisaEkran * 0.052)) : 80
    readonly property int dockBoyut: Math.max(Math.min(a.dock_boyut || 54, dockTavan),
                                              typeof KabukCikis !== "undefined" && KabukCikis !== null ? 50 : 0)
    readonly property bool dockGizle: a.dock_gizle === true
    readonly property string dockKonum: a.dock_konum || "alt"
    // Tablette Masaüstü Modu: Dock, tablet ana ekranının Dock'u ile aynı (ikisinde de aynı uygulamalar)
    readonly property string dockAnahtar: typeof KabukCikis !== "undefined" && KabukCikis !== null ? "mobil_dock" : "dock"
    readonly property var dockListe: dockAnahtar === "mobil_dock"
        ? (a.mobil_dock || ["angora-dosyalar", "angora-mesajlar", "angora-notlar", "angora-takvim", "angora-muzik", "angora-ayarlar"])
        : (a.dock || [])

    // Açılan katman (menü, Denetim Merkezi…) klavye odağını alır ve KWin'e göre hiçbir pencere etkin kalmaz. Menü
    // çubuğu o sırada da öndeki uygulamayı bilir: katman açıkken ve kapandıktan hemen sonra son etkin pencere geçerlidir
    // (yoksa Dosya / Düzen menüleri açılır açılmaz boşalıyor, Pencere menüsü pasif kalıyordu — forum #60).
    readonly property var odaktakiPencere: {
        var l = Sistem.pencereler
        for (var i = 0; i < l.length; i++) if (l[i].etkin) return l[i]
        return null
    }
    property string _sonEtkin: ""
    property bool _katmanOdakta: false
    readonly property var etkinPencere: {
        if (odaktakiPencere) return odaktakiPencere
        if (!_katmanOdakta || !_sonEtkin) return null
        var l = Sistem.pencereler
        for (var i = 0; i < l.length; i++) if (l[i].id === _sonEtkin && !l[i].kucuk) return l[i]
        return null
    }
    onOdaktakiPencereChanged: {
        if (odaktakiPencere) _sonEtkin = odaktakiPencere.id
        else if (!_katmanOdakta) _sonEtkin = ""
        if (odaktakiPencere && _odakBekleyen && panel === "") _odakCalistir()
    }
    onPanelChanged: {
        if (panel !== "") { _odakBirak.stop(); _katmanOdakta = true }
        else _odakBirak.restart()
    }
    property Timer _odakBirak: Timer {
        interval: 400
        onTriggered: { kabuk._katmanOdakta = false; if (!kabuk.odaktakiPencere) kabuk._sonEtkin = ""; kabuk._odakCalistir() }
    }
    // Uygulama menüsündeki iş, odak uygulamaya dönünce yapılır: Wayland'da panoya yalnız odaktaki pencere yazabilir (Kopyala)
    property var _odakBekleyen: null
    function odakDonunce(f) { _odakCalistir(); _odakBekleyen = f; if (!_odakBirak.running) _odakBirak.restart() }
    function _odakCalistir() { var f = _odakBekleyen; _odakBekleyen = null; if (f) f() }
    readonly property string etkinId: etkinPencere ? Sistem.pencereUygulamasi(etkinPencere) : ""
    readonly property string etkinAd: {
        if (!etkinPencere) return "Masaüstü"     // menüsü masaüstü eylemlerini sunar (Yeni Dosyalar Penceresi, Masaüstünü Göster)
        var u = Sistem.uygulama(etkinId)
        if (u && u.ad) return u.ad
        // Uygulama kimliği bildirmeyen pencere ("python3", "java"…): yorumlayıcı adı yerine pencere başlığı
        var s = String(etkinPencere.sinif || "")
        if (!s || /^(python[0-9.]*|java|mono|node|electron|wine|bwrap|angora-.*)$/i.test(s)) return etkinPencere.ad || s || "Uygulama"
        return s
    }

    // ek: paneli açan ekranın adı (menü çubuğu, Dock, masaüstü); verilmezse etkin ekran
    function ac(p, x, ek) { katmanEkrani(ek); panelX = x === undefined ? panelX : x; panel = (panel === p ? "" : p) }
    function kapat() { panel = ""; menuDock = false }
    // Menü çubuğunun soldaki menüleri (logo, uygulama, Dosya / Düzen…, Pencere)
    function cubukMenusuMu(p) { return ["logo", "uygulama", "pencere"].indexOf(p) >= 0 || String(p).indexOf("amenu:") === 0 }
    function menuGoster(x, y, ogeler, ek, hiza) { katmanEkrani(ek); menuOgeleri = ogeler; menuHiza = hiza || null; menuYeri = Qt.point(x, y); panel = "menu" }

    // ── Ekranlar ──────────────────────────────────────────────
    // Her ekranda menü çubuğu, duvar kâğıdı ve masaüstü katmanı; Dock ana ekranda (ayar: dock_ekran "tum");
    // açılır katman, bildirimler ve göstergeler etkin ekranda (son tıklanan ya da etkin pencerenin ekranı).
    // Ekran takılıp çıkarılınca yalnız o ekranın pencereleri kurulur / kaldırılır (ListModel ekran adına göre eşitlenir).
    readonly property var ekranlar: Qt.application.screens
    readonly property var ekranAdlari: { var l = []; for (var i = 0; i < ekranlar.length; i++) l.push(ekranlar[i].name); return l }
    // Ana ekran: kullanıcının seçtiği (Ayarlar → Ekranlar), yoksa sistemin ana ekranı, o da yoksa ilk ekran
    readonly property string anaEkran: {
        var l = ekranAdlari
        if (a.ana_ekran && l.indexOf(a.ana_ekran) >= 0) return a.ana_ekran
        if (d.anaEkran && l.indexOf(d.anaEkran) >= 0) return d.anaEkran
        return l.length ? l[0] : ""
    }
    property string etkinEkran: ""
    readonly property string etkinEkranAd: ekranAdlari.indexOf(etkinEkran) >= 0 ? etkinEkran : anaEkran
    property string panelEkrani: ""          // açılır katmanın bulunduğu ekran
    function ekran(ad) {
        var l = ekranlar
        for (var i = 0; i < l.length; i++) if (l[i].name === ad) return l[i]
        return l.length ? l[0] : null
    }
    function ekranSec(ad) { if (ad) etkinEkran = ad }
    // Her ekranın kendi duvar kâğıdı (duvar_ekran: { ekran adı: yol }); seçilmemişse genel duvar kâğıdı
    function duvar(ad) { var m = a.duvar_ekran || {}; return (ad && m[ad]) || a.duvar || "" }
    // Katman bir layer-shell yüzeyidir; ekranı ancak gizliyken değişir: başka ekranda açılacaksa önce kapanır.
    function katmanEkrani(ek) {
        var h = ek || etkinEkranAd
        if (ek) etkinEkran = ek
        if (panel !== "" && h !== panelEkrani) { panel = ""; menuDock = false }
        if (panel === "") panelEkrani = h
    }
    onEtkinPencereChanged: if (etkinPencere && etkinPencere.etkin && etkinPencere.ekran) etkinEkran = etkinPencere.ekran

    property ListModel ekranModel: ListModel { }     // { ad } — her ekranda menü çubuğu + masaüstü
    property ListModel dockModel: ListModel { }      // { ad } — Dock'un gösterildiği ekranlar
    function _esitle(m, adlar) {
        for (var i = m.count - 1; i >= 0; i--) if (adlar.indexOf(m.get(i).ad) < 0) m.remove(i)
        for (var j = 0; j < adlar.length; j++) {
            var var_ = false
            for (var q = 0; q < m.count; q++) if (m.get(q).ad === adlar[j]) { var_ = true; break }
            if (!var_) m.append({ ad: adlar[j] })
        }
    }
    function ekranlariEsitle() {
        var adlar = ekranAdlari
        _esitle(ekranModel, adlar)
        _esitle(dockModel, a.dock_ekran === "tum" ? adlar : (anaEkran ? [anaEkran] : []))
        // Açık panelin ekranı çıkarıldıysa panel kapanır
        if (panel !== "" && adlar.indexOf(panelEkrani) < 0) kapat()
        if (panel === "yansit" && adlar.length < 2) kapat()      // ikinci ekran çıkarıldı: yansıtma paneli anlamsız
    }
    onEkranAdlariChanged: Qt.callLater(ekranlariEsitle)
    onAnaEkranChanged: Qt.callLater(ekranlariEsitle)
    readonly property string dockEkranAyari: a.dock_ekran || "ana"
    onDockEkranAyariChanged: Qt.callLater(ekranlariEsitle)
    Component.onCompleted: ekranlariEsitle()

    // ── Widget'lar (WidgetDuzeni: yerleşim ve örnek ayarları) ───
    property var wd: WidgetDuzeni { anaEkran: kabuk.anaEkran; bagliEkranlar: kabuk.ekranAdlari; hedefEkran: kabuk.panelEkrani || kabuk.anaEkran }
    property string galeriHedef: "merkez"   // galeride seçili yer: merkez | bugun | masaustu
    property var wdAyar: ({ hedef: "", k: "" })
    property string wdAyarDonus: ""          // ayar sayfası kapanınca dönülecek panel
    property var yerelMenu: null             // Katman'daki menü (panel içi sağ tık panel kapatmasın)
    function galeriAc(h, ek) { katmanEkrani(ek); galeriHedef = h || "merkez"; panel = "galeri" }
    function widgetAyarAc(h, k, ek) { if (panel !== "galeri") katmanEkrani(ek); wdAyarDonus = panel === "galeri" ? "galeri" : ""; wdAyar = { hedef: h, k: k }; panel = "widget-ayar" }
    function widgetAyarKapat() { panel = wdAyarDonus; wdAyarDonus = "" }
    function widgetMenu(x, y, ogeler, h, ek) {
        if (h !== "masaustu" && yerelMenu && panel !== "") yerelMenu.goster(x, y, ogeler)
        else menuGoster(x, y, ogeler, ek)
    }
    // Dock: Unity "urgent" isteği gelince ilgili simge sıçrar
    signal dikkatIstendi(string kimlik)

    // ── Odak (Rahatsız Etme): süreli açma ("1 saatliğine", "yarın sabaha kadar"); süre dolunca kendiliğinden kapanır ──
    function odakAyarla(acik, bitis) {
        Sistem.ayarla("rahatsiz_bitis", acik && bitis > 0 ? bitis : 0)
        Sistem.ayarla("rahatsiz_etme", acik)
    }
    property Timer _odakSaati: Timer {
        interval: 30000; repeat: true; triggeredOnStart: true
        running: kabuk.a.rahatsiz_etme === true && (kabuk.a.rahatsiz_bitis || 0) > 0
        onTriggered: if (Date.now() >= kabuk.a.rahatsiz_bitis) kabuk.odakAyarla(false, 0)
    }

    // ── Yeşil düğme döşeme menüsü: [pencere kimliği, x, y, tam ekran mı, ekran] (ekran içi mantıksal konum) ──
    function doseMenu(p) {
        var id = p[0], x = parseInt(p[1]) || 0, y = parseInt(p[2]) || 0, tam = p[3] === "1"
        menuGoster(x + 46, y + 26, [
            { yazi: tam ? "Tam Ekrandan Çık" : "Tam Ekran Yap", kisayol: "Ctrl+Meta+F", eylem: function () { Sistem.pencereIslem(id, "tamekran") } },
            { ayrac: true },
            { yazi: "Pencereyi Ekranın Soluna Yasla", eylem: function () { Sistem.pencereIslem(id, "sola") } },
            { yazi: "Pencereyi Ekranın Sağına Yasla", eylem: function () { Sistem.pencereIslem(id, "saga") } },
            { yazi: "Ekranı Doldur / Eski Boyut", eylem: function () { Sistem.pencereIslem(id, "buyut") } }
        ], p[4] || "")
    }

    // Bildirim: { id, nid (diğer uygulamalarda), uygulama, baslik, govde, simge, eylemler[{anahtar, ad}], sure (ms; 0 kalıcı) }
    function bildir(baslik, govde, simge, ek) {
        var b = { baslik: baslik, govde: govde, simge: simge || "", zaman: Date.now(), id: Math.random(),
                  nid: "", uygulama: "", eylemler: [], sure: -1 }
        if (ek) for (var k in ek) b[k] = ek[k]
        if (!b.baslik && !b.govde) return
        gecmisEkle(b)
        // Yanıt bekleyen kalıcı bildirim (eşleme onayı, gelen arama…) Rahatsız Etme'de de gösterilir: kapatılırsa
        // uygulama bunu "reddedildi" sayar (NitroDrop eşlemesi kendiliğinden düşerdi)
        var soruyor = b.sure === 0 && (b.eylemler || []).some(function (e) { return e.ad && e.anahtar !== "default" })
        if (a.rahatsiz_etme && !soruyor) { if (b.nid) Sistem.bildirimKapandi(b.nid, 1); return }
        // Erişilebilirlik → Bildirimde Dock simgesi zıplasın (işitme engelliler için sesin görsel karşılığı)
        if (a.bildirim_ziplat === true && b.uygulama) { var bu = bildirimUygulamasi(b.uygulama); if (bu) kabuk.dikkatIstendi(bu) }
        // Sesli Anlatım açıksa bildirim sesli okunur (önizleme kapalıysa yalnız uygulama adı)
        if (a.sesli_anlatim === true && typeof Erisim !== "undefined" && !(b.nid && bildirimler.some(function (x) { return x.nid === b.nid })))
            Erisim.soyle("Bildirim. " + (b.uygulama ? b.uygulama + ". " : "") + (a.bildirim_onizleme !== "asla" ? (b.baslik || "") + ". " + (b.govde || "") : ""))
        // Güncellenen bildirim (aynı nid) yeniden ses çıkarmaz; Mesajlar kendi sesini çalar
        // Ekran resmi: macOS gibi sağ altta yüzen küçük resim (tıklayınca düzenle, sürükleyince dosya); kart çıkmaz
        if (b.uygulama === "Ekran Alıntısı" && /\.png$/i.test(b.simge || "") && b.nid && b.simge.indexOf("/angora-ekran-kayit") < 0
                && a.ekran_kucuk_resim !== false) {
            kucukResim = b
            return
        }
        if (!(b.nid && bildirimler.some(function (x) { return x.nid === b.nid })) && !b.sessiz)
            Sistem.sesCal(b.uygulama === "Mesajlar" ? "mesaj" : b.uygulama === "NitroDrop" && /alındı|paylaştı/.test(b.baslik || "") ? "dosya-geldi" : "bildirim")
        // Aynı uygulama bildirimi güncelliyorsa (replaces_id) kart yerinde değişir
        var yeni = bildirimler.filter(function (x) { return !(b.nid && x.nid === b.nid) })
        if (yeni.length !== bildirimler.length) b.id = bildirimler.filter(function (x) { return x.nid === b.nid })[0].id
        // Yer açmak için en eski kart düşer; yanıt bekleyen kalıcı kartlar düşürülmez (yoksa onay kendiliğinden reddedilir)
        var bekleyen = function (x) { return x.sure === 0 && (x.eylemler || []).some(function (e) { return e.ad && e.anahtar !== "default" }) }
        yeni = yeni.filter(bekleyen).concat(yeni.filter(function (x) { return !bekleyen(x) }))
        var tasan = yeni.slice(4)
        tasan.forEach(function (x) { if (x.nid) Sistem.bildirimKapandi(x.nid, 1) })
        bildirimler = [b].concat(yeni).slice(0, 5)
    }
    property var kucukResim: null      // { nid, simge (png yolu), eylemler } — EkranKucukResim penceresi
    function gecmisEkle(b) {
        // Aynı bildirim güncellendiyse (aynı nid) geçmişte yeni satır açılmaz
        var eski = b.nid ? gecmis.filter(function (x) { return x.nid !== b.nid }) : gecmis
        gecmis = [{ baslik: b.baslik, govde: b.govde, simge: b.simge || "", uygulama: b.uygulama || "", nid: b.nid || "",
                    zaman: Date.now(), gid: Math.random() }].concat(eski).slice(0, 80)
    }
    function gecmisSil(gid) { gecmis = gecmis.filter(function (x) { return x.gid !== gid }) }
    function gecmisGrupSil(k) { gecmis = gecmis.filter(function (x) { return (x.uygulama || x.baslik) !== k }) }
    // Bildirimi gönderen uygulamanın .desktop kimliği (ada göre); bulunamazsa ""
    function bildirimUygulamasi(ad) {
        if (!ad) return ""
        var l = Sistem.uygulamalar, k = ad.toLocaleLowerCase("tr")
        for (var i = 0; i < l.length; i++) if (l[i].ad.toLocaleLowerCase("tr") === k || l[i].id.toLowerCase() === k) return l[i].id
        return ""
    }
    // Göreli zaman: "şimdi", "5 dk önce", "2 sa önce", "dün", "12 Kas"
    property real saatSayaci: Date.now()
    property Timer _saatSayaci: Timer { interval: 30000; running: true; repeat: true; onTriggered: kabuk.saatSayaci = Date.now() }
    function goreliZaman(t) {
        var s = Math.floor((saatSayaci - t) / 1000)
        if (s < 60) return "şimdi"
        if (s < 3600) return Math.floor(s / 60) + " dk önce"
        var d = new Date(t), b = new Date(saatSayaci)
        if (d.toDateString() === b.toDateString()) return Math.floor(s / 3600) + " sa önce"
        var dun = new Date(saatSayaci - 86400000)
        if (d.toDateString() === dun.toDateString()) return "dün"
        return d.toLocaleDateString(Qt.locale("tr_TR"), "d MMM")
    }
    // neden: 1 süre doldu, 2 kullanıcı kapattı, 0 yalnızca ekrandan kaldır (servis zaten biliyor)
    function bildirimKaldir(id, neden) {
        var b = bildirimler.filter(function (x) { return x.id === id })[0]
        bildirimler = bildirimler.filter(function (x) { return x.id !== id })
        if (b && b.nid && neden) Sistem.bildirimKapandi(b.nid, neden)
    }
    function bildirimEylem(id, anahtar) {
        var b = bildirimler.filter(function (x) { return x.id === id })[0]
        bildirimler = bildirimler.filter(function (x) { return x.id !== id })
        if (b && b.nid) Sistem.bildirimEylem(b.nid, anahtar)
    }

    property Connections _sistem: Connections {
        target: Sistem
        function onIstek(ne) {
            var en = kabuk.ekran(kabuk.etkinEkranAd) ? kabuk.ekran(kabuk.etkinEkranAd).width : 1280
            if (ne.indexOf("ekran:") === 0) kabuk.ekranSec(ne.slice(6))     // KWin: kısayolun basıldığı ekran
            else if (ne === "launchpad" || ne === "spotlight") kabuk.ac(ne)
            else if (ne === "denetim") kabuk.ac("denetim", en - 330)
            else if (ne === "merkez") kabuk.ac("merkez", en - 340)
            else if (ne === "merkez-ac") { if (kabuk.panel !== "merkez") kabuk.ac("merkez", en - 340) }
            else if (ne === "merkez-kapat") { if (kabuk.panel === "merkez") kabuk.kapat() }
            else if (ne === "bugun") kabuk.ac("bugun")
            else if (ne === "bugun-ac") { if (kabuk.panel !== "bugun") kabuk.ac("bugun") }
            else if (ne === "bugun-kapat") { if (kabuk.panel === "bugun") kabuk.kapat() }
            else if (ne === "widget-galeri") kabuk.galeriAc("merkez")
            else if (ne.indexOf("panel:") === 0) kabuk.ac(ne.slice(6), en - 340)
            else if (ne === "kilit") Sistem.calistir(["angora-kilit"])
            else if (ne === "dikte") Sistem.dikte()
            else if (ne === "ekrangoruntusu") Sistem.ekranResmi("tam")
            else if (ne === "emoji") Sistem.calistir(["angora-emoji"])
            else if (ne === "kalem") Sistem.calistir(["angora-kalem", "--degistir"])
            else if (ne === "ekranbolge") Sistem.ekranResmi("bolge")
            else if (ne === "ekranpencere") Sistem.ekranResmi("pencere")
            else if (ne === "ekranvideo") Sistem.ekranResmi("video")
            else if (ne.indexOf("tus:") === 0) Sistem.tus(ne.slice(4))
            // Üreticinin performans tuşu (KWin betiği) ve Performans uygulamasının mod göstergesi (kart:ad:sıra:toplam)
            else if (ne.indexOf("performans-tus:") === 0) Sistem.performansTus(ne.slice(15))
            else if (ne.indexOf("performans-gosterge:") === 0) {
                var pg = ne.slice(20).split(":")
                if (pg.length === 4) sesGosterge.performans(pg[0], pg[1], Number(pg[2]), Number(pg[3]))
            }
            // macOS kısayolları (KWin betiği): Meta+Q / Meta+H etkin pencerenin uygulamasına uygulanır
            else if (ne.indexOf("cik:") === 0) { var u1 = Sistem.pencereUygulamaKimligi(ne.slice(4)); if (u1) Sistem.uygulamaKapat(u1) }
            else if (ne.indexOf("gizle:") === 0) { var u2 = Sistem.pencereUygulamaKimligi(ne.slice(6)); if (u2) Sistem.uygulamaGizle(u2) }
            else if (ne === "zorla") kabuk.ac("zorla")
            else if (ne === "ayarlar") Sistem.ayarlariAc("")
            else if (ne === "odak") kabuk.odakAyarla(!kabuk.a.rahatsiz_etme, 0)
            else if (ne === "dose-menu") Sistem.doseMenuIste()
            else if (ne.indexOf("dose-menu:") === 0) kabuk.doseMenu(ne.slice(10).split(":"))
            else if (ne.indexOf("dikkat:") === 0) kabuk.dikkatIstendi(ne.slice(7))
            // Erişilebilirlik (angora/sesler.py, bin/angora-erisim): görsel uyarı, Canlı Altyazı, gösterge, hızlı menü
            else if (ne.indexOf("flas-dongu:") === 0) kabuk.erisim.flasDongu(ne.slice(11) === "ac")
            else if (ne.indexOf("flas:") === 0) kabuk.erisim.flas()
            else if (ne.indexOf("altyazi:") === 0) kabuk.erisim.altyazi(ne.slice(8))
            else if (ne === "altyazi-kapat") kabuk.erisim.altyaziKapat()
            else if (ne.indexOf("erisim-durum:") === 0) { var ed = ne.split(":"); kabuk.erisim.durum(ed[1], ed[2] === "1") }
            else if (ne === "erisim-menu") { kabuk.kapat(); kabuk.erisim.menu() }
        }
        // Açık panelin donanımı çıkarıldıysa (USB Bluetooth/Wi‑Fi, ses kartı, pil, ikinci ekran) panel kapanır
        function onDurumDegisti() {
            var d = Sistem.durum, p = kabuk.panel
            if ((p === "bt" && d.btVar !== true)
                || (p === "wifi" && d.wifiVar !== true && d.ethernetVar !== true && d.agBagli !== true)
                || (p === "ses" && d.sesVar === false)
                || (p === "pil" && !(d.pil >= 0) && !(d.cihazlar || []).length)
                || (p === "nitro" && d.wifiVar !== true && d.ethernetVar !== true && d.agBagli !== true)) kabuk.kapat()
        }
        function onGosterge(tur, duzey, kapali) { sesGosterge.goster(tur, duzey, kapali) }
        function onBildirim(b, g, s) { kabuk.bildir(b, g, s) }
        function onDisBildirim(m) {
            kabuk.bildir(m.baslik, m.govde, m.simge || m.uygulama,
                         { nid: m.nid, uygulama: m.uygulama, eylemler: m.eylemler || [], sure: m.sure, sessiz: m.sessiz === true })
        }
        function onDisBildirimKapat(nid) {
            kabuk.bildirimler = kabuk.bildirimler.filter(function (x) { return x.nid !== nid })
            if (kabuk.kucukResim && kabuk.kucukResim.nid === nid) kabuk.kucukResim = null
        }
        function onIslemBitti(tur, basari, ileti) {
            if (tur === "wifi") kabuk.bildir(basari ? "Wi‑Fi bağlandı" : "Wi‑Fi bağlanamadı", ileti, "network-wireless")
            else if (tur === "bt" && !basari) kabuk.bildir("Bluetooth", ileti, "bluetooth")
        }
        // Dock / Cmd+Q "Çık": uygulama 8 sn içinde kapanmadı ve yanıt vermiyor
        function onCikisYanitYok(k) {
            var u = Sistem.uygulama(k), pen = Sistem.uygulamaPencereleri(k)
            var ad = u && u.ad ? u.ad : (pen.length && pen[0].ad ? pen[0].ad.replace(/ \((Not Responding|Yanıt Vermiyor)\)$/, "") : k)
            kabuk.katmanEkrani()
            kabuk.katman.sor("“" + ad + "” yanıt vermiyor", "Çıkmaya zorlarsanız kaydedilmemiş değişiklikler kaybolur.",
                             "Çıkmaya Zorla", function () { Sistem.uygulamaZorlaKapat(k) }, { tehlike: true })
        }
    }

    // ── Pencereler ────────────────────────────────────────────
    // Ekran başına: masaüstü (duvar kâğıdı, simgeler yalnız ana ekranda, ekranın kendi widget'ları) ve menü çubuğu
    property var masaustuler: Instantiator {
        model: kabuk.ekranModel
        delegate: Masaustu { ekranAd: model.ad }
    }
    property var ustCubuklar: Instantiator {
        model: kabuk.ekranModel
        delegate: UstCubuk { ekranAd: model.ad }
    }
    property var docklar: Instantiator {
        model: kabuk.dockModel
        delegate: Dock { ekranAd: model.ad }
    }
    property var katman: Katman { }
    property var bildirimPenceresi: Bildirimler { }
    property var sesGosterge: SesGosterge { }
    property var ekranKucukResim: EkranKucukResim { }
    property var konumIzni: KonumIzni { }          // Konum Servisleri izin penceresi (konum_arka.py)
    property var btEsleme: BtEsleme { }            // Bluetooth eşleştirme kodu kartı (bt_arka.py ajanı)
    property var erisim: ErisimKatmani { }

    // ── Tablette Masaüstü Modu (AngoraOS Mobile, phoc) ────────
    // Donanım tuşları burada da çalışır (mobil_arka.py): güç kısa → tablet moduna dönülür, ekran kapanır ve kilitlenir
    // (masaüstü kabuğunda kilit ekranı yok; kilit her zaman tablet kabuğundadır). Güç uzun → Angora menüsü
    // (Yeniden Başlat / Kapat). Ses tuşları → ses göstergesi. Güç + ses → ekran görüntüsü.
    readonly property bool tablette: typeof KabukCikis !== "undefined" && KabukCikis !== null
    function tabletModunaDon(kilitle) { if (tablette) KabukCikis.masaustuKipi(false, kilitle === true) }
    property Connections _mobilTuslar: Connections {
        target: typeof Mobil !== "undefined" ? Mobil : null
        ignoreUnknownSignals: true
        function onTus(ad) {
            if (ad === "guc") kabuk.tabletModunaDon(true)
            else if (ad === "guc-uzun") kabuk.ac("logo", 8)
            else if (ad === "ekran-resmi") Mobil.ekranResmiAl(0)
            else if (ad === "ses+" || ad === "ses-") Mobil.sesAdim(ad === "ses+" ? 1 : -1)
        }
        function onSesGostergesi(duzey, sessiz) { kabuk.sesGosterge.goster("ses", duzey, sessiz) }
        function onEkranResmiAlindi(yol) {
            if (yol) { Sistem.sesCal("ekran-resmi"); kabuk.bildir("Ekran görüntüsü kaydedildi", yol.split("/").pop(), "camera-photo", { uygulama: "Ekran Görüntüsü" }) }
        }
    }
}
