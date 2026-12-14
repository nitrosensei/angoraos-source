import QtQuick
import QtQuick.Window
import QtQuick.Effects
import QtQuick.Controls.Basic as C
import Angora
import org.kde.layershell as LS
import "ceviri.js" as Ceviri

// AngoraOS Kurulum Ortamı (ISO açılışı, macOS Kurtarma gibi): tam ekran; önce dil + klavye, sonra
// "Yükle / Kurmadan Dene / Disk İzlencesi", sonra yükleyici penceresi (Giriş → Lisans → Disk → Kurulum → Tamam).
// Seçilen dil ve klavye kurulan sisteme yazılır; Kurulum Yardımcısı bunlarla seçili açılır (orada değiştirilebilir).
// Ekran metinleri ceviri.js'te; çevirisi olmayan dillerde İngilizce görünür.
// "Kurmadan Dene" çıkış kodu 3 ile kapanır; oturum betiği masaüstünü açar.
Window {
    id: p
    title: "AngoraOS Kurulum"
    // macOS Kurtarma düzeni: duvar kâğıdı + üst çubuk ekranın arka planıdır (layer-shell, alt katman);
    // kurulum paneli, Disk İzlencesi ve Terminal bunun üstünde GERÇEK pencerelerdir (sürüklenir, öne gelir).
    visible: true
    width: Screen.width; height: Screen.height
    color: "black"
    LS.Window.layer: LS.Window.LayerBottom
    LS.Window.anchors: LS.Window.AnchorTop | LS.Window.AnchorBottom | LS.Window.AnchorLeft | LS.Window.AnchorRight
    LS.Window.exclusionZone: 30
    LS.Window.keyboardInteractivity: LS.Window.KeyboardInteractivityNone
    LS.Window.scope: "angora-kurulum-arka"

    readonly property var adimlar: [["giris", t("Giriş")], ["lisans", t("Lisans")], ["hedef", t("Hedef Disk")], ["kurulum", t("Kurulum")], ["bitti", t("Tamam")]]
    property bool yukleyici: false            // false: seçenekler ekranı
    property bool dilSecildi: false           // ilk ekran: dil ve klavye

    // ── AngoraOS Kurtarma (macOS Kurtarma akışı): dil → (disk kilidi) → yönetici girişi → Kurtarma Araçları ──
    // Kurtarma araçları sistem diskine yazmadan / kişisel dosyaları okumadan önce yönetici parolası (şifreli diskte disk
    // parolası ya da kurtarma anahtarı) ister; denetim kök yetkili araçta da yapılır (angora-kurtarma-arac).
    readonly property bool kurtarmaKipi: Kurulum.kurtarma
    property var kd: null                     // kurulu sistem: {var, sifreli, acik, hesaplar, anliklar, surum, …}
    property bool girisTamam: false
    property var girisHesap: null             // giriş yapan yönetici
    property string arac: ""                  // açık araç sayfası (zaman, izlence, dosya, donanim, baslangic, guvenlik, ag, rapor)
    readonly property bool girisGerek: kurtarmaKipi && dilSecildi && !girisTamam
    property var kIlerleme: ({})              // komut → {yuzde, hiz, kalan, metin}
    function durumOku() { kd = null; Kurtarma.calistir("durum", {}) }
    function aracAc(a) { arac = a; yukleyici = false }
    // Kurtarmada Terminal: kök yetkili, Türkçe istem ve sık komutlar (angora-kurtarma-arac kabuk)
    function kurtarmaTerminali() { Sistem.calistir(kurtarmaKipi ? ["kgx", "--", "sudo", "-n", "/usr/lib/angora/angora-kurtarma-arac", "kabuk"] : ["kgx"]) }
    function soruSor(b, m, onay, fn, sec) { iletisim.iptalYazisi = t("Vazgeç"); iletisim.soru(b, m, onay, fn, sec || {}) }
    function bilgiVer(b, m) { iletisim.bilgi(b, m) }
    function sure(sn) {
        if (sn <= 0) return ""
        if (sn < 60) return t("1 dakikadan az")
        if (sn < 3600) return t("yaklaşık %1 dakika", Math.ceil(sn / 60))
        return t("yaklaşık %1 saat %2 dakika", [Math.floor(sn / 3600), Math.round((sn % 3600) / 60)])
    }
    function hiz(b) { return b >= 1e6 ? (b / 1e6).toFixed(1).replace(".", ",") + " MB/sn" : Math.round(b / 1e3) + " KB/sn" }
    Connections { target: typeof Kurtarma !== "undefined" ? Kurtarma : null
        function onIlerleme(k, y, h, kalan, m) { var x = Object.assign({}, p.kIlerleme); x[k] = { yuzde: y, hiz: h, kalan: kalan, metin: m }; p.kIlerleme = x }
        function onBitti(k, s) {
            var x = Object.assign({}, p.kIlerleme); delete x[k]; p.kIlerleme = x
            if (k !== "durum") return
            p.kd = s
            // Korunacak kurulu sistem yoksa (ya da hiç yönetici hesabı yoksa) giriş istenmez
            if (!s.var || (s.acik && !(s.hesaplar || []).some(function (h) { return h.yonetici }))) p.girisTamam = true
        } }
    // Menü çubuğu menüleri (yalnız kurtarmada). Diske dokunan araçlar girişten sonra etkin olur.
    readonly property var cubukMenuleri: [
        { ad: t("Kurtarma"), ogeler: function () { return [
            { yazi: t("Başlangıç Diski…"), devre: !p.girisTamam, eylem: function () { p.aracAc("baslangic") } },
            { ayrac: true },
            { yazi: t("Yeniden Başlat"), eylem: function () { Sistem.guc("yeniden") } },
            { yazi: t("Kapat"), eylem: function () { Sistem.guc("kapat") } }] } },
        { ad: t("Araçlar"), ogeler: function () { return [
            { yazi: t("Başlangıç Güvenliği İzlencesi"), devre: !p.girisTamam, eylem: function () { p.aracAc("guvenlik") } },
            { yazi: t("Terminal"), devre: !p.girisTamam, eylem: function () { p.kurtarmaTerminali() } },
            { yazi: t("Gelişmiş Araçlar…"), devre: !p.girisTamam, eylem: function () { p.aracAc("gelismis") } },
            { yazi: t("Ağ Durumu"), eylem: function () { p.aracAc("ag") } },
            { yazi: t("Sistem Raporu"), devre: !p.girisTamam, eylem: function () { p.aracAc("rapor") } }] } },
        { ad: t("Pencere"), ogeler: function () { return [
            { yazi: t("Kurtarma Araçları"), tik: p.arac === "" && !p.yukleyici, devre: !p.girisTamam || p.kuruluyor,
              eylem: function () { p.arac = ""; p.yukleyici = false; kp.raise(); kp.requestActivate() } },
            { yazi: t("Disk İzlencesi"), devre: !p.girisTamam, eylem: function () { Kurulum.diskIzlencesiAc() } }] } }]
    // Wi-Fi menüsü (menü çubuğunun sağında)
    property bool wifiMenuBekle: false
    Connections { target: Sistem
        function onWifiListesi(l) {
            if (!p.wifiMenuBekle) return
            p.wifiMenuBekle = false
            var o = (l || []).slice(0, 12).map(function (a) {
                return { yazi: a.ad + (a.kilitli ? "  🔒" : ""), tik: a.bagli, eylem: function () {
                    if (a.bagli) return
                    if (!a.kilitli) { Sistem.wifiBaglan(a.ad, ""); return }
                    iletisim.iptalYazisi = p.t("Vazgeç")
                    iletisim.soru(p.t("“%1” ağının parolası", a.ad), "", p.t("Bağlan"), function (s) { Sistem.wifiBaglan(a.ad, s) }, { alan: true, parola: true })
                } }
            })
            if (o.length === 0) o.push({ yazi: p.t("Yakında Wi-Fi ağı bulunamadı"), devre: true })
            o.push({ ayrac: true }, { yazi: p.t("Ağ Durumu…"), eylem: function () { p.aracAc("ag") } })
            cubukMenu.goster(p.width - 300, 30, o)
        }
        function onIslemBitti(tur, ok, m) { if (tur === "wifi" && !ok) iletisim.bilgi(p.t("Wi-Fi ağına bağlanılamadı"), p.t("Parolayı denetleyip yeniden deneyin.")) } }
    // Yükleme: kalan süre (ilerleme hızından)
    property double kurBasla: 0
    readonly property string kurKalan: {
        if (!kuruluyor || yuzde < 5 || kurBasla <= 0) return ""
        var gecen = (simdi.getTime() - kurBasla) / 1000
        return sure(Math.round(gecen * (100 - yuzde) / yuzde))
    }
    // Kurtarmada yeniden yükleme bitince macOS gibi kendiliğinden yeniden başlar
    property int geriSayim: 0
    Timer { interval: 1000; repeat: true; running: p.kurtarmaKipi && p.ad === "bitti" && p.yukleyici
            onRunningChanged: if (running) p.geriSayim = 15
            onTriggered: { p.geriSayim--; if (p.geriSayim <= 0) { stop(); Sistem.guc("yeniden") } } }
    // Sesli Anlatım ipucu (macOS gibi): dil ekranında birkaç saniye sonra bir kez Türkçe ve İngilizce söylenir:
    // "Sesli Anlatımı açmak için Windows tuşu, Alt ve S tuşlarına birlikte basın." Esc ya da herhangi bir seçim susturur.
    Timer { interval: 6000; running: !p.dilSecildi && Sistem.ayarlar.sesli_anlatim !== true
            onTriggered: if (typeof Erisim !== "undefined") Erisim.ipucu() }
    onDilSecildiChanged: {
        if (dilSecildi && typeof Erisim !== "undefined" && Sistem.ayarlar.sesli_anlatim !== true) Erisim.sustur()
        if (dilSecildi && kurtarmaKipi && kd === null) durumOku()
    }

    // ── Dil ve klavye (kurulan sisteme yazılır) ──
    property string dil: "tr_TR.UTF-8"
    property string klavye: "tr"
    function t(m, a) { return Ceviri.t(m, p.dil, a) }
    readonly property var diller: [
        { ad: "Türkçe", alt: "Türkiye", deger: "tr_TR.UTF-8", klavye: "tr" },
        { ad: "English", alt: "United States", deger: "en_US.UTF-8", klavye: "us" },
        { ad: "English", alt: "United Kingdom", deger: "en_GB.UTF-8", klavye: "gb" },
        { ad: "Deutsch", alt: "Deutschland", deger: "de_DE.UTF-8", klavye: "de" },
        { ad: "Français", alt: "France", deger: "fr_FR.UTF-8", klavye: "fr" },
        { ad: "Español", alt: "España", deger: "es_ES.UTF-8", klavye: "es" },
        { ad: "Español", alt: "México", deger: "es_MX.UTF-8", klavye: "latam" },
        { ad: "Italiano", alt: "Italia", deger: "it_IT.UTF-8", klavye: "it" },
        { ad: "Português", alt: "Portugal", deger: "pt_PT.UTF-8", klavye: "pt" },
        { ad: "Português", alt: "Brasil", deger: "pt_BR.UTF-8", klavye: "br" },
        { ad: "Nederlands", alt: "Nederland", deger: "nl_NL.UTF-8", klavye: "us" },
        { ad: "Polski", alt: "Polska", deger: "pl_PL.UTF-8", klavye: "pl" },
        { ad: "Русский", alt: "Россия", deger: "ru_RU.UTF-8", klavye: "ru" },
        { ad: "Українська", alt: "Україна", deger: "uk_UA.UTF-8", klavye: "ua" },
        { ad: "Azərbaycan", alt: "Azərbaycan", deger: "az_AZ.UTF-8", klavye: "az" },
        { ad: "Қазақ", alt: "Қазақстан", deger: "kk_KZ.UTF-8", klavye: "kz" },
        { ad: "Oʻzbek", alt: "Oʻzbekiston", deger: "uz_UZ.UTF-8", klavye: "uz" },
        { ad: "Кыргызча", alt: "Кыргызстан", deger: "ky_KG.UTF-8", klavye: "kg" },
        { ad: "Türkmen", alt: "Türkmenistan", deger: "tk_TM.UTF-8", klavye: "tm" },
        { ad: "Татар", alt: "Россия", deger: "tt_RU.UTF-8", klavye: "ru" },
        { ad: "العربية", alt: "السعودية", deger: "ar_SA.UTF-8", klavye: "ara" },
        { ad: "العربية", alt: "مصر", deger: "ar_EG.UTF-8", klavye: "ara" },
        { ad: "فارسی", alt: "ایران", deger: "fa_IR.UTF-8", klavye: "ir" },
        { ad: "עברית", alt: "ישראל", deger: "he_IL.UTF-8", klavye: "il" },
        { ad: "Ελληνικά", alt: "Ελλάδα", deger: "el_GR.UTF-8", klavye: "gr" },
        { ad: "Български", alt: "България", deger: "bg_BG.UTF-8", klavye: "bg" },
        { ad: "Română", alt: "România", deger: "ro_RO.UTF-8", klavye: "ro" },
        { ad: "Magyar", alt: "Magyarország", deger: "hu_HU.UTF-8", klavye: "hu" },
        { ad: "Čeština", alt: "Česko", deger: "cs_CZ.UTF-8", klavye: "cz" },
        { ad: "Slovenčina", alt: "Slovensko", deger: "sk_SK.UTF-8", klavye: "sk" },
        { ad: "Slovenščina", alt: "Slovenija", deger: "sl_SI.UTF-8", klavye: "si" },
        { ad: "Hrvatski", alt: "Hrvatska", deger: "hr_HR.UTF-8", klavye: "hr" },
        { ad: "Српски", alt: "Србија", deger: "sr_RS.UTF-8", klavye: "rs" },
        { ad: "Bosanski", alt: "Bosna i Hercegovina", deger: "bs_BA.UTF-8", klavye: "ba" },
        { ad: "Македонски", alt: "Северна Македонија", deger: "mk_MK.UTF-8", klavye: "mk" },
        { ad: "Shqip", alt: "Shqipëri", deger: "sq_AL.UTF-8", klavye: "al" },
        { ad: "Svenska", alt: "Sverige", deger: "sv_SE.UTF-8", klavye: "se" },
        { ad: "Norsk bokmål", alt: "Norge", deger: "nb_NO.UTF-8", klavye: "no" },
        { ad: "Dansk", alt: "Danmark", deger: "da_DK.UTF-8", klavye: "dk" },
        { ad: "Suomi", alt: "Suomi", deger: "fi_FI.UTF-8", klavye: "fi" },
        { ad: "Eesti", alt: "Eesti", deger: "et_EE.UTF-8", klavye: "ee" },
        { ad: "Latviešu", alt: "Latvija", deger: "lv_LV.UTF-8", klavye: "lv" },
        { ad: "Lietuvių", alt: "Lietuva", deger: "lt_LT.UTF-8", klavye: "lt" },
        { ad: "Íslenska", alt: "Ísland", deger: "is_IS.UTF-8", klavye: "is" },
        { ad: "Gaeilge", alt: "Éire", deger: "ga_IE.UTF-8", klavye: "ie" },
        { ad: "Català", alt: "Espanya", deger: "ca_ES.UTF-8", klavye: "es" },
        { ad: "Euskara", alt: "Espainia", deger: "eu_ES.UTF-8", klavye: "es" },
        { ad: "Galego", alt: "España", deger: "gl_ES.UTF-8", klavye: "es" },
        { ad: "ქართული", alt: "საქართველო", deger: "ka_GE.UTF-8", klavye: "ge" },
        { ad: "Հայերեն", alt: "Հայաստան", deger: "hy_AM.UTF-8", klavye: "am" },
        { ad: "Монгол", alt: "Монгол Улс", deger: "mn_MN.UTF-8", klavye: "mn" },
        { ad: "中文（简体）", alt: "中国", deger: "zh_CN.UTF-8", klavye: "cn" },
        { ad: "中文（繁體）", alt: "台灣", deger: "zh_TW.UTF-8", klavye: "tw" },
        { ad: "日本語", alt: "日本", deger: "ja_JP.UTF-8", klavye: "jp" },
        { ad: "한국어", alt: "대한민국", deger: "ko_KR.UTF-8", klavye: "kr" },
        { ad: "हिन्दी", alt: "भारत", deger: "hi_IN.UTF-8", klavye: "in" },
        { ad: "বাংলা", alt: "বাংলাদেশ", deger: "bn_BD.UTF-8", klavye: "bd" },
        { ad: "اردو", alt: "پاکستان", deger: "ur_PK.UTF-8", klavye: "pk" },
        { ad: "தமிழ்", alt: "இந்தியா", deger: "ta_IN.UTF-8", klavye: "in" },
        { ad: "ไทย", alt: "ประเทศไทย", deger: "th_TH.UTF-8", klavye: "th" },
        { ad: "Tiếng Việt", alt: "Việt Nam", deger: "vi_VN.UTF-8", klavye: "vn" },
        { ad: "Bahasa Indonesia", alt: "Indonesia", deger: "id_ID.UTF-8", klavye: "us" },
        { ad: "Bahasa Melayu", alt: "Malaysia", deger: "ms_MY.UTF-8", klavye: "us" },
        { ad: "Filipino", alt: "Pilipinas", deger: "fil_PH.UTF-8", klavye: "us" },
        { ad: "Kiswahili", alt: "Kenya", deger: "sw_KE.UTF-8", klavye: "us" },
        { ad: "አማርኛ", alt: "ኢትዮጵያ", deger: "am_ET.UTF-8", klavye: "et" },
        { ad: "Afrikaans", alt: "Suid-Afrika", deger: "af_ZA.UTF-8", klavye: "us" }]
    // Klavye düzenleri: dillerdeki düzenler (tekrarsız) + Türkçe F; ad, o düzenin dilinin kendi adı
    readonly property var duzenler: {
        var l = [], gor = {}
        for (var i = 0; i < diller.length; i++) {
            var d = diller[i]
            if (gor[d.klavye]) continue
            gor[d.klavye] = true
            l.push({ ad: d.klavye === "tr" ? "Türkçe Q" : d.klavye === "us" ? "English (US)" : d.klavye === "gb" ? "English (UK)" : d.ad, deger: d.klavye })
            if (d.klavye === "tr") l.push({ ad: "Türkçe F", deger: "tr(f)" })
        }
        return l
    }
    readonly property string klavyeAdi: { for (var i = 0; i < duzenler.length; i++) if (duzenler[i].deger === klavye) return duzenler[i].ad; return klavye }
    function dilSec(d) { dil = d.deger; klavye = d.klavye; Kurulum.klavyeUygula(klavye) }

    // ── Ekran çözünürlüğü (kscreen-doctor; KWin uygular) ──
    property var ekran: null       // ana ekran: {ad, cozunurlukler[{ad, hizlar[{id, hz}]}], gecerli, tercih, hz}
    function cozunurlukSec(c) {
        if (!ekran || !c || c.ad === ekran.gecerli) return
        // Aynı yenileme hızı varsa korunur, yoksa en yükseği
        var h = c.hizlar.filter(function (x) { return Math.abs(x.hz - ekran.hz) < 0.6 })[0] || c.hizlar[0]
        Sistem.ekranAyarla(ekran.ad, "mode", h.id)
    }
    Connections { target: Sistem
        function onEkranListesi(l) {
            var etkin = (l || []).filter(function (e) { return e.etkin })
            p.ekran = etkin.filter(function (e) { return e.birincil })[0] || etkin[0] || null
        } }
    // Çözünürlük değişince (elle ya da sanal makine penceresi büyütülünce) liste tazelenir
    onWidthChanged: ekranOku.restart()
    onHeightChanged: ekranOku.restart()
    Timer { id: ekranOku; interval: 700; onTriggered: { Sistem.ekranlariOku(); Kurulum.ortala() } }
    // Yükleyiciye geçince pencere büyür: yine ortada kalsın
    onYukleyiciChanged: ortalaGecikme.restart()
    Timer { id: ortalaGecikme; interval: 200; onTriggered: Kurulum.ortala() }
    property int adim: 0
    readonly property string ad: adimlar[adim][0]
    property bool kuruluyor: ad === "kurulum" && !hata
    property int yuzde: 0
    property string durumMetni: ""
    property string hata: ""
    property date simdi: new Date()
    Timer { interval: 10000; running: true; repeat: true; onTriggered: p.simdi = new Date() }

    property bool lisansKabul: false
    property var diskler: []
    property var disk: null
    property bool sifrele: false
    // Kurulum kipi: "tum" (disk silinir), "yanina" (Windows ya da başka bir Linux küçültülüp yanına kurulur;
    // böyle bir sistem varsa varsayılan budur), "yenile" (kurulu AngoraOS yeniden yüklenir, dosyalar korunur).
    property string kip: "tum"
    property bool yenileKipi: false   // seçeneklerde "AngoraOS'u Yeniden Yükle" seçildi
    property var yb: null          // kurucunun diğer sistem bilgisi: {uygun, neden | ad, enAz, enCok, oneri, boyut}
    property real ayir: 0          // AngoraOS'a ayrılacak bayt
    readonly property bool windowsVar: disk !== null && !yenileKipi && Kurulum.windowsVar(disk.yol)
    // Diğer sistemin sade adı ("Windows", "Ubuntu 24.04 LTS"…)
    readonly property string digerAd: (yb && yb.ad) ? yb.ad : (disk && disk.diger ? disk.diger : "Windows")
    readonly property var hedefDiskler: yenileKipi ? diskler.filter(function (d) { return d.angora }) : diskler
    readonly property var angoraDiskler: diskler.filter(function (d) { return d.angora })
    function gb(x) { return Math.round(x / 1e9) + " GB" }
    onDiskChanged: {
        yb = null
        if (yenileKipi) { kip = "yenile"; return }
        kip = disk !== null && Kurulum.windowsVar(disk.yol) ? "yanina" : "tum"
        if (kip === "yanina") Kurulum.yaninaBilgi(disk.yol)
    }
    onYenileKipiChanged: { disk = null; diskParola.text = "" }

    readonly property bool devamEdebilir: {
        switch (ad) {
        case "lisans": return lisansKabul
        case "hedef":
            if (yenileKipi) return disk !== null && (!disk.sifreli || diskParola.text.length > 0)
            return disk !== null && (kip !== "yanina" || (yb !== null && yb.uygun))
                   && (!sifrele || (sifre1.text.length >= 6 && sifre1.text === sifre2.text))
        case "kurulum": return false
        default: return true
        }
    }
    function ileri() {
        if (ad === "hedef" && kip === "yenile") {
            iletisim.iptalYazisi = t("Vazgeç")
            iletisim.soru(t("AngoraOS yeniden yüklensin mi?"),
                          t("Sistem dosyaları yenilenir. Dosyalarınız, hesaplarınız, uygulamalarınız ve ayarlarınız korunur."),
                          t("Yeniden Yükle"), baslat, {})
            return
        }
        if (ad === "hedef" && kip === "yanina") {
            iletisim.iptalYazisi = t("Vazgeç")
            iletisim.soru(t("AngoraOS, %1 ile yan yana kurulsun mu?", digerAd),
                          ayir < 1e6 ? t("AngoraOS diskteki boş alana kurulacak; %1 bölümüne dokunulmaz.", digerAd)
                                     : t("%1 bölümünden %2 alınıp AngoraOS'a ayrılacak. %1 ve dosyalarınız silinmez; yine de önemli dosyalarınızı önceden yedekleyin.", [digerAd, gb(ayir)]),
                          t("Kur"), baslat, {})
            return
        }
        if (ad === "hedef") {
            iletisim.iptalYazisi = t("Vazgeç")
            iletisim.soru(t("“%1” silinsin ve AngoraOS kurulsun mu?", disk.model),
                          t("Bu diskteki tüm dosyalar ve işletim sistemleri kalıcı olarak silinir. Bu işlem geri alınamaz."),
                          t("Sil ve Kur"), baslat, { tehlike: true })
            return
        }
        if (ad === "bitti") { Sistem.guc("yeniden"); return }
        adim++
        if (ad === "hedef") Kurulum.diskleriOku()
    }
    function baslat() {
        hata = ""; yuzde = 0; durumMetni = t("Hazırlanıyor…")
        adim = 3; kurBasla = Date.now()
        Kurulum.kur({ disk: disk.yol, sifre: kip === "yenile" ? diskParola.text : (sifrele ? sifre1.text : ""),
                      dil: dil, klavye: klavye, kip: kip, boyut: ayir })
    }
    // ── Seçenekler (macOS Kurtarma "İzlenceler"): kurulu AngoraOS bulunursa yeniden yükleme ve yedekten geri yükleme
    readonly property var secenekModel: {
        var l = []
        // Kurtarma Araçları (macOS "İzlenceler" penceresi gibi): yalnız bu bilgisayarda yapılabilecekler görünür
        if (kurtarmaKipi && kd && kd.var) {
            var ks = function (a) { return Sistem.kaynakYolu("kurtarma/" + a + ".svg") }
            if ((kd.anliklar || []).length > 0)
                l.push({ id: "zaman", s: ks("zaman"), b: t("Zamanda Geri Dön"), a: t("Sistemi bir güncellemeden önceki hâline döndürün; dosyalarınız etkilenmez.") })
            l.push({ id: "yenile", s: ks("yeniden-yukle"), b: t("AngoraOS'u Yeniden Yükle"), a: t("Sistemi yenileyin; dosyalarınız, hesaplarınız ve uygulamalarınız korunur.") })
            l.push({ id: "izlence", s: ks("disk-izlencesi"), b: t("Disk İzlencesi"), a: t("Diskleri ve disk sağlığını denetleyin (İlk Yardım), onarın ya da bölümleyin.") })
            if (typeof Kurtarma !== "undefined" && Kurtarma.yardimVar)
                l.push({ id: "yardim", s: ks("yardim"), b: t("Çevrimiçi Yardım"), a: t("AngoraOS yardım sayfalarını tarayıcıda açın.") })
            l.push({ id: "dosya", s: ks("dosya-kurtar"), b: t("Dosyaları Kurtar"), a: t("Ev klasörünüzü bir USB belleğe ya da harici diske kopyalayın.") })
            if (kd.bellekTesti || kd.diskTesti)
                l.push({ id: "donanim", s: ks("donanim"), b: t("Donanım Testi"), a: t("Belleği ve diski sınayın; sonuç rapor olarak kaydedilir.") })
            l.push({ id: "yedek", s: "angora-yedek", b: t("Yedekten Geri Yükle"), a: t("Bulut ya da disk yedeğinizdeki dosyaları bu bilgisayara geri getirin.") })
            l.push({ id: "gelismis", s: ks("gelismis"), b: t("Gelişmiş Araçlar"), a: t("Terminal, önyükleme ve paket onarımı, günlükler, ağ ve disk ayrıntıları.") })
            return l
        }
        if (angoraDiskler.length > 0) {
            l.push({ id: "yenile", s: "angora-kurulum", b: t("AngoraOS'u Yeniden Yükle"), a: t("Sistemi onarın; dosyalarınız, hesaplarınız ve uygulamalarınız korunur.") })
            l.push({ id: "yedek", s: "angora-yedek", b: t("Yedekten Geri Yükle"), a: t("Bulut ya da disk yedeğinizdeki dosyaları bu bilgisayara geri getirin.") })
        }
        l.push({ id: "yukle", s: "angora-kurulum", b: angoraDiskler.length > 0 ? t("AngoraOS'u Yeni Baştan Yükle") : t("AngoraOS'u Yükle"),
                 a: t("AngoraOS'u bu bilgisayardaki bir diske kurun.") })
        l.push({ id: "dene", s: Sistem.kaynakYolu("angora-simge.svg"), b: t("Kurmadan Dene"), a: t("Hiçbir şeyi değiştirmeden AngoraOS'u bu bellekten çalıştırın.") })
        l.push({ id: "izlence", s: Sistem.kaynakYolu("aygit/disk.svg"), b: t("Disk İzlencesi"), a: t("Diskleri inceleyin, onarın ya da bölümleyin.") })
        if (Kurulum.kurtarma || angoraDiskler.length > 0)
            l.push({ id: "terminal", s: "org.gnome.Console", b: t("Terminal"), a: t("Komutlarla ileri düzey onarım yapın.") })
        return l
    }
    function yedekAc() {
        var d = angoraDiskler[0]
        if (!d) return
        if (d.sifreli) {
            iletisim.iptalYazisi = t("Vazgeç")
            iletisim.soru(t("Disk parolası"), t("Kurulu AngoraOS şifreli. Dosyalarınıza ulaşmak için disk parolasını girin."),
                          t("Aç"), function (s) { Kurulum.evBagla(d.yol, s) }, { alan: true, parola: true })
        } else Kurulum.evBagla(d.yol, "")
    }
    Connections { target: Kurulum
        function onEvHazir(ok, x) {
            if (ok) iletisim.bilgi(p.t("Yedek açıldı"),
                                   p.t("Kurulu sistemdeki ev klasörünüz Dosyalar'da “AngoraOS Diski” içinde. Yedek'te hesabınıza giriş yapıp yedeğinizi seçin; geri yüklerken “Başka Yere…” ile bu klasördeki ev klasörünüzü seçin."))
            else iletisim.bilgi(p.t("Disk açılamadı"), x)
        } }
    Connections { target: Kurulum
        function onDisklerHazir(l) { p.diskler = l; var h = p.hedefDiskler; if (h.length === 1) p.disk = h[0] }
        function onYaninaHazir(d, b) { if (p.disk && d === p.disk.yol) { p.yb = b; if (b.uygun) p.ayir = b.oneri } }
        function onIlerleme(y, m) { p.yuzde = y; if (m) p.durumMetni = Ceviri.ilerleme(m, p.dil) }
        function onBitti(ok, m) { if (ok) p.adim = 4; else p.hata = m || p.t("Bilinmeyen bir hata oluştu.") }
        // Disk İzlencesi'nde bölümleme değişmiş olabilir: hedef disk ekranındaysak liste yenilenir
        function onDiskIzlencesiKapandi() { if (p.yukleyici && p.ad === "hedef") { p.disk = null; Kurulum.diskleriOku() } } }
    onClosing: (c) => { if (kuruluyor) c.accepted = false }
    Component.onCompleted: { Sistem.ekranlariOku(); Kurulum.diskleriOku(); var i = Uyg.argumanlar.indexOf("--adim"); if (i >= 0) { dilSecildi = true; yukleyici = true; adim = Math.max(0, adimlar.map(function (a) { return a[0] }).indexOf(Uyg.argumanlar[i + 1])); if (ad === "hedef") Kurulum.diskleriOku() } }

    // ── Arka plan: bulanık duvar kâğıdı ───────────────────────
    // Yazılımsal çizimde (3D hızlandırması yok) efektler çizilmez: duvar kâğıdı düz görünür, içerik her durumda görünür kalır
    readonly property bool efekt: GraphicsInfo.api !== GraphicsInfo.Software
    Image { id: duvar; anchors.fill: parent; fillMode: Image.PreserveAspectCrop; sourceSize.width: 1600
            source: Sistem.kaynak("/usr/share/backgrounds/angora/kapadokya.jpg") }
    MultiEffect { visible: p.efekt; anchors.fill: parent; source: duvar; blurEnabled: true; blurMax: 64; blur: 0.8; brightness: -0.18; saturation: 0.1 }
    Rectangle { anchors.fill: parent; color: "black"; opacity: p.efekt ? 0 : 0.35 }

    // ── Üst çubuk: ad, saat, ağ, güç ──────────────────────────
    Rectangle {
        width: parent.width; height: 30; color: Qt.rgba(0, 0, 0, 0.28)
        Row { x: 14; anchors.verticalCenter: parent.verticalCenter; spacing: 16
            Image { width: 16; height: 16; sourceSize.width: 32; source: Sistem.kaynak("angora-simge.svg"); anchors.verticalCenter: parent.verticalCenter }
            Text { text: p.kurtarmaKipi ? p.t("AngoraOS Kurtarma") : p.t("AngoraOS Kurulum"); color: "white"; font.family: Tema.yazi; font.pixelSize: 13; font.weight: Font.Bold }
            // Kurtarma menü çubuğu (macOS Kurtarma gibi): Kurtarma · Araçlar · Pencere
            Repeater {
                model: p.kurtarmaKipi && p.dilSecildi ? p.cubukMenuleri : []
                Text { required property var modelData
                       text: modelData.ad; color: "white"; font.family: Tema.yazi; font.pixelSize: 13
                       MouseArea { anchors.fill: parent; anchors.margins: -6
                                   onClicked: { var q = parent.mapToItem(p.contentItem, -8, 26); cubukMenu.goster(q.x, q.y, modelData.ogeler()) } } }
            }
            Text { visible: !p.kurtarmaKipi; text: p.t("Disk İzlencesi"); color: "white"; font.family: Tema.yazi; font.pixelSize: 13
                   MouseArea { anchors.fill: parent; anchors.margins: -6; onClicked: Kurulum.diskIzlencesiAc() } }
            Text { visible: !p.kurtarmaKipi; text: p.t("Terminal"); color: "white"; font.family: Tema.yazi; font.pixelSize: 13
                   MouseArea { anchors.fill: parent; anchors.margins: -6; onClicked: Sistem.calistir(["kgx"]) } }
        }
        Row { anchors.right: parent.right; anchors.rightMargin: 14; anchors.verticalCenter: parent.verticalCenter; spacing: 16
            Simge { anchors.verticalCenter: parent.verticalCenter; boyut: 16; color: "white"
                    visible: Sistem.durum.ethernet || Sistem.durum.wifiVar
                    kod: Sistem.durum.ethernet ? Tema.i.ethernet : Sistem.durum.wifiAg ? Tema.i.wifi : Tema.i.wifiYok
                    // Wi-Fi menüsü: yakındaki ağlar, bağlan (parolalı ağda parola sorulur), Ağ Durumu
                    MouseArea { anchors.fill: parent; anchors.margins: -6; enabled: Sistem.durum.wifiVar
                                onClicked: { p.wifiMenuBekle = true; Sistem.wifiTara() } } }
            Text { anchors.verticalCenter: parent.verticalCenter; visible: Sistem.durum.pil >= 0; color: "white"; font.family: Tema.yazi; font.pixelSize: 12
                   text: "%" + Sistem.durum.pil }
            Simge { anchors.verticalCenter: parent.verticalCenter; visible: Sistem.durum.pil >= 0; boyut: 18; color: "white"
                    kod: Sistem.durum.sarj ? Tema.i.pilSarj : Tema.i.pil }
            Text { anchors.verticalCenter: parent.verticalCenter; color: "white"; font.family: Tema.yazi; font.pixelSize: 13
                   text: p.simdi.toLocaleString(Qt.locale(p.dil.split(".")[0]), "d MMM ddd  HH:mm") }
            Simge { anchors.verticalCenter: parent.verticalCenter; kod: Tema.i.guc; boyut: 16; color: "white"; visible: !p.kurtarmaKipi
                    MouseArea { anchors.fill: parent; anchors.margins: -6; enabled: !p.kuruluyor; onClicked: gucMenu.visible = !gucMenu.visible } }
        }
    }
    Rectangle {
        id: gucMenu; visible: false; z: 10
        anchors.right: parent.right; anchors.rightMargin: 8; y: 34; width: 190; height: gm.height + 12; radius: 10
        color: Tema.koyu ? "#EE2A2A2C" : "#F2FFFFFF"; border.color: Tema.cizgi
        Column { id: gm; x: 6; y: 6; width: parent.width - 12
            Repeater { model: [[p.t("Yeniden Başlat"), "yeniden"], [p.t("Kapat"), "kapat"]]
                Rectangle { required property var modelData; width: gm.width; height: 30; radius: 6; color: ga.containsMouse ? Tema.vurgu : "transparent"
                    Text { x: 10; anchors.verticalCenter: parent.verticalCenter; text: modelData[0]; color: ga.containsMouse ? "white" : Tema.metin; font.family: Tema.yazi; font.pixelSize: 13 }
                    MouseArea { id: ga; anchors.fill: parent; hoverEnabled: true; onClicked: Sistem.guc(modelData[1]) } } } }
    }

    // ── Kurulum penceresi (gerçek pencere) ─────────────────────
    Window {
        id: kp
        title: p.t("AngoraOS Kurulum")
        flags: Qt.Window | Qt.FramelessWindowHint
        color: "transparent"
        visible: true
        transientParent: null
        readonly property bool aracAcik: p.arac !== "" && !p.yukleyici && (!p.girisGerek || p.arac === "ag")
        readonly property int en: Math.min(p.yukleyici ? 880 : aracAcik ? 760 : 620, Screen.width - 32)
        readonly property int boy: Math.min(p.yukleyici ? 600 : aracAcik ? 600 : p.girisGerek ? 520 : (p.kurtarmaKipi ? 300 + p.secenekModel.length * 66 : 470 + Math.max(0, p.secenekModel.length - 3) * 64), Screen.height - 72)
        width: en; height: boy
        minimumWidth: en; maximumWidth: en; minimumHeight: boy; maximumHeight: boy
        x: Math.round((Screen.width - en) / 2); y: Math.round((Screen.height - boy) / 2) + 12
        onClosing: (c) => { c.accepted = false; if (!p.kuruluyor && p.yukleyici && p.ad !== "bitti") { p.yukleyici = false; p.adim = 0 } else if (!p.yukleyici && p.dilSecildi) p.dilSecildi = false }

    Rectangle {
        id: pencere
        anchors.fill: parent
        radius: 14; color: Tema.zemin; clip: true
        border.color: Tema.koyu ? "#66000000" : "#33000000"
        // Başlık şeridi: sürükleyince pencere taşınır; trafik ışıkları
        Item {
            z: 5; width: parent.width; height: 40
            DragHandler { target: null; onActiveChanged: if (active) kp.startSystemMove() }
        }
        Isiklar {
            z: 6; x: 16; y: 14
            aktif: kp.active
            onKapat: kp.close()
            onKucult: {}
            onBuyut: {}
        }
        // Erişilebilirlik: her adımda sağ üstte (Sesli Anlatım, Büyüteç, metin boyutu…); Süper+Alt+S her zaman çalışır.
        // Burada açılanlar kurulan sisteme, Kurulum Yardımcısı'na ve giriş ekranına taşınır (angora-kur).
        ErisimDugmesi { z: 6; anchors.right: parent.right; anchors.rightMargin: 12; y: 8; ceviri: p.t; panelEbeveyni: pencere }

        // Seçenekler (macOS Kurtarma "İzlenceler")
        Item {
            anchors.fill: parent; visible: !p.yukleyici && p.dilSecildi && !p.girisGerek && !kp.aracAcik
            onVisibleChanged: if (visible) Qt.callLater(function () { secenekler.forceActiveFocus() })
            Column {
                anchors.horizontalCenter: parent.horizontalCenter; y: 40; spacing: 6
                Image { anchors.horizontalCenter: parent.horizontalCenter; width: 76; height: 76; sourceSize.width: 152; source: Sistem.kaynak("angora-simge.svg") }
                Item { width: 1; height: 8 }
                Text { anchors.horizontalCenter: parent.horizontalCenter; text: Kurulum.kurtarma ? p.t("AngoraOS Kurtarma") : "AngoraOS"; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 24; font.weight: Font.Bold }
                Text { anchors.horizontalCenter: parent.horizontalCenter; text: p.t("Ne yapmak istiyorsunuz?"); color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 13 }
            }
            Column {
                id: secenekler
                property int secili: 0
                // Klavye ve Sesli Anlatım: ↑/↓ seçer, Enter açar
                activeFocusOnTab: true
                Accessible.role: Accessible.List
                Accessible.name: p.t("Ne yapmak istiyorsunuz?")
                Keys.onUpPressed: secili = Math.max(0, secili - 1)
                Keys.onDownPressed: secili = Math.min(p.secenekModel.length - 1, secili + 1)
                Keys.onReturnPressed: p.secenegiAc()
                Keys.onEnterPressed: p.secenegiAc()
                anchors.horizontalCenter: parent.horizontalCenter; y: 200; width: parent.width - 80; spacing: 2
                Repeater {
                    model: p.secenekModel
                    Rectangle {
                        required property var modelData
                        required property int index
                        width: secenekler.width; height: p.kurtarmaKipi ? 64 : 62; radius: 10
                        Accessible.role: Accessible.ListItem
                        Accessible.name: modelData.b
                        Accessible.description: modelData.a
                        Accessible.selected: secenekler.secili === index
                        Accessible.focused: secenekler.activeFocus && secenekler.secili === index
                        Accessible.onPressAction: { secenekler.secili = index; p.secenegiAc() }
                        border.width: secenekler.activeFocus && secenekler.secili === index ? 2 : 0; border.color: "white"
                        color: secenekler.secili === index ? Tema.vurgu : sa.containsMouse ? Tema.uzerinde : "transparent"
                        UygSimge { x: 12; anchors.verticalCenter: parent.verticalCenter; boyut: p.kurtarmaKipi ? 46 : 40; ad: modelData.s }
                        Column { x: 66; width: parent.width - 78; anchors.verticalCenter: parent.verticalCenter; spacing: 2
                            Text { text: modelData.b; color: secenekler.secili === index ? "white" : Tema.metin; font.family: Tema.yazi; font.pixelSize: 14; font.weight: Font.DemiBold }
                            Text { width: parent.width; elide: Text.ElideRight; text: modelData.a; color: secenekler.secili === index ? "#DDFFFFFF" : Tema.metin2; font.family: Tema.yazi; font.pixelSize: 12 } }
                        MouseArea { id: sa; anchors.fill: parent; hoverEnabled: true
                                    onClicked: secenekler.secili = index; onDoubleClicked: p.secenegiAc() }
                    }
                }
            }
            Dugme { anchors.right: parent.right; anchors.bottom: parent.bottom; anchors.margins: 20; birincil: true; yazi: p.t("Devam"); onTiklandi: p.secenegiAc() }
            Dugme { anchors.left: parent.left; anchors.bottom: parent.bottom; anchors.margins: 20; yazi: p.t("Geri"); onTiklandi: p.dilSecildi = false }
        }

        // Kurtarma: giriş (disk kilidi, yönetici parolası, parola sıfırlama) ve araç sayfaları
        KurtarmaGiris { objectName: "kurtarmaGiris"; anchors.fill: parent; visible: p.girisGerek && !p.yukleyici && !kp.aracAcik; ana: p }
        KurtarmaAraclar { objectName: "kurtarmaAraclar"; anchors.fill: parent; visible: kp.aracAcik && p.arac !== "gelismis"; ana: p }
        KurtarmaGelismis { objectName: "kurtarmaGelismis"; anchors.fill: parent; visible: kp.aracAcik && p.arac === "gelismis"; ana: p }

        // İlk ekran: dil ve klavye (macOS Kurtarma'daki dil seçimi gibi)
        Item {
            anchors.fill: parent; visible: !p.dilSecildi
            Column {
                anchors.horizontalCenter: parent.horizontalCenter; y: 34; spacing: 4
                Image { anchors.horizontalCenter: parent.horizontalCenter; width: 56; height: 56; sourceSize.width: 112; source: Sistem.kaynak("angora-simge.svg") }
                Item { width: 1; height: 6 }
                Text { anchors.horizontalCenter: parent.horizontalCenter; text: p.t("Dilinizi seçin"); color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 20; font.weight: Font.Bold }
            }
            Rectangle {
                id: dilKutu
                anchors.horizontalCenter: parent.horizontalCenter; y: 132
                width: parent.width - 120; height: parent.height - y - (ekranSatiri.visible ? 162 : 124)
                radius: 10; color: Tema.yuzey; border.color: Tema.cizgi; clip: true
                ListView {
                    id: dilListe
                    anchors.fill: parent; anchors.margins: 5
                    model: p.diller; boundsBehavior: Flickable.StopAtBounds; clip: true
                    C.ScrollBar.vertical: C.ScrollBar { }
                    // Klavye ve Sesli Anlatım: ↑/↓ dil seçer, Enter devam eder, Esc sesli ipucunu susturur
                    activeFocusOnTab: true
                    keyNavigationEnabled: true
                    Accessible.role: Accessible.List
                    Accessible.name: p.t("Dilinizi seçin")
                    onCurrentIndexChanged: if (activeFocus && currentIndex >= 0) p.dilSec(p.diller[currentIndex])
                    Keys.onReturnPressed: p.dilSecildi = true
                    Keys.onEnterPressed: p.dilSecildi = true
                    Keys.onEscapePressed: if (typeof Erisim !== "undefined") Erisim.sustur()
                    Component.onCompleted: Qt.callLater(function () { if (!p.dilSecildi) dilListe.forceActiveFocus() })
                    delegate: Rectangle {
                        required property var modelData
                        required property int index
                        focus: ListView.isCurrentItem
                        Accessible.role: Accessible.ListItem
                        Accessible.name: modelData.ad + ", " + modelData.alt
                        Accessible.selected: sec
                        Accessible.focusable: true
                        Accessible.onPressAction: p.dilSec(modelData)
                        border.width: activeFocus && dilListe.activeFocus ? 2 : 0; border.color: sec ? "white" : Tema.vurgu
                        width: dilListe.width; height: 38; radius: 7
                        readonly property bool sec: p.dil === modelData.deger
                        color: sec ? Tema.vurgu : dla.containsMouse ? Tema.uzerinde : "transparent"
                        Text { x: 14; anchors.verticalCenter: parent.verticalCenter; text: modelData.ad
                               color: parent.sec ? "white" : Tema.metin; font.family: Tema.yazi; font.pixelSize: 14; font.weight: Font.Medium }
                        Text { anchors.right: parent.right; anchors.rightMargin: 14; anchors.verticalCenter: parent.verticalCenter; text: modelData.alt
                               color: parent.sec ? "#D8FFFFFF" : Tema.metin3; font.family: Tema.yazi; font.pixelSize: 12 }
                        MouseArea { id: dla; anchors.fill: parent; hoverEnabled: true
                                    onClicked: p.dilSec(modelData); onDoubleClicked: { p.dilSec(modelData); p.dilSecildi = true } }
                    }
                }
            }
            Grid {
                anchors.horizontalCenter: parent.horizontalCenter; anchors.top: dilKutu.bottom; anchors.topMargin: 16
                columns: 3; columnSpacing: 12; rowSpacing: 10; verticalItemAlignment: Grid.AlignVCenter
                Simge { kod: Tema.i.klavye; boyut: 18; color: Tema.metin2 }
                Text { text: p.t("Klavye düzeni"); color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 13 }
                Secici {
                    width: 200; secenekler: p.duzenler
                    currentIndex: Math.max(0, p.duzenler.map(function (d) { return d.deger }).indexOf(p.klavye))
                    onActivated: (i) => { p.klavye = p.duzenler[i].deger; Kurulum.klavyeUygula(p.klavye) }
                }
                // Ekran çözünürlüğü (sanal makinelerde ve EDID'i okunamayan ekranlarda açılış çözünürlüğü küçük kalabiliyor)
                Simge { visible: ekranSatiri.visible; kod: Tema.i.ekran; boyut: 18; color: Tema.metin2 }
                Text { visible: ekranSatiri.visible; text: p.t("Ekran çözünürlüğü"); color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 13 }
                Secici {
                    id: ekranSatiri
                    visible: p.ekran !== null && p.ekran.cozunurlukler.length > 1
                    width: 200
                    secenekler: p.ekran ? p.ekran.cozunurlukler.map(function (c) {
                        return c.ad.replace("x", " × ") + (c.ad === p.ekran.tercih ? "  " + p.t("(önerilen)") : "") }) : []
                    currentIndex: p.ekran ? p.ekran.cozunurlukler.map(function (c) { return c.ad }).indexOf(p.ekran.gecerli) : -1
                    onActivated: (i) => p.cozunurlukSec(p.ekran.cozunurlukler[i])
                }
            }
            // Görünür ipucu (yanınızdaki gören biri için de): Sesli Anlatım kısayolu
            Row {
                anchors.left: parent.left; anchors.bottom: parent.bottom; anchors.margins: 24; spacing: 6
                visible: typeof Erisim !== "undefined" && Erisim.ekranOkuyucuVar
                Simge { kod: Tema.i.erisim; boyut: 15; color: Tema.metin2; anchors.verticalCenter: parent.verticalCenter }
                Text { text: p.t("Sesli Anlatım") + ": " + (typeof Erisim !== "undefined" ? Erisim.kisayollar.sesli : "")
                       color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 12; anchors.verticalCenter: parent.verticalCenter }
            }
            Dugme { anchors.right: parent.right; anchors.bottom: parent.bottom; anchors.margins: 20; birincil: true; yazi: p.t("Devam")
                    onTiklandi: p.dilSecildi = true }
        }

        // Yükleyici
        Item {
            anchors.fill: parent; visible: p.yukleyici
            Rectangle {
                id: kenar; width: 210; height: parent.height; color: Tema.kenarCubugu
                Column {
                    x: 22; y: 30; spacing: 14
                    Repeater {
                        model: p.adimlar
                        Row {
                            required property var modelData
                            required property int index
                            spacing: 10
                            Rectangle { width: 12; height: 12; radius: 6; anchors.verticalCenter: parent.verticalCenter
                                        color: index < p.adim ? Tema.metin3 : index === p.adim ? Tema.vurgu : "transparent"
                                        border.width: index > p.adim ? 1.5 : 0; border.color: Tema.metin3 }
                            Text { text: modelData[1]; font.family: Tema.yazi; font.pixelSize: 13; font.weight: index === p.adim ? Font.Bold : Font.Normal
                                   color: index === p.adim ? Tema.metin : index < p.adim ? Tema.metin2 : Tema.metin3 }
                        }
                    }
                }
                Image { anchors.bottom: parent.bottom; anchors.bottomMargin: 22; x: 22; width: 44; height: 44; sourceSize.width: 88
                        source: Sistem.kaynak("angora-simge.svg"); opacity: 0.85 }
                Rectangle { width: 1; height: parent.height; anchors.right: parent.right; color: Tema.cizgi }
            }
            Item {
                x: kenar.width; width: parent.width - x; height: parent.height - 64
                Image { anchors.right: parent.right; anchors.bottom: parent.bottom; anchors.margins: -40; width: 360; height: 360; sourceSize.width: 720
                        source: Sistem.kaynak("angora-simge.svg"); opacity: 0.05 }
                Text {
                    x: 36; y: 30
                    text: ({ giris: p.t("AngoraOS'u yükleyin"), lisans: p.t("Yazılım Lisans Sözleşmesi"), hedef: p.yenileKipi ? p.t("Hangi AngoraOS yeniden yüklensin?") : p.t("AngoraOS'u nereye yüklemek istiyorsunuz?"),
                             kurulum: p.hata ? p.t("Yükleme tamamlanamadı") : p.t("AngoraOS yükleniyor"), bitti: p.yenileKipi ? p.t("Yeniden yükleme tamamlandı") : p.t("Yükleme tamamlandı") })[p.ad]
                    color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 22; font.weight: Font.Bold
                }
                Item {
                    id: alan
                    x: 36; y: 78; width: parent.width - 72; height: parent.height - 94

                    // Giriş
                    Column {
                        visible: p.ad === "giris"; width: parent.width; spacing: 16
                        Text { visible: !(p.kurtarmaKipi && p.yenileKipi); width: parent.width; wrapMode: Text.WordWrap; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 14; lineHeight: 1.3
                               text: p.t("GIRIS") }
                        // Kurtarmada yeniden yükleme (macOS gibi): yüklenecek sürümün kartı, istenirse başka bir sürüm
                        SurumKarti { objectName: "surumKarti"; visible: p.kurtarmaKipi && p.yenileKipi; width: parent.width; ana: p }
                        Row { spacing: 10
                            Simge { kod: Kurulum.efi ? Tema.i.tik : Tema.i.bilgi; boyut: 16; color: Tema.metin2 }
                            Text { text: Kurulum.efi ? p.t("UEFI ile başlatıldı") : p.t("Eski BIOS kipinde başlatıldı"); color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 12 } }
                        Row { spacing: 10; visible: Sistem.durum.pil >= 0 && !Sistem.durum.sarj
                            Simge { kod: Tema.i.pil; boyut: 16; color: Tema.turuncu }
                            Text { text: p.t("Yükleme sırasında bilgisayarınızı güç kaynağına bağlamanız önerilir."); color: Tema.turuncu; font.family: Tema.yazi; font.pixelSize: 12 } }
                    }

                    // Lisans
                    Column {
                        visible: p.ad === "lisans"; width: parent.width; spacing: 12
                        Rectangle {
                            width: parent.width; height: alan.height - 50; radius: 8; color: Tema.yuzey; border.color: Tema.cizgi
                            Flickable {
                                anchors.fill: parent; anchors.margins: 14; clip: true; contentHeight: lisansMetni.height
                                C.ScrollBar.vertical: C.ScrollBar { }
                                Text {
                                    id: lisansMetni; width: parent.width - 10; wrapMode: Text.WordWrap; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 12; lineHeight: 1.3
                                    text: p.t("LISANS")
                                }
                            }
                        }
                        Row { spacing: 10
                            Anahtar { acik: p.lisansKabul; onDegisti: (x) => p.lisansKabul = x }
                            Text { anchors.verticalCenter: parent.verticalCenter; text: p.t("Lisans koşullarını okudum ve kabul ediyorum"); color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 13 } }
                    }

                    // Hedef disk
                    Column {
                        visible: p.ad === "hedef"; width: parent.width; spacing: 14
                        Text { width: parent.width; wrapMode: Text.WordWrap; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 13
                               text: p.kip === "yenile" ? p.t("Sistem dosyaları yenilenir. Dosyalarınız, hesaplarınız, uygulamalarınız ve ayarlarınız olduğu gibi kalır.")
                                     : p.kip === "yanina" ? p.t("AngoraOS, %1 ile yan yana kurulacak. Bilgisayar açılırken hangisinin başlayacağını seçebilirsiniz.", p.digerAd)
                                     : p.t("Seçtiğiniz disk tamamen silinip AngoraOS'a ayrılacak.") }
                        Flow {
                            width: parent.width; spacing: 14
                            Repeater {
                                model: p.hedefDiskler
                                Rectangle {
                                    required property var modelData
                                    readonly property bool sec: p.disk && p.disk.yol === modelData.yol
                                    width: 170; height: 150; radius: 12
                                    color: sec ? Tema.secimSoluk : dm.containsMouse ? Tema.uzerinde : Tema.yuzey
                                    border.width: sec ? 2 : 1; border.color: sec ? Tema.vurgu : Tema.cizgi
                                    Column {
                                        anchors.centerIn: parent; spacing: 4
                                        UygSimge { anchors.horizontalCenter: parent.horizontalCenter; boyut: 64
                                                   ad: Sistem.kaynakYolu(modelData.usb ? "servis/drive-removable-media.svg" : "servis/drive-harddisk.svg") }
                                        Text { anchors.horizontalCenter: parent.horizontalCenter; width: 150; horizontalAlignment: Text.AlignHCenter; elide: Text.ElideRight
                                               text: modelData.model; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 13; font.weight: Font.DemiBold }
                                        Text { anchors.horizontalCenter: parent.horizontalCenter; text: modelData.boyutYazi + " · " + modelData.tur; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 11 }
                                        Text { anchors.horizontalCenter: parent.horizontalCenter; text: modelData.dolu ? p.t("%1 bölüm içeriyor", modelData.bolumler.length) : p.t("Boş")
                                               color: modelData.dolu ? Tema.turuncu : Tema.metin3; font.family: Tema.yazi; font.pixelSize: 10 }
                                    }
                                    MouseArea { id: dm; anchors.fill: parent; hoverEnabled: true; onClicked: p.disk = modelData }
                                }
                            }
                        }
                        Text { visible: p.hedefDiskler.length === 0; color: Tema.kirmizi; font.family: Tema.yazi; font.pixelSize: 13
                               text: p.yenileKipi ? p.t("Kurulu bir AngoraOS bulunamadı.") : p.t("Yükleme için uygun disk bulunamadı (en az 16 GB gerekir).") }
                        // Yeniden yükleme: şifreli diskte disk parolası
                        Grup {
                            visible: p.yenileKipi && p.disk !== null && p.disk.sifreli
                            width: parent.width
                            Satir { simge: Tema.i.kilit; baslik: p.t("Disk parolası"); aciklama: p.t("Kurulu AngoraOS şifreli. Açılışta girdiğiniz parolayı yazın."); cizgi: false
                                    Alan { id: diskParola; width: 220; echoMode: TextInput.Password } }
                        }
                        // Intel RST / RAID kipindeki dizüstülerde iç disk görünmeyebilir
                        Text { visible: Kurulum.raid; width: parent.width; wrapMode: Text.WordWrap
                               text: p.t("Diskiniz listede yoksa: bilgisayarın BIOS ayarlarında depolama modunu (SATA Mode / RAID / VMD) “AHCI” yapıp yeniden deneyin.")
                               color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 12 }
                        // Windows ya da başka bir Linux bulunan diskte: yanına kur (varsayılan) ya da diski sil
                        Row {
                            visible: p.windowsVar
                            width: parent.width; spacing: 10
                            Repeater {
                                model: [["yanina", p.t("%1 ile yan yana kur", p.digerAd), p.t("%1 ve dosyaları kalır; açılışta hangisinin başlayacağını seçersiniz.", p.digerAd)],
                                        ["tum", p.t("Diski sil ve kur"), p.t("%1 ve tüm dosyalar silinir; disk tamamen AngoraOS'a ayrılır.", p.digerAd)]]
                                Rectangle {
                                    required property var modelData
                                    readonly property bool sec: p.kip === modelData[0]
                                    width: (parent.width - 10) / 2; height: 64; radius: 10
                                    color: sec ? Tema.secimSoluk : km.containsMouse ? Tema.uzerinde : Tema.yuzey
                                    border.width: sec ? 2 : 1; border.color: sec ? Tema.vurgu : Tema.cizgi
                                    Column { anchors.fill: parent; anchors.margins: 10; spacing: 3
                                        Text { width: parent.width; text: modelData[1]; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 13; font.weight: Font.DemiBold; elide: Text.ElideRight }
                                        Text { width: parent.width; text: modelData[2]; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 11; wrapMode: Text.WordWrap; maximumLineCount: 2; elide: Text.ElideRight } }
                                    MouseArea { id: km; anchors.fill: parent; hoverEnabled: true
                                                onClicked: { p.kip = modelData[0]; if (p.kip === "yanina" && p.yb === null) Kurulum.yaninaBilgi(p.disk.yol) } }
                                }
                            }
                        }
                        // Yanına kur: alan paylaştırma, macOS gibi sürüklenebilir bölücü (kurucu diğer sistemde en az 20 GB boş bırakır)
                        Column {
                            visible: p.kip === "yanina"; width: parent.width; spacing: 6
                            Text { visible: p.yb === null; text: p.t("%1 bölümü denetleniyor…", p.digerAd); color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 12 }
                            Text { visible: p.yb !== null && !p.yb.uygun; width: parent.width; wrapMode: Text.WordWrap
                                   text: p.yb && p.yb.neden ? p.t(p.yb.neden) : ""; color: Tema.kirmizi; font.family: Tema.yazi; font.pixelSize: 12 }
                            Item {
                                id: bolucu
                                visible: p.yb !== null && p.yb.uygun; width: parent.width; height: 58
                                activeFocusOnTab: true
                                readonly property real ek: p.yb && p.yb.uygun ? (p.yb.bosEk || 0) : 0
                                readonly property real toplam: p.yb && p.yb.uygun ? p.yb.boyut + ek : 1
                                readonly property real angora: p.ayir + ek     // diğer sistemden alınan + zaten boş olan alan
                                readonly property real cx: Math.round(width * (toplam - angora) / toplam)
                                function ayarla(bayt) {
                                    if (!p.yb || !p.yb.uygun) return
                                    p.ayir = Math.max(p.yb.enAz, Math.min(p.yb.enCok, Math.round((bayt - ek) / 1e9) * 1e9))
                                }
                                Keys.onLeftPressed: ayarla(angora + 1e9)
                                Keys.onRightPressed: ayarla(angora - 1e9)
                                Rectangle {   // diğer sistem
                                    width: Math.max(0, bolucu.cx - 4); height: parent.height; radius: 10
                                    color: Tema.yuzey; border.color: Tema.cizgi
                                    Column { anchors.centerIn: parent; spacing: 1; width: parent.width - 12
                                        Text { width: parent.width; horizontalAlignment: Text.AlignHCenter; elide: Text.ElideRight; text: p.digerAd
                                               color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 13; font.weight: Font.DemiBold }
                                        Text { width: parent.width; horizontalAlignment: Text.AlignHCenter; text: p.gb(bolucu.toplam - bolucu.angora)
                                               color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 11 } }
                                }
                                Rectangle {   // AngoraOS
                                    x: bolucu.cx + 4; width: Math.max(0, parent.width - x); height: parent.height; radius: 10
                                    color: Tema.vurgu
                                    Column { anchors.centerIn: parent; spacing: 1; width: parent.width - 12
                                        Text { width: parent.width; horizontalAlignment: Text.AlignHCenter; text: "AngoraOS"
                                               color: "white"; font.family: Tema.yazi; font.pixelSize: 13; font.weight: Font.DemiBold }
                                        Text { width: parent.width; horizontalAlignment: Text.AlignHCenter; text: p.gb(bolucu.angora)
                                               color: "#DDFFFFFF"; font.family: Tema.yazi; font.pixelSize: 11 } }
                                }
                                Rectangle {   // tutamak (şifreli Windows'ta alan sabit: Windows'ta ayrılan boşluk)
                                    visible: !(p.yb && p.yb.kilitli)
                                    x: bolucu.cx - 3; y: (parent.height - height) / 2; width: 6; height: 26; radius: 3
                                    color: bm.pressed || bm.containsMouse || bolucu.activeFocus ? Tema.vurgu : Tema.metin3
                                }
                                MouseArea {
                                    id: bm; anchors.fill: parent; hoverEnabled: true; preventStealing: true
                                    enabled: !(p.yb && p.yb.kilitli)
                                    cursorShape: Qt.SplitHCursor
                                    onPressed: (m) => { bolucu.forceActiveFocus(); bolucu.ayarla(bolucu.toplam * (1 - m.x / width)) }
                                    onPositionChanged: (m) => { if (pressed) bolucu.ayarla(bolucu.toplam * (1 - m.x / width)) }
                                }
                            }
                            Text { visible: p.yb !== null && p.yb.uygun; width: parent.width; horizontalAlignment: Text.AlignHCenter
                                   text: p.yb && p.yb.kilitli ? p.t("Windows sürücüsü şifreli (BitLocker): Windows'a ve şifrelemeye dokunulmaz, AngoraOS Windows'ta ayırdığınız boş alana kurulur.") : p.t("Bölücüyü sürükleyerek alanı paylaştırın."); color: Tema.metin3; font.family: Tema.yazi; font.pixelSize: 11 }
                        }
                        Rectangle {
                            visible: p.windowsVar && p.kip === "tum"
                            width: parent.width; height: 40; radius: 8; color: Tema.saydam(Tema.turuncu, 0.15)
                            Text { anchors.fill: parent; anchors.margins: 10; verticalAlignment: Text.AlignVCenter; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 12; wrapMode: Text.WordWrap
                                   text: p.t("Bu diskte %1 bulunuyor. Devam ederseniz %1 ve dosyaları silinecek.", p.digerAd) }
                        }
                        Grup {
                            visible: !p.yenileKipi
                            width: parent.width
                            Satir { simge: Tema.i.kilit; baslik: p.t("Diski şifrele"); aciklama: p.t("Açılışta parola sorulur. Bilgisayarınız çalınsa bile dosyalarınız okunamaz.")
                                    Anahtar { acik: p.sifrele; onDegisti: (x) => p.sifrele = x } }
                            Satir { visible: p.sifrele; baslik: p.t("Şifreleme parolası"); Alan { id: sifre1; width: 220; echoMode: TextInput.Password; placeholderText: p.t("En az 6 karakter") } }
                            Satir { visible: p.sifrele; baslik: p.t("Parolayı doğrula"); cizgi: false
                                    Alan { id: sifre2; width: 220; echoMode: TextInput.Password }
                                    Simge { visible: sifre2.text.length > 0; kod: sifre1.text === sifre2.text ? Tema.i.tik : Tema.i.kapat; boyut: 16
                                            color: sifre1.text === sifre2.text ? Tema.yesil : Tema.kirmizi } }
                        }
                        Text { visible: p.sifrele && !p.yenileKipi; width: parent.width; wrapMode: Text.WordWrap; color: Tema.kirmizi; font.family: Tema.yazi; font.pixelSize: 11
                               text: p.t("Bu parolayı unutursanız verilerinize ulaşmanın hiçbir yolu yoktur. Parola %1 klavye düzeniyle sorulur.", p.klavyeAdi) }
                    }

                    // Kurulum
                    Column {
                        visible: p.ad === "kurulum"; anchors.centerIn: parent; width: 440; spacing: 16
                        Image { anchors.horizontalCenter: parent.horizontalCenter; width: 110; height: 110; sourceSize.width: 220; source: Sistem.kaynak("angora-simge.svg")
                                SequentialAnimation on opacity { running: p.kuruluyor; loops: Animation.Infinite
                                    NumberAnimation { to: 0.6; duration: 1200; easing.type: Easing.InOutSine } NumberAnimation { to: 1; duration: 1200; easing.type: Easing.InOutSine } } }
                        Rectangle { width: parent.width; height: 8; radius: 4; color: Tema.yuzey2
                            Rectangle { height: parent.height; radius: 4; color: p.hata ? Tema.kirmizi : Tema.vurgu; width: parent.width * p.yuzde / 100
                                        Behavior on width { NumberAnimation { duration: 400 } } } }
                        Text { anchors.horizontalCenter: parent.horizontalCenter; width: parent.width; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.WordWrap
                               text: p.hata ? p.hata : p.durumMetni; color: p.hata ? Tema.kirmizi : Tema.metin2; font.family: Tema.yazi; font.pixelSize: 13 }
                        Text { visible: !p.hata && p.kurKalan !== ""; anchors.horizontalCenter: parent.horizontalCenter
                               text: p.t("Kalan süre: %1", p.kurKalan); color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 12 }
                        Text { visible: !p.hata; anchors.horizontalCenter: parent.horizontalCenter; text: p.t("Yükleme sürerken bilgisayarınızı kapatmayın."); color: Tema.metin3; font.family: Tema.yazi; font.pixelSize: 11 }
                        Dugme { visible: !!p.hata; anchors.horizontalCenter: parent.horizontalCenter; yazi: p.t("Yeniden Dene"); onTiklandi: p.baslat() }
                    }

                    // Bitti
                    Column {
                        visible: p.ad === "bitti"; anchors.centerIn: parent; spacing: 14
                        Rectangle { anchors.horizontalCenter: parent.horizontalCenter; width: 84; height: 84; radius: 42; color: Tema.yesil
                            Simge { anchors.centerIn: parent; kod: Tema.i.tik; boyut: 52; color: "white" } }
                        Text { anchors.horizontalCenter: parent.horizontalCenter; text: p.yenileKipi ? p.t("AngoraOS yeniden yüklendi; dosyalarınız yerinde.") : p.t("AngoraOS bilgisayarınıza yüklendi."); color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 15 }
                        Text { anchors.horizontalCenter: parent.horizontalCenter
                               text: Kurulum.kurtarma ? p.t("Bilgisayar %1 saniye içinde yeniden başlatılacak.", Math.max(0, p.geriSayim)) : p.t("Kurulum belleğini çıkarın ve yeniden başlatın.")
                               color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 13 }
                    }
                }
            }

            // Alt çubuk
            Item {
                x: kenar.width; anchors.bottom: parent.bottom; width: parent.width - x; height: 64
                Rectangle { width: parent.width; height: 1; color: Tema.cizgi }
                Row {
                    anchors.right: parent.right; anchors.rightMargin: 24; anchors.verticalCenter: parent.verticalCenter; spacing: 10
                    Dugme { visible: p.adim > 0 && p.ad !== "kurulum" && p.ad !== "bitti"; yazi: p.t("Geri"); onTiklandi: { if (p.yenileKipi && p.ad === "hedef") p.yukleyici = false; else p.adim-- } }
                    Dugme { visible: p.ad !== "kurulum"; birincil: true; etkin: p.devamEdebilir
                            yazi: p.ad === "hedef" ? (p.yenileKipi ? p.t("Yeniden Yükle") : p.t("Yükle")) : p.ad === "bitti" ? p.t("Yeniden Başlat") : p.t("Devam"); onTiklandi: p.ileri() }
                }
                Dugme { visible: p.ad === "giris"; anchors.left: parent.left; anchors.leftMargin: 24; anchors.verticalCenter: parent.verticalCenter
                        yazi: p.t("Geri Dön"); onTiklandi: p.yukleyici = false }
                // Hedef diskte: elle bölümlemek / diski incelemek için Disk İzlencesi (kapanınca liste yenilenir)
                Dugme { visible: p.ad === "hedef"; anchors.left: parent.left; anchors.leftMargin: 24; anchors.verticalCenter: parent.verticalCenter
                        yazi: p.t("Disk İzlencesi"); onTiklandi: Kurulum.diskIzlencesiAc() }
            }
        }
    }
    }

    function secenegiAc() {
        var s = secenekModel[secenekler.secili]
        if (!s) return
        if (s.id === "yukle" || s.id === "yenile") {
            yenileKipi = s.id === "yenile"
            // Kurtarmada macOS gibi sürüm kartıyla başlar (Giriş → Lisans → Disk → Yükleme); kurulum ortamında
            // yeniden yüklemede lisans zaten kabul edilmişti: doğrudan disk seçimine geçilir
            p.adim = yenileKipi && !kurtarmaKipi ? 2 : 0; p.yukleyici = true
            if (yenileKipi) Kurulum.diskleriOku()
        }
        else if (["zaman", "izlence", "dosya", "donanim", "gelismis"].indexOf(s.id) >= 0) aracAc(s.id)
        else if (s.id === "yardim") Kurtarma.yardimAc()
        else if (s.id === "dene") Qt.exit(3)
        else if (s.id === "yedek") yedekAc()
        else if (s.id === "terminal") kurtarmaTerminali()
        else Kurulum.diskIzlencesiAc()
    }

    Iletisim { id: iletisim; parent: pencere }
    AcilirMenu { id: cubukMenu; parent: p.contentItem }
}
