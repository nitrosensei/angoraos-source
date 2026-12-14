import QtQuick
import QtQuick.Window
import Angora
import ".."

// AngoraOS Mobile kabuğu (ANGORA_MOBIL=1, phoc): iOS/iPadOS etkileşim modeli, AngoraOS görünümü.
// Her parça ayrı bir layer-shell yüzeyidir:
//   arka plan  : DuvarKatmani (duvar kâğıdı; uygulamalar açıkken çubukların arkasında da görünür)
//   üst katman : DurumCubugu (saat, pil, ağ; aşağı çekince merkezler), AnaEkran (simge ızgarası, dock, widget'lar),
//                EvCubugu (alt kenar: ana ekrana dön, uygulama değiştirici)
//   en üst     : Cekmece (Bildirim / Kontrol Merkezi), Degistirici (açık uygulamalar), KilitEkrani, bildirim balonları
// Telefon ve tablette aynı kod çalışır: düzen, ekranın mantıksal genişliğine ve yönüne göre kurulur.
QtObject {
    id: kabuk

    readonly property var a: Sistem.ayarlar
    readonly property var d: Sistem.durum
    readonly property var ekranNesnesi: Qt.application.screens.length ? Qt.application.screens[0] : null
    readonly property real ekranEn: ekranNesnesi ? ekranNesnesi.width : 960
    readonly property real ekranBoy: ekranNesnesi ? ekranNesnesi.height : 600
    readonly property bool yatay: ekranEn > ekranBoy
    readonly property bool genis: Math.min(ekranEn, ekranBoy) >= 560      // tablet düzeni
    readonly property int ustYukseklik: genis ? 26 : 30
    // Alt şerit: hareketle gezintide ince ev çizgisi; düğmeli gezintide (Ayarlar > Gezinti) düğmelere yer
    readonly property int altYukseklik: a.gezinti === "uc" || a.gezinti === "iki" ? (genis ? 44 : 48) : 20

    // ── Masaüstü bileşenlerinin beklediği adlar (Bildirimler, SesGosterge, widget'lar, erişilebilirlik) ──
    property string panel: cekmece                    // "merkez" iken bildirim balonu çıkmaz
    property real panelAlt: 0
    readonly property string etkinEkranAd: ekranNesnesi ? ekranNesnesi.name : ""
    function ekran(ad) { return ekranNesnesi }
    readonly property bool dockGizle: true
    readonly property int dockBoyut: 0
    function kapat() { cekmeceKapat() }
    function galeriAc() { }                           // widget düzenleme masaüstünde; dokunmatikte menü açılmaz
    function widgetAyarAc() { }
    function widgetMenu() { }
    property var wd: WidgetDuzeni { anaEkran: kabuk.etkinEkranAd; bagliEkranlar: [kabuk.etkinEkranAd]; hedefEkran: kabuk.etkinEkranAd }

    // ── Kabuk durumu ─────────────────────────────────────────
    property bool kilitli: !Mobil.acikBasla          // açılışta kilit ekranı (Masaüstü Modundan dönüşte açık)
    property bool evde: true                          // ana ekran görünür (uygulamalar arkada çalışmaya devam eder)
    property string cekmece: ""                       // "", "merkez" (Bildirim Merkezi), "denetim" (Kontrol Merkezi)
    property string cekmeceSurukle: ""                // parmakla çekilirken hangisi
    property real cekmeceIlerleme: 0                  // 0..1 (parmağı izler)
    property real cekmeceHiz: 0                       // bırakıştaki hız (ilerleme/sn): panel yayı bu hızla sürer
    property bool degistirici: false                  // uygulama değiştirici açık
    property real evSurukle: 0                        // alt kenardan yukarı sürükleme (piksel); 0 = yok
    property bool evSurukleniyor: false
    property real evYatay: 0                          // sürüklerken parmağın yatay kayması (kart yana da izler)
    property string aciliyor: ""                      // açılmakta olan uygulama (pencere gelene dek ana ekranda animasyon)
    property bool duzenleme: false                    // ana ekran düzenleme kipi (simgeler titrer, sürüklenir)
    property real aramaIlerleme: 0                    // Spotlight: ana ekranda aşağı çekerken 0..1 (parmağı izler)
    property bool arama: false                        // Spotlight açık
    // Spotlight: parmak bıraktığı yerden yumuşakça tam açılır (birden sıçramaz)
    function aramaAc() { duzenleme = false; arama = true; _aramaAcilis.from = aramaIlerleme; _aramaAcilis.restart() }
    function aramaKapat() { _aramaAcilis.stop(); arama = false; aramaIlerleme = 0 }
    property var _aramaAcilis: NumberAnimation { target: kabuk; property: "aramaIlerleme"; to: 1; duration: Hareket.sure(300)
                                                 easing.type: Easing.BezierSpline; easing.bezierCurve: Hareket.cikis }
    // Dokunsal geri bildirim (titreşim motoru; yoksa ya da izin yoksa sessizce geçer)
    function titret(ms) { if (typeof Mobil !== "undefined" && Mobil.titret) Mobil.titret(ms || 12) }
    onEvdeChanged: if (!evde) { duzenleme = false; aramaKapat() }
    onKilitliChanged: {
        if (kilitli) { duzenleme = false; aramaKapat() }
        else if (_oneriTur && Mobil.hariciler.indexOf(_oneriTur) >= 0) masaustuOner(_oneriTur)
        if (!kilitli && _usbBekliyor && Mobil.usb.kablo === "bilgisayar") usbSor()
    }
    property rect aciliyorYer: Qt.rect(0, 0, 0, 0)

    // ── Ekran klavyesi (Mobil.klavye, klavye_arka.py) ──
    // Uygulama ekrandan kalkınca (ana ekran, değiştirici, Bildirim/Kontrol Merkezi, kilit) klavye iner: uygulama
    // klavye odağını bırakmadığı için squeekboard kendiliğinden kapanmıyordu. Aynı uygulamaya dönülünce yeniden açılır.
    readonly property bool klavyeYeri: uygulamada && !degistirici && cekmece === ""
    property string _klavyePencere: ""
    onKlavyeYeriChanged: {
        var k = Mobil.klavye
        if (!k) return
        if (!klavyeYeri) { if (k.acik) { _klavyePencere = onPencere ? onPencere.id : ""; k.goster(false) } }
        else if (_klavyePencere && onPencere && onPencere.id === _klavyePencere) k.goster(true)
        if (klavyeYeri) _klavyePencere = ""
    }
    onOnPencereChanged: if (klavyeYeri) _klavyePencere = ""

    readonly property var pencereler: Mobil.pencereler
    // Öndeki uygulama: phoc'ta en son etkinleşen pencere
    readonly property var onPencere: pencereler.length ? pencereler[0] : null
    readonly property bool uygulamada: !evde && onPencere !== null && !kilitli
    readonly property string duvar: {
        var y = a.duvar || ""
        return y ? (y.indexOf("file:") === 0 ? y : "file://" + y) : "file:///usr/share/backgrounds/angora/kapadokya.jpg"
    }

    // Pencerenin uygulaması (.desktop kimliği): app_id doğrudan eşleşir ya da StartupWMClass üzerinden
    function pencereUygulamasi(p) {
        if (!p) return null
        var l = Sistem.uygulamalar, k = (p.uygulama || "").toLowerCase()
        for (var i = 0; i < l.length; i++) if (l[i].id.toLowerCase() === k) return l[i]
        for (var j = 0; j < l.length; j++) if ((l[j].wmclass || "").toLowerCase() === k) return l[j]
        var u = Sistem.uygulama(p.uygulama || "")
        return u && u.id ? u : null
    }
    function uygulamaPenceresi(id) {
        for (var i = 0; i < pencereler.length; i++) {
            var u = pencereUygulamasi(pencereler[i])
            if ((u && u.id === id) || pencereler[i].uygulama === id) return pencereler[i]
        }
        return null
    }

    // Ana ekrandan uygulama açma: açıksa öne gelir; değilse başlatılır ve penceresi gelene dek simge büyür
    // Açık uygulamaya ana ekrandan dönüş: AnaEkran.qml simgenin yerinden büyüyen kartı pencere öne gelirken
    // üstünde oynatıp söndürür (yeni açılış "aciliyor" ile aynı kartı kullanır; iOS'taki gibi her açılış aynı hareket)
    signal uygulamaAciliyor(string id, rect yer, bool acikti)
    function uygulamaAc(id, yer) {
        var p = uygulamaPenceresi(id)
        cekmece = ""; degistirici = false
        if (p) {
            if (yer && evde) uygulamaAciliyor(id, yer, true)
            Mobil.etkinlestir(p.id); evde = false; return
        }
        aciliyorYer = yer || Qt.rect(ekranEn / 2 - 30, ekranBoy / 2 - 30, 60, 60)
        aciliyor = id
        _acilisSuresi.restart()
        if (!Sistem.baslat(id)) aciliyor = ""
    }
    property Timer _acilisSuresi: Timer { interval: 12000; onTriggered: kabuk.aciliyor = "" }   // açılamadı: ana ekranda kal
    function pencereAc(p) { cekmece = ""; degistirici = false; Mobil.etkinlestir(p.id); evde = false }
    function eveDon() { cekmece = ""; degistirici = false; aciliyor = ""; aramaKapat(); evde = true }
    function degistiriciAc() { cekmece = ""; degistirici = true }
    function cekmeceAc(t) { degistirici = false; cekmece = t; cekmeceIlerleme = 1 }
    function cekmeceKapat() { cekmece = ""; cekmeceSurukle = ""; cekmeceIlerleme = 0 }
    function kilitle() { cekmeceKapat(); degistirici = false; kilitli = true }

    // Yeni pencere açıldı (ana ekrandan, bildirimden ya da başka bir uygulamadan) → uygulama öne gelir;
    // son pencere kapanınca ana ekrana dönülür.
    property var _oncekiKimlikler: []
    onPencerelerChanged: {
        var yeni = pencereler.map(function (p) { return p.id })
        var gelen = yeni.filter(function (k) { return _oncekiKimlikler.indexOf(k) < 0 })
        var onDegisti = yeni.length && _oncekiKimlikler.length && yeni[0] !== _oncekiKimlikler[0]
        _oncekiKimlikler = yeni
        if (gelen.length || (onDegisti && pencereler[0].etkin && aciliyor !== "")) {
            if (!degistirici) evde = false
            aciliyor = ""
        }
        if (!yeni.length) { evde = true; degistirici = false }
    }

    // ── Odak (Rahatsız Etme) ─────────────────────────────────
    function odakAyarla(acik, bitis) {
        Sistem.ayarla("rahatsiz_bitis", acik && bitis > 0 ? bitis : 0)
        Sistem.ayarla("rahatsiz_etme", acik)
    }
    property Timer _odakSaati: Timer {
        interval: 30000; repeat: true; triggeredOnStart: true
        running: kabuk.a.rahatsiz_etme === true && (kabuk.a.rahatsiz_bitis || 0) > 0
        onTriggered: if (Date.now() >= kabuk.a.rahatsiz_bitis) kabuk.odakAyarla(false, 0)
    }

    // ── Bildirimler (masaüstü kabuğuyla aynı kurallar) ───────
    property var bildirimler: []
    property var gecmis: []
    function bildir(baslik, govde, simge, ek) {
        var b = { baslik: baslik, govde: govde, simge: simge || "", zaman: Date.now(), id: Math.random(),
                  nid: "", uygulama: "", eylemler: [], sure: -1 }
        if (ek) for (var k in ek) b[k] = ek[k]
        if (!b.baslik && !b.govde) return
        gecmisEkle(b)
        var soruyor = b.sure === 0 && (b.eylemler || []).some(function (e) { return e.ad && e.anahtar !== "default" })
        if (a.rahatsiz_etme && !soruyor) { if (b.nid) Sistem.bildirimKapandi(b.nid, 1); return }
        if (a.sesli_anlatim === true && typeof Erisim !== "undefined")
            Erisim.soyle("Bildirim. " + (b.uygulama ? b.uygulama + ". " : "") + (a.bildirim_onizleme !== "asla" ? (b.baslik || "") + ". " + (b.govde || "") : ""))
        if (!(b.nid && bildirimler.some(function (x) { return x.nid === b.nid })) && !b.sessiz)
            Sistem.sesCal(b.uygulama === "Mesajlar" ? "mesaj" : "bildirim")
        // Ekran kapalıyken bildirim gelince kilit ekranında görünür ve ekran kısa süre aydınlanır (iOS)
        if (Mobil.ekranKapali && kilitli) { Mobil.ekranAc(); _bildirimIsigi.restart() }
        var yeni = bildirimler.filter(function (x) { return !(b.nid && x.nid === b.nid) })
        if (yeni.length !== bildirimler.length) b.id = bildirimler.filter(function (x) { return x.nid === b.nid })[0].id
        var tasan = yeni.slice(3)
        tasan.forEach(function (x) { if (x.nid) Sistem.bildirimKapandi(x.nid, 1) })
        // Kilit ekranında balon yerine listede görünür
        bildirimler = kilitli ? yeni.slice(0, 3) : [b].concat(yeni).slice(0, 3)
    }
    // Ekran görüntüsü: beyaz parlama, deklanşör sesi, köşeye küçülen küçük resim (EkranResmi.qml)
    property var _ekranResmi: Connections {
        target: Mobil
        function onEkranResmiAlindi(yol) {
            if (yol) kabuk.tembel(kabuk._ekranResmiY, function (o) { o.goster(yol) })
            else kabuk.bildir("Ekran görüntüsü alınamadı", "", "dialog-warning")
        }
        function onSesGostergesi(duzey, sessiz) { kabuk.gostergeGoster("ses", duzey, sessiz) }
    }
    function gostergeGoster(tur, duzey, kapali) {
        if (tur !== "ses" && tur !== "parlaklik") return
        if (Mobil.ekranKapali) return
        tembel(_sesY, function (o) { o.goster(tur, duzey, kapali) })
    }

    // ── Ender kullanılan yüzeyler: açılışta kurulmaz (kilit ekranı daha çabuk gelsin). İlk gerektiğinde ya da
    // açılıştan sonra boşta, arka planda (asynchronous) kurulur; bekleyen istek kurulunca uygulanır.
    function tembel(y, is_) {
        if (y.item) { is_(y.item); return }
        y.bekleyen = is_
        y.active = true
    }
    // Loader kullanılmaz: Loader bir Item'dır ve içindeki Window görünür bir üst öğe bulamadığı için hiç gösterilmez
    component TembelYuzey: QtObject {
        id: ty
        property Component bilesen
        property var item: null
        property var bekleyen: null
        property bool active: false
        onActiveChanged: if (active && !item) {
            var inc = bilesen.incubateObject(kabuk, {}, Qt.Asynchronous)
            var y = ty
            if (inc.status === Component.Ready) y._hazir(inc.object)
            else inc.onStatusChanged = function (d) { if (d === Component.Ready) y._hazir(inc.object)
                                                     else if (d === Component.Error) console.warn("angora: yüzey kurulamadı", bilesen.errorString()) }
        }
        function _hazir(o) { item = o; if (bekleyen) { var b = bekleyen; bekleyen = null; b(o) } }
    }
    property var _sesY: TembelYuzey { bilesen: Component { SesHUD { } } }
    property var _ekranResmiY: TembelYuzey { bilesen: Component { EkranResmi { } } }
    property var _gucY: TembelYuzey { bilesen: Component { GucMenusu { } } }
    property var _oneriY: TembelYuzey { bilesen: Component { MasaustuOnerisi { } } }

    // ── Masaüstü Modu (DeX gibi): Kontrol Merkezi düğmesi ya da klavye/fare takılınca öneri ──
    readonly property bool masaustuModuVar: typeof KabukCikis !== "undefined" && KabukCikis !== null
    function masaustuModunaGec() {
        if (!masaustuModuVar || kilitli) return      // kilit ekranını atlatmasın
        cekmeceKapat(); degistirici = false
        KabukCikis.masaustuKipi(true)
    }
    property string _oneriTur: ""
    function masaustuOner(t) {
        _oneriTur = ""
        if (!masaustuModuVar) return
        if (kilitli || Mobil.ekranKapali) { _oneriTur = t; return }      // kilit açılınca sorulur
        tembel(_oneriY, function (o) { o.goster(t) })
    }
    property Connections _harici: Connections {
        target: Mobil
        function onHariciTakildi(t) { kabuk.masaustuOner(t) }
    }
    // ── USB kablosu bilgisayara takılınca: "Yalnızca şarj / Tanılama portu" kartı (UsbSecimi.qml) ──
    // Kilit ekranında sorulmaz (tanılama portu kilit açılmadan açılamasın); kilit açılınca, kablo hâlâ takılıysa sorulur.
    property var _usbY: TembelYuzey { bilesen: Component { UsbSecimi { } } }
    property bool _usbBekliyor: false
    function usbSor() {
        _usbBekliyor = false
        if (kilitli || Mobil.ekranKapali) { _usbBekliyor = true; return }
        tembel(_usbY, function (o) { o.goster() })
    }
    property Connections _usb: Connections {
        target: Mobil
        function onUsbTakildi() { kabuk.usbSor() }
    }
    // ── Bluetooth eşleştirme kodu kartı (../BtEsleme.qml, bt_arka.py ajanı): ilk istek gelince kurulur ──
    property var _btY: TembelYuzey { bilesen: Component { BtEsleme { } } }
    property Connections _btIstek: Connections {
        target: Sistem.bt
        function onIstekDegisti() { if (Sistem.bt.istek.tur) kabuk.tembel(kabuk._btY, function () { }) }
    }
    property bool gucMenusu: false
    onGucMenusuChanged: if (gucMenusu) { cekmeceKapat(); tembel(_gucY, function () { }) }
    property Timer _bildirimIsigi: Timer { interval: 8000; onTriggered: if (kabuk.kilitli) Mobil.ekranKapat() }
    function gecmisEkle(b) {
        var eski = b.nid ? gecmis.filter(function (x) { return x.nid !== b.nid }) : gecmis
        gecmis = [{ baslik: b.baslik, govde: b.govde, simge: b.simge || "", uygulama: b.uygulama || "", nid: b.nid || "", yol: b.yol || "",
                    zaman: Date.now(), gid: Math.random() }].concat(eski).slice(0, 80)
    }
    function gecmisSil(gid) { gecmis = gecmis.filter(function (x) { return x.gid !== gid }) }
    function bildirimUygulamasi(ad) {
        if (!ad) return ""
        var l = Sistem.uygulamalar, k = ad.toLocaleLowerCase("tr")
        for (var i = 0; i < l.length; i++) if (l[i].ad.toLocaleLowerCase("tr") === k || l[i].id.toLowerCase() === k) return l[i].id
        return ""
    }
    // Bildirime dokununca gönderen uygulama açılır
    function bildirimAc(b) {
        var id = bildirimUygulamasi(b.uygulama)
        if (b.gid !== undefined) gecmisSil(b.gid)
        cekmeceKapat()
        if (b.yol) Sistem.ac(b.yol)
        else if (id) uygulamaAc(id)
    }
    property real saatSayaci: Date.now()
    property Timer _saatSayaci: Timer { interval: 30000; running: true; repeat: true; onTriggered: kabuk.saatSayaci = Date.now() }
    function goreliZaman(t) {
        var s = Math.floor((saatSayaci - t) / 1000)
        if (s < 60) return "şimdi"
        if (s < 3600) return Math.floor(s / 60) + " dk önce"
        var g = new Date(t), b = new Date(saatSayaci)
        if (g.toDateString() === b.toDateString()) return Math.floor(s / 3600) + " sa önce"
        var dun = new Date(saatSayaci - 86400000)
        if (g.toDateString() === dun.toDateString()) return "dün"
        return g.toLocaleDateString(Qt.locale("tr_TR"), "d MMM")
    }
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
            if (ne === "kilit") kabuk.kilitle()
            else if (ne === "ekran-kapat") { kabuk.kilitle(); Mobil.ekranKapat() }
            else if (ne === "ekran-ac") Mobil.ekranAc()
            else if (ne === "denetim") kabuk.cekmeceAc("denetim")
            else if (ne === "merkez" || ne === "merkez-ac") kabuk.cekmeceAc("merkez")
            else if (ne === "merkez-kapat") { if (kabuk.cekmece === "merkez") kabuk.cekmeceKapat() }
            else if (ne === "ayarlar") Sistem.ayarlariAc("")
            else if (ne === "kilit-kodu") kabuk.kodAyariAc()
            else if (ne === "odak") kabuk.odakAyarla(!kabuk.a.rahatsiz_etme, 0)
            else if (ne.indexOf("tus:") === 0) Sistem.tus(ne.slice(4))
            else if (ne.indexOf("flas-dongu:") === 0) kabuk.erisim && kabuk.erisim.flasDongu(ne.slice(11) === "ac")
            else if (ne.indexOf("flas:") === 0) kabuk.erisim && kabuk.erisim.flas()
            else if (ne.indexOf("altyazi:") === 0) kabuk.erisim && kabuk.erisim.altyazi(ne.slice(8))
            else if (ne === "altyazi-kapat") kabuk.erisim && kabuk.erisim.altyaziKapat()
            else if (ne.indexOf("erisim-durum:") === 0) { var ed = ne.split(":"); kabuk.erisim && kabuk.erisim.durum(ed[1], ed[2] === "1") }
        }
        function onGosterge(tur, duzey, kapali) { kabuk.gostergeGoster(tur, duzey, kapali) }
        function onBildirim(b, g, s) { kabuk.bildir(b, g, s) }
        function onDisBildirim(m) {
            kabuk.bildir(m.baslik, m.govde, m.simge || m.uygulama,
                         { nid: m.nid, uygulama: m.uygulama, eylemler: m.eylemler || [], sure: m.sure, sessiz: m.sessiz === true })
        }
        function onDisBildirimKapat(nid) { kabuk.bildirimler = kabuk.bildirimler.filter(function (x) { return x.nid !== nid }) }
        function onIslemBitti(tur, basari, ileti) {
            if (tur === "wifi") kabuk.bildir(basari ? "Wi‑Fi bağlandı" : "Wi‑Fi bağlanamadı", ileti, "network-wireless")
        }
    }

    // Donanım tuşları (mobil_arka.py): güç kısa → kilitle/uyandır, uzun → güç menüsü; güç+ses → ekran görüntüsü;
    // ses tuşları → ses (basılı tutunca tekrarlar), gösterge SesHUD.
    property Connections _tuslar: Connections {
        target: Mobil
        function onTus(ad) {
            if (ad === "guc") {
                if (kabuk.gucMenusu) kabuk.gucMenusu = false
                else if (Mobil.ekranKapali) Mobil.ekranAc()
                else { kabuk.kilitle(); Mobil.ekranKapat() }
            } else if (ad === "guc-uzun") {
                if (Mobil.ekranKapali) Mobil.ekranAc()
                kabuk.titret(18)
                kabuk.gucMenusu = true
            } else if (ad === "ekran-resmi") {
                if (Mobil.ekranKapali) return
                kabuk.titret(10)
                Mobil.ekranResmiAl(0)
            } else if (ad === "ses+" || ad === "ses-") Mobil.sesAdim(ad === "ses+" ? 1 : -1)
        }
    }

    // ── Yüzeyler ─────────────────────────────────────────────
    // Açılışta yalnız kilit ekranı kurulur. Bu GPU'da gölgelendirici önbelleği kapalı (her açılışta derlenir) ve her
    // pencere saniyeler ekliyor: hepsi birden kurulunca kilit ekranı ~15 sn'de, yalnız kilit ekranıyla ~4,5 sn'de
    // geliyor (tablette ölçüldü). Öbür yüzeyler kilit ekranının ilk karesinden sonra, kullanıcı kilit ekranına
    // bakarken sırayla arka planda kurulur. Oluşturma sırası aynı katmanda üst üste sırayı belirler: kilit ekranından
    // sonra kurulan üst katman (overlay) yüzeyleri kilidin üstünde durur; hepsi kilitliyken gizlidir.
    property var kilitEkrani: KilitEkrani { }
    property var _duvarY: TembelYuzey { bilesen: Component { DuvarKatmani { } } }
    property var _anaY: TembelYuzey { bilesen: Component { AnaEkran { } } }
    property var _durumY: TembelYuzey { bilesen: Component { DurumCubugu { } } }
    property var _evY: TembelYuzey { bilesen: Component { EvCubugu { } } }
    property var _aramaY: TembelYuzey { bilesen: Component { Arama { } } }
    property var _cekmeceY: TembelYuzey { bilesen: Component { Cekmece { } } }
    property var _degistiriciY: TembelYuzey { bilesen: Component { Degistirici { } } }
    property var _bildirimY: TembelYuzey { bilesen: Component { Bildirimler { } } }
    property var _konumY: TembelYuzey { bilesen: Component { KonumIzni { } } }
    property var _erisimY: TembelYuzey { bilesen: Component { ErisimKatmani { } } }
    property var _kodAyariY: TembelYuzey { bilesen: Component { KodAyari { } } }
    property var _canliY: TembelYuzey { bilesen: Component { CanliEtkinlik { } } }
    property var _klavyeY: TembelYuzey { bilesen: Component { KlavyeTutamagi { } } }
    readonly property var duvarKatmani: _duvarY.item
    readonly property var anaEkran: _anaY.item
    readonly property var aramaKatmani: _aramaY.item
    readonly property var durumCubugu: _durumY.item
    readonly property var evCubugu: _evY.item
    readonly property var cekmeceKatmani: _cekmeceY.item
    readonly property var degistiriciKatmani: _degistiriciY.item
    readonly property var bildirimPenceresi: _bildirimY.item
    readonly property var konumIzni: _konumY.item
    readonly property var erisim: _erisimY.item
    readonly property var kodAyariKatmani: _kodAyariY.item
    readonly property var _kurulumSirasi: [_duvarY, _anaY, _durumY, _evY, _cekmeceY, _degistiriciY, _bildirimY,
                                           _canliY, _aramaY, _konumY, _erisimY, _kodAyariY, _klavyeY]
    property int _kurulan: -1
    function yuzeyleriKur() {
        if (_kurulan >= 0) return
        _kurulan = 0
        // Kabuk artık ekranı kaplıyor: mobil-ici'nin açılış perdesi (swaybg logo resmi) kapatılır
        if (typeof Mobil !== "undefined" && Mobil.acilisPerdesiniKaldir) Mobil.acilisPerdesiniKaldir()
        _sonrakiniKur()
    }
    function _sonrakiniKur() {
        if (_kurulan >= _kurulumSirasi.length) return
        tembel(_kurulumSirasi[_kurulan++], function () { Qt.callLater(kabuk._sonrakiniKur) })
    }
    property Connections _ilkKare: Connections {
        target: kabuk.kilitEkrani
        // Açılış girişi (logodan kilit ekranına) sürerken beklenir: arka plandaki kurulum animasyonu takıltmasın;
        // giriş bitince KilitEkrani kendisi çağırır
        enabled: kabuk._kurulan < 0 && !kabuk.kilitEkrani.giris
        function onFrameSwapped() { kabuk.yuzeyleriKur() }
    }
    // Kilit ekranı görünmüyorsa (Masaüstü Modundan kilitsiz dönüş) beklemeden kurulur
    property Timer _kurulumYedek: Timer { running: true; interval: kabuk.kilitli ? 6000 : 50; onTriggered: kabuk.yuzeyleriKur() }
    // Kilit kodu ayarı (Ayarlar > Hesap "Kilit Ekranı Kodu" D-Bus ile "kilit-kodu" ister)
    property bool kodAyari: false
    function kodAyariAc() { cekmeceKapat(); kodAyari = true }
    // Parolaların anahtarlığı eski bir kodla korunuyorsa (kod değişimi tamamlanamadı): kilit açıkken aynı ekran
    // "Eski kodunuzu girin" kipinde açılır; vazgeçilirse bir sonraki kilit açılışında yeniden sorulur.
    property bool anahtarlikKurtar: false
    function anahtarlikKurtarAc() {
        if (Mobil.anahtarlikUyumsuz === true && !kilitli && !kodAyari) { anahtarlikKurtar = true; kodAyariAc() }
    }
    property Connections _anahtarlikIzle: Connections {
        target: Mobil
        function onAnahtarlikDegisti() { kabuk.anahtarlikKurtarAc() }
    }
    property Connections _kilitIzle: Connections {
        target: kabuk
        function onKilitliChanged() { if (!kabuk.kilitli) Qt.callLater(kabuk.anahtarlikKurtarAc) }
    }
    // İlk açılış Hoş Geldiniz yardımcısı (Ayarlar → Genel'den yeniden açılabilir); yalnız gerekince kurulur
    property var hosGeldiniz: HosGeldiniz { }
    // Kare zamanı ölçümü (ayarlar.json "kare_olcum": true iken günlüğe; normalde kapalı, maliyetsiz)
    property var _kareOlcer: KareOlcer { }
}
