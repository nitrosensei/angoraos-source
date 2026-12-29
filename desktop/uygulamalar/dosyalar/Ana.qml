import QtQuick
import QtQuick.Controls.Basic as C
import Angora

// Dosyalar (Finder benzeri): kenar çubuğu, simge/liste görünümü, sürükle-bırak, sağ tık menüsü,
// kes/kopyala/yapıştır, çöp, arama, yol çubuğu, Bilgi Al ve Hızlı Bakış (boşluk tuşu).
Pencere {
    id: p
    title: baslikYazi()
    width: 1000; height: 640
    minimumWidth: 420
    kenarCubuguVar: true
    kenarGenislik: 212

    readonly property string copDizini: Dosya.ev(".local/share/Trash/files")
    property string dizin: Dosya.ev("")
    property var gecmis: []
    property var ileriler: []
    property var ogeler: []
    property var secili: ({})
    property int sonTik: -1
    // Görünüm: simge (izgara) / liste / sütun / galeri — Finder'daki dört görünüm (Ctrl+1…4)
    readonly property string gorunumTuru: ["izgara", "liste", "sutun", "galeri"].indexOf(Sistem.ayarlar.dosyalar_gorunum) >= 0 ? Sistem.ayarlar.dosyalar_gorunum : "izgara"
    readonly property bool izgara: gorunumTuru === "izgara"
    // Sanal konumlar: Son Kullanılanlar (son://) ve renk etiketleri (etiket://Kırmızı)
    readonly property bool sanal: dizin.indexOf("son://") === 0 || dizin.indexOf("etiket://") === 0
    readonly property var etiketler: [["Kırmızı", "#FF3B30"], ["Turuncu", "#FF9500"], ["Sarı", "#FFCC00"], ["Yeşil", "#34C759"],
                                      ["Mavi", "#007AFF"], ["Mor", "#AF52DE"], ["Gri", "#8E8E93"]]
    function etiketRengi(ad) { for (var i = 0; i < etiketler.length; i++) if (etiketler[i][0] === ad) return etiketler[i][1]; return Tema.metin3 }
    property var agKonumlari: Dosya.agKonumlari()
    // Uzun kopyalama/taşıma işleri: kimlik → {baslik, oran, ayrinti}
    property var islemler: ({})
    readonly property var islemListesi: Object.keys(islemler).map(function (k) { return Object.assign({ kimlik: k }, islemler[k]) })
    property bool gizli: Sistem.ayarlar.dosyalar_gizli === true
    property string siralama: Sistem.ayarlar.dosyalar_sirala || "ad"
    property string arama: ""
    property bool aramaDerin: false
    property var suruculer: Dosya.suruculer()
    property bool copBos: Dosya.copBosMu()
    readonly property bool copta: dizin === copDizini
    // Telefonlar ve fotoğraf makineleri (angora/telefon_arka.py; aygıtları angora-telefon servisi tanır)
    readonly property var tel: Dosya.telefon
    readonly property var aygitlar: tel ? tel.aygitlar : []
    property string aygitKimlik: ""                // Aygıt sayfası açıkken telefonun kimliği
    property string baglanan: ""                   // bağlanmakta olan aygıt (gio mount)
    property string bekleyenAlt: ""                // bağlanınca açılacak alt klasör (DCIM)
    property string iceBekleyen: ""                // bağlanınca içe aktarma açılacak aygıt
    readonly property var aygit: { for (var i = 0; i < aygitlar.length; i++) if (aygitlar[i].kimlik === aygitKimlik) return aygitlar[i]; return null }
    readonly property var buradakiKonum: konumBul(dizin)
    property string baglananDisk: ""               // bağlanmakta olan disk bölümü (parola sorulabilir)
    readonly property var tasinabilirler: suruculer.filter(function (d) { return d.tasinabilir })
    readonly property var dahililer: suruculer.filter(function (d) { return !d.tasinabilir })

    // Dizin bir telefonun bağlı konumunun içindeyse {aygit, konum}
    function konumBul(d) {
        for (var i = 0; i < aygitlar.length; i++) {
            var k = aygitlar[i].konumlar || []
            for (var j = 0; j < k.length; j++)
                if (k[j].yol && (d === k[j].yol || d.indexOf(k[j].yol + "/") === 0)) return { aygit: aygitlar[i], konum: k[j] }
        }
        return null
    }
    function aygitAc(kimlik) {
        if (aramaDerin || arama) { arama = ""; aramaDerin = false; aramaAlani.text = "" }
        if (aygitKimlik !== kimlik) { gecmis = gecmis.concat([dizin]); ileriler = [] }
        aygitKimlik = kimlik; secili = ({})
    }
    function konumaGoz(a, k) {
        if (k.bagli && k.yol) { git(k.alt && Dosya.varMi(k.yol + "/" + k.alt) ? k.yol + "/" + k.alt : k.yol); return }
        baglanan = a.kimlik; bekleyenAlt = k.alt || ""
        tel.bagla(a.kimlik, k.uri)
    }
    function iceAktarAc(kimlik) {
        var a = tel.aygit(kimlik)
        if (!a.kimlik) return
        if (a.durum !== "hazir") { aygitAc(kimlik); return }
        var bagsiz = (a.konumlar || []).filter(function (k) { return k.tur !== "belge" && !k.bagli })
        if (bagsiz.length) { iceBekleyen = kimlik; baglanan = kimlik; tel.bagla(kimlik, bagsiz[0].uri); return }
        iceAktarma.ac(a)
    }
    function aygitCikar(kimlik) {
        if (buradakiKonum && buradakiKonum.aygit.kimlik === kimlik) git(Dosya.ev(""))
        tel.cikar(kimlik)
    }
    // Bildirimden: "Dosyalar'da Göster" → aygıt sayfası, "Fotoğrafları İçe Aktar" → içe aktarma
    function aygitIstegi(a) { if (a[0] === "--ice-aktar") iceAktarAc(a[1]); else aygitAc(a[1]) }

    function baslikYazi() {
        if (aramaDerin) return "Arama: " + arama
        if (aygit) return aygit.ad
        if (buradakiKonum && dizin === buradakiKonum.konum.yol) return buradakiKonum.aygit.ad
        if (copta) return "Çöp Sepeti"
        if (dizin === "son://") return "Son Kullanılanlar"
        if (dizin.indexOf("etiket://") === 0) return dizin.substring(9)
        if (dizin === Dosya.ev("")) return Sistem.durum.tamAd || "Ev"
        if (dizin === "/") return "Bilgisayar"
        for (var i = 0; i < agKonumlari.length; i++) if (agKonumlari[i].yol === dizin) return agKonumlari[i].ad
        return dizin.split("/").pop()
    }
    function yenile() {
        if (aramaDerin) { ogeler = Dosya.ara(sanal ? Dosya.ev("") : dizin, arama); return }
        if (dizin === "son://") ogeler = Dosya.sonKullanilanlar()
        else if (dizin.indexOf("etiket://") === 0) ogeler = Dosya.etiketliler(dizin.substring(9))
        else ogeler = Dosya.liste(dizin, gizli, siralama)
        copBos = Dosya.copBosMu()
        if (sutunG) sutunG.yenile()
    }
    function git(d, gecmiseYazma) {
        if (!d) return
        d = String(d)
        if (d.indexOf("file://") === 0) d = decodeURIComponent(d.substring(7))   // xdg-open ve bildirimler adresi kodlu verir: %C4%B0ndirilenler
        if (d === "cop:///") d = copDizini
        if (d.length > 1 && d.endsWith("/") && d.indexOf("://") < 0) d = d.slice(0, -1)
        var sanalHedef = d.indexOf("son://") === 0 || d.indexOf("etiket://") === 0
        if (!sanalHedef && !Dosya.varMi(d)) { iletisim.bilgi("Klasör bulunamadı", "“" + d + "” açılamıyor."); return }
        if (!gecmiseYazma && (d !== dizin || aygitKimlik)) { gecmis = gecmis.concat([dizin]); ileriler = [] }
        dizin = d; secili = ({}); arama = ""; aramaDerin = false; aramaAlani.text = ""; aygitKimlik = ""
        yenile()
        gorunum.konumaGit(0)
    }
    function geri() { if (!gecmis.length) return; ileriler = ileriler.concat([dizin]); var d = gecmis[gecmis.length - 1]; gecmis = gecmis.slice(0, -1); git(d, true) }
    function ileri() { if (!ileriler.length) return; gecmis = gecmis.concat([dizin]); var d = ileriler[ileriler.length - 1]; ileriler = ileriler.slice(0, -1); git(d, true) }
    function yukari() { if (dizin !== "/") git(Dosya.ust(dizin)) }
    // Menü çubuğu (kabuk): klavye kısayollarıyla aynı işler
    menuler: {
        var sel = p.seciliOgeler(), tek = sel.length === 1, var_ = sel.length > 0
        return [
            { baslik: "Dosya", ogeler: [
                { yazi: "Yeni Pencere", kisayol: "Ctrl+N", eylem: function () { Sistem.calistir(["angora-dosyalar", p.dizin]) } },
                { yazi: "Yeni Klasör", kisayol: "Ctrl+Shift+N", devre: p.copta || p.sanal, eylem: function () { p.adlandir(Dosya.yeniKlasor(p.dizin)) } },
                { ayrac: true },
                { yazi: "Aç", kisayol: "Ctrl+↓", devre: !var_, eylem: function () { p.seciliOgeler().forEach(p.ac) } },
                { yazi: "Bilgi Al", kisayol: "Ctrl+I", devre: !var_, eylem: function () { bilgiPaneli.goster(p.seciliOgeler()[0].yol) } },
                { yazi: "Yeniden Adlandır", kisayol: "F2", devre: !tek, eylem: function () { p.adlandir(p.seciliOgeler()[0].yol) } },
                { yazi: "Çoğalt", kisayol: "Ctrl+D", devre: !var_ || p.copta, eylem: function () { var s = p.seciliOgeler(); Dosya.tasi(p.seciliYollar(), p.sanal || p.aramaDerin ? Dosya.ust(s[0].yol) : p.dizin, true) } },
                { yazi: "Hızlı Bakış", kisayol: "Boşluk", devre: !var_, eylem: function () { hizli.goster(p.seciliOgeler()[0]) } },
                { ayrac: true },
                { yazi: "Çöp Sepetine Taşı", kisayol: "Ctrl+⌫", devre: !var_ || p.copta, eylem: function () { p.cope(p.seciliYollar()) } },
                { yazi: "Çöp Sepetini Boşalt…", kisayol: "Ctrl+Shift+⌫", eylem: function () { p.copuBosaltSor() } },
                { ayrac: true },
                { yazi: "Pencereyi Kapat", kisayol: "Ctrl+W", eylem: function () { p.close() } }] },
            { baslik: "Düzen", ogeler: [
                { yazi: "Kes", kisayol: "Ctrl+X", devre: !var_, eylem: function () { Dosya.panoya(p.seciliYollar(), true) } },
                { yazi: "Kopyala", kisayol: "Ctrl+C", devre: !var_, eylem: function () { Dosya.panoya(p.seciliYollar(), false) } },
                { yazi: "Yapıştır", kisayol: "Ctrl+V", devre: p.copta || p.sanal, eylem: function () { Dosya.yapistir(p.dizin) } },
                { yazi: "Tümünü Seç", kisayol: "Ctrl+A", eylem: function () { p.tumunuSec() } },
                { ayrac: true },
                { yazi: "Bul", kisayol: "Ctrl+F", eylem: function () { aramaAlani.forceActiveFocus() } }] },
            { baslik: "Görünüm", ogeler: [
                { yazi: "Simge Olarak", kisayol: "Ctrl+1", tik: p.gorunumTuru === "izgara", eylem: function () { p.ayarla("dosyalar_gorunum", "izgara") } },
                { yazi: "Liste Olarak", kisayol: "Ctrl+2", tik: p.gorunumTuru === "liste", eylem: function () { p.ayarla("dosyalar_gorunum", "liste") } },
                { yazi: "Sütun Olarak", kisayol: "Ctrl+3", tik: p.gorunumTuru === "sutun", eylem: function () { p.ayarla("dosyalar_gorunum", "sutun") } },
                { yazi: "Galeri Olarak", kisayol: "Ctrl+4", tik: p.gorunumTuru === "galeri", eylem: function () { p.ayarla("dosyalar_gorunum", "galeri") } },
                { ayrac: true },
                { yazi: p.gizli ? "Gizli Dosyaları Gizle" : "Gizli Dosyaları Göster", kisayol: "Ctrl+H", eylem: function () { p.ayarla("dosyalar_gizli", !p.gizli) } }] },
            { baslik: "Git", ogeler: [
                { yazi: "Geri", kisayol: "Alt+←", devre: !p.gecmis.length, eylem: function () { p.geri() } },
                { yazi: "İleri", kisayol: "Alt+→", devre: !p.ileriler.length, eylem: function () { p.ileri() } },
                { yazi: "Üst Klasör", kisayol: "Ctrl+↑", devre: p.dizin === "/", eylem: function () { p.yukari() } },
                { ayrac: true },
                { yazi: "Son Kullanılanlar", kisayol: "Ctrl+Shift+F", eylem: function () { p.git("son://") } },
                { yazi: "Ev", eylem: function () { p.git(Dosya.ev("")) } },
                { yazi: "Belgeler", eylem: function () { p.git(Dosya.ev("Belgeler")) } },
                { yazi: "İndirilenler", eylem: function () { p.git(Dosya.ev("İndirilenler")) } },
                { ayrac: true },
                { yazi: "Klasöre Git…", kisayol: "Ctrl+L", eylem: function () { gorunum.yolSor() } },
                { yazi: "Sunucuya Bağlan…", kisayol: "Ctrl+K", eylem: function () { sunucu.ac() } }] }
        ]
    }
    function ac(o) { if (o.klasor) git(o.yol); else Dosya.ac(o.yol) }
    function seciliYollar() { var l = []; for (var k in secili) if (secili[k]) l.push(k); return l }
    function seciliOgeler() { return gorunenler.filter(function (o) { return !!secili[o.yol] }) }
    function tek(yol) { var s = {}; s[yol] = true; secili = s }
    function tikla(i, m) {
        var o = gorunenler[i]
        if (m & Qt.ShiftModifier && sonTik >= 0) {
            var s = (m & Qt.ControlModifier) ? Object.assign({}, secili) : {}
            for (var j = Math.min(i, sonTik); j <= Math.max(i, sonTik); j++) s[gorunenler[j].yol] = true
            secili = s
        } else if (m & Qt.ControlModifier) { var t = Object.assign({}, secili); t[o.yol] = !t[o.yol]; secili = t; sonTik = i }
        else { tek(o.yol); sonTik = i }
    }
    readonly property var gorunenler: arama && !aramaDerin
        ? ogeler.filter(function (o) { return o.ad.toLocaleLowerCase("tr").indexOf(arama.toLocaleLowerCase("tr")) >= 0 }) : ogeler

    function adlandir(yol) {
        if (!yol) return
        tek(yol)
        var ad = yol.split("/").pop()
        iletisim.soru("Yeniden adlandır", "", "Adlandır", function (yeni) { var y = Dosya.yenidenAdlandir(yol, yeni); Qt.callLater(function () { p.yenile(); p.tek(y) }) }, { alan: true, varsayilan: ad, adSec: !Dosya.klasorMu(yol) })
    }
    function cope(yollar) {
        if (!yollar.length) return
        if (copta) kaliciSor(yollar)
        else Dosya.copeTasi(yollar)
    }
    function kaliciSor(yollar) {
        iletisim.soru(yollar.length === 1 ? "“" + yollar[0].split("/").pop() + "” kalıcı olarak silinsin mi?" : yollar.length + " öğe kalıcı olarak silinsin mi?",
                      "Bu işlem geri alınamaz.", "Sil", function () { Dosya.kaliciSil(yollar) }, { tehlike: true })
    }
    function copuBosaltSor() {
        iletisim.soru("Çöp Sepeti boşaltılsın mı?", "Çöp Sepeti'ndeki tüm öğeler kalıcı olarak silinir.", "Çöp Sepetini Boşalt", function () { Dosya.copuBosalt() }, { tehlike: true })
    }
    function ayarla(a, d) { Sistem.ayarla(a, d) }

    Component.onCompleted: {
        var a = Uyg.argumanlar
        if (a.length > 1 && (a[0] === "--aygit" || a[0] === "--ice-aktar")) { yenile(); aygitIstegi(a) }
        else if (a.length && a[0] === "--bilgi" && a.length > 1) { git(Dosya.ust(a[1])); tek(a[1]); Qt.callLater(function () { bilgiPaneli.goster(a[1]) }) }
        else if (a.length) git(a[0], true)
        else yenile()
    }
    Connections { target: Uyg
        function onIstendi(a) {
            if (a.length > 1 && (a[0] === "--aygit" || a[0] === "--ice-aktar")) p.aygitIstegi(a)
            else if (a.length && a[0] === "--bilgi" && a.length > 1) { p.git(Dosya.ust(a[1])); p.tek(a[1]); bilgiPaneli.goster(a[1]) }
            else if (a.length) p.git(a[0])
        } }
    Connections { target: Dosya
        function onDegisti(d) { if (d === p.dizin || p.copta || p.sanal || d.indexOf(p.dizin) === 0 || (p.gorunumTuru === "sutun" && p.dizin.indexOf(d) === 0)) p.yenile(); p.copBos = Dosya.copBosMu() }
        function onIslemBitti(tur, basari, ileti) {
            if (tur === "bagla" || tur === "cikar") { p.suruculer = Dosya.suruculer(); p.agKonumlari = Dosya.agKonumlari() }
            if (tur === "cikar" && !Dosya.varMi(p.dizin)) p.git(Dosya.ev(""), true)
            if (tur === "bagla") {                 // parola girilip disk bağlanınca kendiliğinden açılır
                var yeni = p.suruculer.filter(function (d) { return d.aygit === p.baglananDisk && d.bagli })[0]
                p.baglananDisk = ""
                if (basari && yeni) p.git(yeni.bagli)
            }
            if (!basari && ileti && tur !== "cop")
                iletisim.bilgi({ kopya: "Kopyalanamadı", tasi: "Taşınamadı", sil: "Silinemedi", zip: "Sıkıştırılamadı", klasor: "Klasör oluşturulamadı",
                                 belge: "Belge oluşturulamadı", ad: "Yeniden adlandırılamadı", etiket: "Etiket eklenemedi",
                                 cikar: "Çıkarılamadı", bagla: "Disk açılamadı" }[tur] || "İşlem tamamlanamadı", ileti)
            if (tur === "zip" && basari && ileti) Qt.callLater(function () { p.tek(ileti) })
            p.yenile()
        }
        function onIslemIlerleme(kimlik, d) {
            var x = Object.assign({}, p.islemler)
            if (d.bitti) delete x[kimlik]; else x[kimlik] = d
            p.islemler = x
        }
        // Çöp Sepeti olmayan konum (FAT bellek, ağ paylaşımı): macOS gibi hemen silmeyi önerir
        function onCopaTasinamadi(yollar) {
            iletisim.soru(yollar.length === 1 ? "“" + yollar[0].split("/").pop() + "” Çöp Sepeti'ne taşınamıyor" : yollar.length + " öğe Çöp Sepeti'ne taşınamıyor",
                          "Bu konumda Çöp Sepeti yok. Hemen silinsin mi? Bu işlem geri alınamaz.", "Hemen Sil",
                          function () { Dosya.kaliciSil(yollar) }, { tehlike: true })
        }
        function onSunucuSonucu(basari, ileti, yol) {
            sunucu.bekliyor = false
            p.agKonumlari = Dosya.agKonumlari()
            if (basari) { sunucu.close(); if (yol) p.git(yol); return }
            if (ileti === "parola") { sunucu.parolaGerek = true; sunucu.hata = sunucu.kullanici.text ? "Kullanıcı adı ya da parola yanlış." : "Bu sunucu için kullanıcı adı ve parola gerekiyor." }
            else sunucu.hata = ileti
        } }
    Connections { target: p.tel
        function onBaglandi(kimlik, yol) {
            p.baglanan = ""
            if (p.iceBekleyen === kimlik) { p.iceBekleyen = ""; Qt.callLater(function () { p.iceAktarAc(kimlik) }); return }
            p.git(p.bekleyenAlt && Dosya.varMi(yol + "/" + p.bekleyenAlt) ? yol + "/" + p.bekleyenAlt : yol)
        }
        function onIslemBitti(tur, basari, ileti) {
            if (tur === "bagla") { p.baglanan = ""; p.iceBekleyen = "" }
            if (!basari && ileti && tur !== "bt") iletisim.bilgi(tur === "cikar" ? "Aygıt çıkarılamadı" : "Telefon açılamadı", ileti)
        }
        function onAygitlarDegisti() {
            if (p.aygitKimlik && !p.aygit) p.aygitKimlik = ""            // kablo çekildi
            if (p.dizin.indexOf("/gvfs/") >= 0 && !Dosya.varMi(p.dizin)) p.git(Dosya.ev(""), true)
        } }
    onGizliChanged: yenile()
    onSiralamaChanged: yenile()
    Timer { interval: 4000; running: p.active; repeat: true; triggeredOnStart: true; onTriggered: { p.suruculer = Dosya.suruculer(); p.agKonumlari = Dosya.agKonumlari() } }

    // ── Araç çubuğu ────────────────────────────────────────────
    solAraclar: [
        SimgeDugme { kod: Tema.i.geri; etkin: p.gecmis.length > 0; onTiklandi: p.geri() },
        SimgeDugme { kod: Tema.i.ileri; etkin: p.ileriler.length > 0; onTiklandi: p.ileri() }
    ]
    araclar: [
        Row {
            spacing: 0
            visible: p.width >= 720        // dar pencerede tek düğme (aşağıda) görünüm menüsünü açar
            SimgeDugme { kod: Tema.i.izgara; secili: p.gorunumTuru === "izgara"; onTiklandi: p.ayarla("dosyalar_gorunum", "izgara") }
            SimgeDugme { kod: 0xF0572; secili: p.gorunumTuru === "liste"; onTiklandi: p.ayarla("dosyalar_gorunum", "liste") }      // view-list
            SimgeDugme { kod: 0xF056D; secili: p.gorunumTuru === "sutun"; onTiklandi: p.ayarla("dosyalar_gorunum", "sutun") }      // view-column
            SimgeDugme { kod: 0xF1888; secili: p.gorunumTuru === "galeri"; onTiklandi: p.ayarla("dosyalar_gorunum", "galeri") }    // view-gallery
        },
        SimgeDugme { visible: p.width < 720
                     kod: ({ izgara: Tema.i.izgara, liste: 0xF0572, sutun: 0xF056D, galeri: 0xF1888 })[p.gorunumTuru] || Tema.i.izgara
                     ipucu: "Görünüm"
                     onTiklandi: { var q = mapToItem(null, 0, height + 4); menu.goster(q.x, q.y, [
                         { yazi: "Simgeler", tik: p.gorunumTuru === "izgara", eylem: function () { p.ayarla("dosyalar_gorunum", "izgara") } },
                         { yazi: "Liste", tik: p.gorunumTuru === "liste", eylem: function () { p.ayarla("dosyalar_gorunum", "liste") } },
                         { yazi: "Sütunlar", tik: p.gorunumTuru === "sutun", eylem: function () { p.ayarla("dosyalar_gorunum", "sutun") } },
                         { yazi: "Galeri", tik: p.gorunumTuru === "galeri", eylem: function () { p.ayarla("dosyalar_gorunum", "galeri") } }]) } },
        SimgeDugme { kod: Tema.i.sirala; onTiklandi: { var q = mapToItem(null, 0, height + 4); p.siralamaMenusu(q.x, q.y) } },
        SimgeDugme { visible: p.width >= 600; kod: Tema.i.paylas;etkin: p.seciliYollar().length > 0 && !p.copta
                     onTiklandi: { var q = mapToItem(null, 0, height + 4); p.paylasMenusu(p.seciliYollar(), q.x, q.y) } },
        SimgeDugme { visible: p.width >= 600; kod: 0xF04F9;etkin: p.seciliYollar().length > 0 && !p.copta     // tag: renk etiketi
                     onTiklandi: { var q = mapToItem(null, 0, height + 4); menu.goster(q.x, q.y, p.etiketMenusu(p.seciliYollar())) } },
        SimgeDugme { kod: Tema.i.arti; etkin: !p.copta && !p.aygit && !p.sanal; onTiklandi: p.adlandir(Dosya.yeniKlasor(p.dizin)) },
        SimgeDugme { visible: p.copta; kod: Tema.i.cop; etkin: !p.copBos; onTiklandi: p.copuBosaltSor() },
        Alan {
            id: aramaAlani
            width: Math.max(110, Math.min(190, p.width - (p._kenarYan ? p.kenarGenislik : 0) - 500)); simge: Tema.i.ara; placeholderText: p.sanal ? "Ev klasöründe ara" : "Ara"
            onTextChanged: { p.arama = text; if (!text) { p.aramaDerin = false; p.yenile() } }
            onAccepted: if (text.trim()) { p.aramaDerin = true; p.yenile() }
            Keys.onEscapePressed: { text = ""; gorunum.forceActiveFocus() }
        }
    ]

    function siralamaMenusu(x, y) {
        menu.goster(x, y, [
            { yazi: "Ad", tik: siralama === "ad", eylem: function () { p.ayarla("dosyalar_sirala", "ad") } },
            { yazi: "Değiştirilme Tarihi", tik: siralama === "tarih", eylem: function () { p.ayarla("dosyalar_sirala", "tarih") } },
            { yazi: "Boyut", tik: siralama === "boyut", eylem: function () { p.ayarla("dosyalar_sirala", "boyut") } },
            { yazi: "Tür", tik: siralama === "tur", eylem: function () { p.ayarla("dosyalar_sirala", "tur") } },
            { ayrac: true },
            { yazi: "Gizli Dosyaları Göster", tik: gizli, kisayol: "Ctrl+H", eylem: function () { p.ayarla("dosyalar_gizli", !gizli) } }
        ])
    }
    // Paylaş: NitroDrop ile yakındaki aygıtlar (angora-drop hizmeti; hizmet kapalıysa açıklama gösterilir)
    function nitroDropHedefleri(yollar) {
        var drop = Dosya.drop, l = []
        if (!drop || !drop.hazir) return [{ yazi: "NitroDrop kapalı — Ayarlar'dan açın", eylem: function () { Sistem.ayarlariAc("nitrodrop") } }]
        var cl = drop.cihazlar, dr = drop.durum || {}
        // iPhone bağlantısı isteğe bağlıysa (Wi-Fi internet de bu kartta) menü açılınca 2 dakikalığına açılır
        if (dr.apple === true && dr.apple_istege_bagli === true) drop.appleAra(120)
        for (var c = 0; c < cl.length; c++) (function (h) {
            l.push({ yazi: h.ad, simge: h.logo || 0, uygSimge: h.logo ? "" : h.logoYol, eylem: function () { drop.gonder(h.kimlik, yollar) } }) })(cl[c])
        if (dr.apple === true && dr.apple_durum !== "ready" && dr.kart_uygun === true)
            l.push({ yazi: "iPhone ve Mac aranıyor… menüyü az sonra yeniden açın", devre: true })
        if (l.length === 0) l.push({ yazi: "Yakınlarda aygıt bulunamadı", devre: true })
        return l
    }
    function paylasMenusu(yollar, x, y) {
        menu.goster(x, y, [{ yazi: "NitroDrop", simge: Tema.i.paylas, alt: nitroDropHedefleri(yollar) },
                           { ayrac: true },
                           { yazi: "Yolu Kopyala", simge: Tema.i.kopyala, eylem: function () { Sistem.panoyaYaz(yollar.join("\n")) } }])
    }
    // Renk etiketleri: hepsinde varsa tik; tıklayınca ekler/kaldırır
    function etiketMenusu(yollar) {
        var ogeler = ogeler_(yollar), l = []
        for (var i = 0; i < etiketler.length; i++) (function (e) {
            var hepsinde = ogeler.length > 0 && ogeler.every(function (o) { return (o.etiketler || []).indexOf(e[0]) >= 0 })
            l.push({ yazi: e[0], simge: 0xF04F9, renk: e[1], tik: hepsinde, eylem: function () { Dosya.etiketle(yollar, e[0], !hepsinde) } })
        })(etiketler[i])
        return l
    }
    function ogeler_(yollar) { return ogeler.filter(function (o) { return yollar.indexOf(o.yol) >= 0 }) }

    // ── Kenar çubuğu ───────────────────────────────────────────
    kenarIcerik: [
        Flickable {
            anchors.fill: parent; anchors.margins: 8
            contentHeight: kenarSutun.height; clip: true
            Column {
                id: kenarSutun
                width: parent.width; spacing: 1
                component KenarBaslik: Text { leftPadding: 10; topPadding: 12; bottomPadding: 4; color: Tema.metin3; font.family: Tema.yazi; font.pixelSize: 11; font.weight: Font.DemiBold }
                component KenarOge: Rectangle {
                    id: ko
                    property string yazi; property string uyg; property string hedef; property bool cikarilabilir: false
                    property var tikla: null           // hedefe gitmek yerine (aygıtlar)
                    property var menuFn: null
                    property bool uyari: false
                    property int kod: 0                // Favoriler: Finder gibi tek renkli simge (simge temasına bağlı değil)
                    property string nokta: ""          // Etiketler: renkli yuvarlak
                    signal cikar()
                    property bool sec: p.dizin === hedef && !p.aramaDerin && !p.aygitKimlik
                    width: parent.width; height: 28; radius: 6
                    color: sec ? Tema.secimSoluk : km.containsMouse || da.containsDrag ? Tema.uzerinde : "transparent"
                    UygSimge { x: 8; anchors.verticalCenter: parent.verticalCenter; boyut: 18; ad: ko.kod || ko.nokta ? "" : ko.uyg; visible: !ko.kod && !ko.nokta }
                    Simge { x: 8; width: 18; anchors.verticalCenter: parent.verticalCenter; boyut: 17; kod: ko.kod; visible: ko.kod !== 0; color: Tema.vurgu }
                    Rectangle { visible: ko.nokta !== ""; x: 12; width: 11; height: 11; radius: 5.5; anchors.verticalCenter: parent.verticalCenter; color: ko.nokta || "transparent" }
                    Rectangle { visible: ko.uyari; width: 7; height: 7; radius: 3.5; color: Tema.turuncu; x: parent.width - 14; anchors.verticalCenter: parent.verticalCenter }
                    Text { x: 34; width: parent.width - 34 - (ko.cikarilabilir || ko.uyari ? 26 : 8); anchors.verticalCenter: parent.verticalCenter; text: ko.yazi; elide: Text.ElideRight
                           color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 13 }
                    MouseArea { id: km; anchors.fill: parent; hoverEnabled: true; acceptedButtons: Qt.LeftButton | Qt.RightButton
                                onClicked: (m) => { var q = mapToItem(null, m.x, m.y)
                                    if (m.button === Qt.RightButton) { if (ko.menuFn) ko.menuFn(q.x, q.y); else p.kenarMenusu(ko, q.x, q.y) }
                                    else if (ko.tikla) ko.tikla(); else p.git(ko.hedef) } }
                    SimgeDugme { visible: ko.cikarilabilir; kod: 0xF01EA; anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; width: 24; height: 24; onTiklandi: ko.cikar() }
                    DropArea { id: da; anchors.fill: parent; enabled: ko.hedef !== "" && ko.hedef !== "son://"
                               onEntered: (d) => d.accept(d.proposedAction)
                               onDropped: (d) => { if (!d.hasUrls) return
                                   if (ko.hedef === p.copDizini) Dosya.copeTasi(d.urls)
                                   else if (ko.hedef.indexOf("etiket://") === 0) Dosya.etiketle(d.urls, ko.hedef.substring(9), true)   // Finder: etikete bırakınca etiketlenir
                                   else Dosya.tasi(d.urls, ko.hedef, d.proposedAction === Qt.CopyAction)
                                   d.acceptProposedAction() } }
                }
                KenarBaslik { text: "Favoriler" }
                KenarOge { yazi: "Son Kullanılanlar"; kod: 0xF0150; hedef: "son://" }      // clock-outline
                KenarOge { yazi: "Masaüstü"; uyg: "user-desktop"; kod: 0xF0379; hedef: Dosya.ev("Masaüstü") }
                KenarOge { yazi: Sistem.durum.kullanici || "Ev"; uyg: "user-home"; kod: Tema.i.ev; hedef: Dosya.ev("") }
                KenarOge { yazi: "Belgeler"; uyg: "folder-documents"; kod: Tema.i.belge; hedef: Dosya.ev("Belgeler") }
                KenarOge { yazi: "İndirilenler"; uyg: "folder-download"; kod: Tema.i.indir; hedef: Dosya.ev("İndirilenler") }
                KenarOge { yazi: "Resimler"; uyg: "folder-pictures"; kod: Tema.i.resim; hedef: Dosya.ev("Resimler") }
                KenarOge { yazi: "Müzik"; uyg: "folder-music"; kod: Tema.i.muzik; hedef: Dosya.ev("Müzik") }
                KenarOge { yazi: "Videolar"; uyg: "folder-videos"; kod: Tema.i.video; hedef: Dosya.ev("Videolar") }
                // Aygıtlar: telefonlar, fotoğraf makineleri, USB bellekler (takılınca görünür)
                KenarBaslik { text: "Aygıtlar"; visible: p.aygitlar.length + p.tasinabilirler.length > 0 }
                Repeater {
                    model: p.aygitlar
                    KenarOge {
                        required property var modelData
                        readonly property var ilkKonum: (modelData.konumlar || []).filter(function (k) { return k.bagli && k.yol })[0] || null
                        yazi: modelData.ad
                        uyg: modelData.simge
                        hedef: ilkKonum ? ilkKonum.yol : ""
                        sec: p.aygitKimlik === modelData.kimlik || (!p.aygitKimlik && !p.aramaDerin && !!p.buradakiKonum && p.buradakiKonum.aygit.kimlik === modelData.kimlik)
                        uyari: modelData.durum !== "hazir"
                        cikarilabilir: !!ilkKonum
                        tikla: function () { p.aygitAc(modelData.kimlik) }
                        menuFn: function (x, y) { p.aygitMenusu(modelData, x, y) }
                        onCikar: p.aygitCikar(modelData.kimlik)
                    }
                }
                Repeater {
                    model: p.tasinabilirler
                    KenarOge {
                        required property var modelData
                        yazi: modelData.ad
                        uyg: (p.tel ? p.tel.simgeDizini + "disk.svg|" : "") + "drive-removable-media-usb|drive-removable-media"
                        hedef: modelData.bagli
                        cikarilabilir: !!modelData.bagli
                        onCikar: Dosya.cikar(modelData.aygit)
                        tikla: modelData.bagli ? null : function () { p.diskBagla(modelData.aygit) }
                        menuFn: function (x, y) { p.diskMenusu(modelData, x, y) }
                    }
                }
                KenarBaslik { text: "Konumlar" }
                KenarOge { yazi: "Bilgisayar"; uyg: "computer"; hedef: "/" }
                Repeater {
                    model: p.dahililer
                    KenarOge {
                        required property var modelData
                        yazi: modelData.ad
                        uyg: (p.tel ? p.tel.simgeDizini + "dahili-disk.svg|" : "") + "drive-harddisk"
                        hedef: modelData.bagli
                        tikla: modelData.bagli ? null : function () { p.diskBagla(modelData.aygit) }
                        menuFn: function (x, y) { p.diskMenusu(modelData, x, y) }
                    }
                }
                // Ağ: bağlı sunucu paylaşımları (gvfs) ve Sunucuya Bağlan (Ctrl+K)
                Repeater {
                    model: p.agKonumlari
                    KenarOge {
                        required property var modelData
                        yazi: modelData.ad; kod: 0xF0870; hedef: modelData.yol      // folder-network
                        cikarilabilir: true
                        onCikar: { if (p.dizin.indexOf(modelData.yol) === 0) p.git(Dosya.ev(""), true); Dosya.agKonumunuAyir(modelData.yol) }
                    }
                }
                KenarOge { yazi: "Sunucuya Bağlan…"; kod: 0xF048D; tikla: function () { sunucu.ac() } }      // server-network
                KenarOge { yazi: "Çöp Sepeti"; uyg: p.copBos ? "user-trash" : "user-trash-full|user-trash"; hedef: p.copDizini }
                KenarBaslik { text: "Etiketler" }
                Repeater {
                    model: p.etiketler
                    KenarOge { required property var modelData; yazi: modelData[0]; nokta: modelData[1]; hedef: "etiket://" + modelData[0] }
                }
            }
        }
    ]

    function aygitMenusu(a, x, y) {
        var l = [{ yazi: "Aç", eylem: function () { p.aygitAc(a.kimlik) } }]
        if (a.durum === "hazir") l.push({ yazi: "Fotoğrafları İçe Aktar…", simge: 0xF02EF, eylem: function () { p.iceAktarAc(a.kimlik) } })
        if ((a.konumlar || []).some(function (k) { return k.bagli })) l.push({ ayrac: true }, { yazi: "Çıkar", simge: 0xF01EA, eylem: function () { p.aygitCikar(a.kimlik) } })
        menu.goster(x, y, l)
    }
    function diskBagla(aygit) {
        if (p.baglananDisk) return              // parola penceresi zaten açık
        p.baglananDisk = aygit
        Dosya.bagla(aygit)
    }
    function diskMenusu(d, x, y) {
        if (!d.bagli) { menu.goster(x, y, [{ yazi: "Diski Bağla", devre: p.baglananDisk !== "", eylem: function () { p.diskBagla(d.aygit) } }]); return }
        var l = [{ yazi: "Aç", eylem: function () { p.git(d.bagli) } },
                 { yazi: "Terminalde Aç", simge: Tema.i.terminal, eylem: function () { Dosya.terminaldeAc(d.bagli) } },
                 { yazi: "Bilgi Al", simge: Tema.i.bilgi, eylem: function () { bilgiPaneli.goster(d.bagli) } }]
        // Sistemin kendi bağladığı bölümler (fstab: /home gibi) buradan ayrılmaz
        if (/^\/(run\/)?media\//.test(d.bagli)) l.push({ ayrac: true }, { yazi: "Diski Ayır", simge: 0xF01EA, eylem: function () { Dosya.cikar(d.aygit) } })
        menu.goster(x, y, l)
    }
    function kenarMenusu(ko, x, y) {
        if (!ko.hedef) return
        if (ko.hedef.indexOf("://") > 0) { menu.goster(x, y, [{ yazi: "Aç", eylem: function () { p.git(ko.hedef) } }]); return }
        if (ko.hedef === copDizini) menu.goster(x, y, [{ yazi: "Çöp Sepetini Boşalt", tehlike: true, devre: copBos, eylem: copuBosaltSor }])
        else menu.goster(x, y, [{ yazi: "Aç", eylem: function () { p.git(ko.hedef) } },
                                { yazi: "Terminalde Aç", simge: Tema.i.terminal, eylem: function () { Dosya.terminaldeAc(ko.hedef) } },
                                { yazi: "Bilgi Al", simge: Tema.i.bilgi, eylem: function () { bilgiPaneli.goster(ko.hedef) } }])
    }

    // ── İçerik ─────────────────────────────────────────────────
    function zeminMenusu(x, y) {
        if (copta) { menu.goster(x, y, [{ yazi: "Çöp Sepetini Boşalt", tehlike: true, devre: copBos, eylem: copuBosaltSor }]); return }
        var gorunumAlt = [{ yazi: "Simgeler", kisayol: "Ctrl+1", tik: gorunumTuru === "izgara", eylem: function () { p.ayarla("dosyalar_gorunum", "izgara") } },
                          { yazi: "Liste", kisayol: "Ctrl+2", tik: gorunumTuru === "liste", eylem: function () { p.ayarla("dosyalar_gorunum", "liste") } },
                          { yazi: "Sütunlar", kisayol: "Ctrl+3", tik: gorunumTuru === "sutun", eylem: function () { p.ayarla("dosyalar_gorunum", "sutun") } },
                          { yazi: "Galeri", kisayol: "Ctrl+4", tik: gorunumTuru === "galeri", eylem: function () { p.ayarla("dosyalar_gorunum", "galeri") } }]
        if (sanal) { menu.goster(x, y, [{ yazi: "Görünüm", alt: gorunumAlt }, { yazi: "Tümünü Seç", kisayol: "Ctrl+A", eylem: tumunuSec }]); return }
        var sablon = [{ yazi: "Boş Metin Belgesi", uygSimge: "text-x-generic", eylem: function () { p.adlandir(Dosya.yeniBelge(p.dizin, "")) } }]
        var sl = Dosya.sablonlar()
        for (var i = 0; i < sl.length; i++) (function (s) { sablon.push({ yazi: s.ad, uygSimge: s.simge, eylem: function () { p.adlandir(Dosya.yeniBelge(p.dizin, s.yol)) } }) })(sl[i])
        menu.goster(x, y, [
            { yazi: "Yeni Klasör", simge: Tema.i.klasor, kisayol: "Ctrl+Shift+N", eylem: function () { p.adlandir(Dosya.yeniKlasor(p.dizin)) } },
            { yazi: "Yeni Belge", simge: Tema.i.dosya, alt: sablon },
            { ayrac: true },
            { yazi: "Yapıştır", simge: Tema.i.yapistir, kisayol: "Ctrl+V", devre: !Dosya.panoDolu(), eylem: function () { Dosya.yapistir(p.dizin) } },
            { yazi: "Tümünü Seç", kisayol: "Ctrl+A", eylem: tumunuSec },
            { ayrac: true },
            { yazi: "Görünüm", alt: gorunumAlt },
            { yazi: "Sırala", simge: Tema.i.sirala, alt: [
                { yazi: "Ad", tik: siralama === "ad", eylem: function () { p.ayarla("dosyalar_sirala", "ad") } },
                { yazi: "Değiştirilme Tarihi", tik: siralama === "tarih", eylem: function () { p.ayarla("dosyalar_sirala", "tarih") } },
                { yazi: "Boyut", tik: siralama === "boyut", eylem: function () { p.ayarla("dosyalar_sirala", "boyut") } },
                { yazi: "Tür", tik: siralama === "tur", eylem: function () { p.ayarla("dosyalar_sirala", "tur") } }] },
            { yazi: "Gizli Dosyaları Göster", tik: gizli, kisayol: "Ctrl+H", eylem: function () { p.ayarla("dosyalar_gizli", !gizli) } },
            { ayrac: true },
            { yazi: "Terminalde Aç", simge: Tema.i.terminal, eylem: function () { Dosya.terminaldeAc(p.dizin) } },
            { yazi: "Bilgi Al", simge: Tema.i.bilgi, kisayol: "Ctrl+I", eylem: function () { bilgiPaneli.goster(p.dizin) } }
        ])
    }
    function ogeMenusu(o, x, y) {
        if (!secili[o.yol]) tek(o.yol)
        var yollar = seciliYollar()
        if (copta) {
            menu.goster(x, y, [{ yazi: "Geri Yükle", simge: Tema.i.geri, eylem: function () { Dosya.copuGeriYukle(yollar); Qt.callLater(p.yenile) } },
                               { ayrac: true },
                               { yazi: "Kalıcı Olarak Sil", simge: Tema.i.cop, tehlike: true, eylem: function () { p.kaliciSor(yollar) } }])
            return
        }
        var birlikte = []
        if (!o.klasor) {
            var l = Dosya.birlikteAc(o.yol)
            for (var i = 0; i < l.length; i++) (function (u) { birlikte.push({ yazi: u.ad, uygSimge: u.simge, eylem: function () { Dosya.uygulamaylaAc(u.id, o.yol) } }) })(l[i])
        }
        var arsiv = /zip|tar|rar|7z|compressed/.test(o.mime)
        var liste = [
            { yazi: "Aç", eylem: function () { p.ac(o) } },
            { yazi: "Birlikte Aç", alt: birlikte, devre: birlikte.length === 0 }
        ]
        if (aramaDerin || sanal) liste.push({ yazi: "Bulunduğu Klasörü Göster", simge: Tema.i.klasor, eylem: function () { var y = o.yol; p.git(Dosya.ust(y)); p.tek(y) } })
        var burasi = aramaDerin || sanal ? Dosya.ust(o.yol) : p.dizin      // sanal konumda (Son Kullanılanlar) öğenin kendi klasörü
        liste.push({ ayrac: true },
            { yazi: "Kopyala", simge: Tema.i.kopyala, kisayol: "Ctrl+C", eylem: function () { Dosya.panoya(yollar, false) } },
            { yazi: "Kes", simge: Tema.i.kes, kisayol: "Ctrl+X", eylem: function () { Dosya.panoya(yollar, true) } },
            { yazi: "Çoğalt", kisayol: "Ctrl+D", eylem: function () { Dosya.tasi(yollar, burasi, true) } },
            { yazi: "Yeniden Adlandır", simge: Tema.i.duzenle, kisayol: "F2", devre: yollar.length > 1, eylem: function () { p.adlandir(o.yol) } },
            { yazi: "Sıkıştır", simge: Tema.i.zip, eylem: function () { Dosya.sikistir(yollar, burasi) } },
            { yazi: "Etiketler", simge: 0xF04F9, alt: etiketMenusu(yollar) })
        // NitroDrop: yakındaki aygıtlar angora-drop hizmetinden (Dosya.drop); hizmet kapalıysa Ayarlar'a yönlendirir
        liste.push({ yazi: "Paylaş", simge: Tema.i.paylas, alt: [{ yazi: "NitroDrop", simge: Tema.i.paylas, alt: nitroDropHedefleri(yollar) },
                                                                  { yazi: "Yolu Kopyala", simge: Tema.i.kopyala, eylem: function () { Sistem.panoyaYaz(yollar.join("\n")) } }] })
        if (arsiv) liste.push({ yazi: "Buraya Çıkar", simge: Tema.i.zip, eylem: function () { Dosya.arsiviAc(o.yol) } })
        if (o.klasor) liste.push({ yazi: "Terminalde Aç", simge: Tema.i.terminal, eylem: function () { Dosya.terminaldeAc(o.yol) } })
        if (o.resim) liste.push({ yazi: "Masaüstü Resmi Yap", simge: Tema.i.resim, eylem: function () { Sistem.ayarla("duvar", o.yol) } })
        liste.push({ yazi: "Masaüstüne Kısayol Ekle", simge: Tema.i.masaustu, eylem: function () { Dosya.kisayolOlustur(yollar, Dosya.ev("Masaüstü")) } })
        liste.push({ yazi: "Hızlı Bakış", simge: Tema.i.gozat, kisayol: "Boşluk", eylem: function () { hizli.goster(o) } })
        liste.push({ yazi: "Bilgi Al", simge: Tema.i.bilgi, kisayol: "Ctrl+I", eylem: function () { bilgiPaneli.goster(o.yol) } })
        liste.push({ ayrac: true })
        liste.push({ yazi: "Çöp Sepetine Taşı", simge: Tema.i.cop, tehlike: true, kisayol: "Del", eylem: function () { Dosya.copeTasi(yollar) } })
        menu.goster(x, y, liste)
    }
    // Ok tuşlarıyla gezinme (Finder gibi): simgelerde satır/sütun, listede yukarı/aşağı, sütunlarda sol = üst klasör, sağ = içine gir
    function komsuSec(d) {
        var n = gorunenler.length
        if (!n) return
        var i = sonTik >= 0 && sonTik < n && secili[gorunenler[sonTik].yol] ? Math.max(0, Math.min(n - 1, sonTik + d)) : (d > 0 ? 0 : n - 1)
        tek(gorunenler[i].yol); sonTik = i
        izgaraG.positionViewAtIndex(i, GridView.Contain); listeG.positionViewAtIndex(i, ListView.Contain); galeriSerit.positionViewAtIndex(i, ListView.Contain)
        if (hizli.acik) hizli.o = gorunenler[i]
    }
    function okTusu(k) {
        if (gorunumTuru === "sutun" && k === Qt.Key_Left) { if (!sanal && dizin !== "/") { var d = dizin; git(Dosya.ust(d)); tek(d) } return }
        if (gorunumTuru === "sutun" && k === Qt.Key_Right) { var s = seciliOgeler(); if (s.length === 1 && s[0].klasor) git(s[0].yol); return }
        var kolon = izgara ? Math.max(1, Math.floor(izgaraG.width / izgaraG.cellWidth)) : 1
        if (k === Qt.Key_Up) komsuSec(-kolon)
        else if (k === Qt.Key_Down) komsuSec(kolon)
        else if (izgara && k === Qt.Key_Left) komsuSec(-1)
        else if (izgara && k === Qt.Key_Right) komsuSec(1)
    }
    function tumunuSec() { var s = {}; for (var j = 0; j < gorunenler.length; j++) s[gorunenler[j].yol] = true; secili = s }

    AygitSayfasi {
        anchors.fill: parent; anchors.bottomMargin: 26
        visible: !!p.aygit
        aygit: p.aygit || ({})
        baglaniyor: p.baglanan !== "" && p.baglanan === p.aygitKimlik
        onGozat: (k) => p.konumaGoz(p.aygit, k)
        onIceAktar: p.iceAktarAc(p.aygitKimlik)
        onCikar: p.aygitCikar(p.aygitKimlik)
    }
    Item {
        id: gorunum
        anchors.fill: parent
        anchors.bottomMargin: 26
        visible: !p.aygit
        focus: true
        function konumaGit(i) { izgaraG.positionViewAtBeginning(); listeG.positionViewAtBeginning(); galeriSerit.positionViewAtBeginning() }

        Keys.onPressed: (e) => {
            var ctrl = e.modifiers & Qt.ControlModifier, sel = p.seciliOgeler()
            var shift = e.modifiers & Qt.ShiftModifier
            if (e.key === Qt.Key_Return || e.key === Qt.Key_Enter) { if (sel.length) sel.forEach(p.ac) }
            else if (ctrl && shift && (e.key === Qt.Key_Backspace || e.key === Qt.Key_Delete)) p.copuBosaltSor()      // macOS: ⇧⌘⌫
            else if (ctrl && e.key === Qt.Key_Backspace) p.cope(p.seciliYollar())                                     // macOS: ⌘⌫
            else if (ctrl && e.key === Qt.Key_Down) { if (sel.length) sel.forEach(p.ac) }
            else if (ctrl && e.key === Qt.Key_Up) p.yukari()
            else if (ctrl && e.key === Qt.Key_D) { if (sel.length && !p.copta) Dosya.tasi(p.seciliYollar(), p.sanal || p.aramaDerin ? Dosya.ust(sel[0].yol) : p.dizin, true) }
            else if (ctrl && e.key === Qt.Key_K) sunucu.ac()
            else if (ctrl && e.key === Qt.Key_3) p.ayarla("dosyalar_gorunum", "sutun")
            else if (ctrl && e.key === Qt.Key_4) p.ayarla("dosyalar_gorunum", "galeri")
            else if (ctrl && shift && e.key === Qt.Key_F) p.git("son://")
            else if (p.gorunumTuru === "galeri" && !ctrl && (e.key === Qt.Key_Left || e.key === Qt.Key_Right)) p.komsuSec(e.key === Qt.Key_Left ? -1 : 1)
            else if (!ctrl && !(e.modifiers & Qt.AltModifier) && (e.key === Qt.Key_Up || e.key === Qt.Key_Down || e.key === Qt.Key_Left || e.key === Qt.Key_Right))
                p.okTusu(e.key)
            else if (e.key === Qt.Key_Backspace || (e.key === Qt.Key_Up && e.modifiers & Qt.AltModifier)) p.yukari()
            else if (e.key === Qt.Key_Left && e.modifiers & Qt.AltModifier) p.geri()
            else if (e.key === Qt.Key_Right && e.modifiers & Qt.AltModifier) p.ileri()
            else if (e.key === Qt.Key_Delete) { if (e.modifiers & Qt.ShiftModifier) p.kaliciSor(p.seciliYollar()); else p.cope(p.seciliYollar()) }
            else if (e.key === Qt.Key_F2) { if (sel.length === 1) p.adlandir(sel[0].yol) }
            else if (e.key === Qt.Key_Space) { if (sel.length) hizli.acik ? hizli.close() : hizli.goster(sel[0]) }
            else if (ctrl && e.key === Qt.Key_A) p.tumunuSec()
            else if (ctrl && e.key === Qt.Key_C) Dosya.panoya(p.seciliYollar(), false)
            else if (ctrl && e.key === Qt.Key_X) Dosya.panoya(p.seciliYollar(), true)
            else if (ctrl && e.key === Qt.Key_V) Dosya.yapistir(p.dizin)
            else if (ctrl && e.key === Qt.Key_H) p.ayarla("dosyalar_gizli", !p.gizli)
            else if (ctrl && e.key === Qt.Key_I) { if (sel.length) bilgiPaneli.goster(sel[0].yol) }
            else if (ctrl && e.key === Qt.Key_F) aramaAlani.forceActiveFocus()
            else if (ctrl && e.key === Qt.Key_L) yolSor()
            else if (ctrl && e.modifiers & Qt.ShiftModifier && e.key === Qt.Key_N) p.adlandir(Dosya.yeniKlasor(p.dizin))
            else if (ctrl && e.key === Qt.Key_1) p.ayarla("dosyalar_gorunum", "izgara")
            else if (ctrl && e.key === Qt.Key_2) p.ayarla("dosyalar_gorunum", "liste")
            else if (ctrl && e.key === Qt.Key_W) p.close()
            else if (ctrl && e.key === Qt.Key_N) Sistem.calistir(["angora-dosyalar", p.dizin])
            else if (!ctrl && e.text && e.text.trim()) {  // yazınca o harfle başlayan öğeye atla
                var h = e.text.toLocaleLowerCase("tr")
                for (var i = 0; i < p.gorunenler.length; i++) if (p.gorunenler[i].ad.toLocaleLowerCase("tr").indexOf(h) === 0) { p.tek(p.gorunenler[i].yol); p.sonTik = i; izgaraG.positionViewAtIndex(i, GridView.Contain); listeG.positionViewAtIndex(i, ListView.Contain); break }
            } else return
            e.accepted = true
        }
        function yolSor() { iletisim.soru("Klasöre git", "", "Git", function (y) { p.git(y.replace(/^~/, Dosya.ev(""))) }, { alan: true, varsayilan: p.dizin }) }

        // Boş alan
        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.LeftButton | Qt.RightButton
            onPressed: { gorunum.forceActiveFocus(); p.secili = ({}) }
            onClicked: (m) => { if (m.button === Qt.RightButton) { var q = mapToItem(null, m.x, m.y); p.zeminMenusu(q.x, q.y) } }
        }
        DropArea {
            anchors.fill: parent
            onEntered: (d) => d.accept(d.proposedAction)
            onDropped: (d) => { if (!d.hasUrls || p.copta || p.sanal) return; Dosya.tasi(d.urls, p.dizin, d.proposedAction === Qt.CopyAction); d.acceptProposedAction() }
        }

        // Ortak öğe davranışı
        component OgeFare: MouseArea {
            id: of
            property var oge
            property int sira
            property Item suruklenen
            property bool tekTikAc: false        // sütun görünümü: klasöre tek tıkla girilir
            anchors.fill: parent
            acceptedButtons: Qt.LeftButton | Qt.RightButton
            drag.target: suruklenen
            onPressed: (m) => { gorunum.forceActiveFocus(); if (!p.secili[oge.yol] || m.modifiers & (Qt.ControlModifier | Qt.ShiftModifier)) p.tikla(sira, m.modifiers) }
            onClicked: (m) => { if (m.button === Qt.RightButton) { var q = mapToItem(null, m.x, m.y); p.ogeMenusu(oge, q.x, q.y) }
                                else if (!(m.modifiers & (Qt.ControlModifier | Qt.ShiftModifier))) {
                                    if (tekTikAc && oge.klasor) { p.git(oge.yol); return }
                                    p.tek(oge.yol); p.sonTik = sira; if (hizli.acik) hizli.o = oge } }
            onDoubleClicked: (m) => { if (m.button === Qt.LeftButton) p.ac(oge) }
        }

        // Simge görünümü
        GridView {
            id: izgaraG
            visible: p.izgara
            anchors.fill: parent; anchors.margins: 10
            clip: true
            cellWidth: Math.floor(width / Math.max(1, Math.floor(width / 112))); cellHeight: 112
            model: p.izgara ? p.gorunenler : []
            boundsBehavior: Flickable.StopAtBounds
            C.ScrollBar.vertical: C.ScrollBar { }
            delegate: Item {
                id: hucre
                required property var modelData
                required property int index
                readonly property bool sec: !!p.secili[modelData.yol]
                width: izgaraG.cellWidth; height: izgaraG.cellHeight
                Drag.active: fare.drag.active
                Drag.dragType: Drag.Automatic
                Drag.supportedActions: Qt.MoveAction | Qt.CopyAction
                Drag.mimeData: { "text/uri-list": p.seciliYollar().map(function (y) { return Dosya.url(y) }).join("\r\n") }
                Rectangle { x: (parent.width - 72) / 2; y: 2; width: 72; height: 66; radius: 8
                            color: hucre.sec ? Tema.uzerinde : dh.containsDrag ? Tema.secimSoluk : "transparent" }
                UygSimge { x: (parent.width - 56) / 2; y: 7; boyut: 56; ad: hucre.modelData.resim ? hucre.modelData.yol : hucre.modelData.simge
                           opacity: hucre.modelData.gizli ? 0.55 : 1 }
                Rectangle { anchors.horizontalCenter: parent.horizontalCenter; y: 71; width: Math.min(ad.implicitWidth + 10, parent.width - 4); height: ad.height + 2; radius: 4
                            color: hucre.sec ? Tema.vurgu : "transparent" }
                Text { id: ad; anchors.horizontalCenter: parent.horizontalCenter; y: 72; width: parent.width - 10
                       text: hucre.modelData.ad; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.Wrap; maximumLineCount: 2; elide: Text.ElideMiddle
                       color: hucre.sec ? "white" : Tema.metin; font.family: Tema.yazi; font.pixelSize: 12 }
                EtiketNoktalari { anchors.horizontalCenter: parent.horizontalCenter; y: Math.min(parent.height - 10, ad.y + ad.height + 3); liste: hucre.modelData.etiketler || [] }
                OgeFare { id: fare; oge: hucre.modelData; sira: hucre.index; suruklenen: hayalet }
                DropArea { id: dh; anchors.fill: parent; enabled: hucre.modelData.klasor && !hucre.sec
                           onEntered: (d) => d.accept(d.proposedAction)
                           onDropped: (d) => { if (d.hasUrls) { Dosya.tasi(d.urls, hucre.modelData.yol, d.proposedAction === Qt.CopyAction); d.acceptProposedAction() } } }
            }
        }

        // Liste görünümü
        Item {
            visible: p.gorunumTuru === "liste"
            anchors.fill: parent
            readonly property real k1: width - 360
            Row {
                id: basliklar
                x: 12; height: 26; width: parent.width - 24
                Repeater {
                    model: [["Ad", "ad", parent.parent.k1 - 12], ["Değiştirilme", "tarih", 150], ["Boyut", "boyut", 90], ["Tür", "tur", 120]]
                    Item { required property var modelData; width: modelData[2]; height: 26
                        Text { x: 6; anchors.verticalCenter: parent.verticalCenter; text: modelData[0] + (p.siralama === modelData[1] ? "  ▾" : "")
                               color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 11; font.weight: Font.DemiBold }
                        MouseArea { anchors.fill: parent; onClicked: p.ayarla("dosyalar_sirala", modelData[1]) } }
                }
            }
            Rectangle { y: 26; width: parent.width; height: 1; color: Tema.cizgi }
            ListView {
                id: listeG
                anchors.fill: parent; anchors.topMargin: 28; anchors.leftMargin: 8; anchors.rightMargin: 8
                clip: true
                model: p.gorunumTuru === "liste" ? p.gorunenler : []
                boundsBehavior: Flickable.StopAtBounds
                C.ScrollBar.vertical: C.ScrollBar { }
                delegate: Rectangle {
                    id: satir
                    required property var modelData
                    required property int index
                    readonly property bool sec: !!p.secili[modelData.yol]
                    width: listeG.width; height: 26; radius: 5
                    color: sec ? Tema.vurgu : dl.containsDrag ? Tema.secimSoluk : index % 2 ? Tema.saydam(Tema.metin, 0.03) : "transparent"
                    Drag.active: lf.drag.active
                    Drag.dragType: Drag.Automatic
                    Drag.supportedActions: Qt.MoveAction | Qt.CopyAction
                    Drag.mimeData: { "text/uri-list": p.seciliYollar().map(function (y) { return Dosya.url(y) }).join("\r\n") }
                    Row {
                        x: 4; height: parent.height
                        Item { width: basliklar.children[0] ? basliklar.children[0].width : 200; height: parent.height
                            UygSimge { x: 2; anchors.verticalCenter: parent.verticalCenter; boyut: 18; ad: satir.modelData.simge }
                            EtiketNoktalari { id: ln; anchors.right: parent.right; anchors.rightMargin: 8; anchors.verticalCenter: parent.verticalCenter; liste: satir.modelData.etiketler || [] }
                            Text { x: 28; width: parent.width - 34 - ln.width; anchors.verticalCenter: parent.verticalCenter; text: satir.modelData.ad; elide: Text.ElideMiddle
                                   color: satir.sec ? "white" : Tema.metin; font.family: Tema.yazi; font.pixelSize: 13 } }
                        Text { width: 150; anchors.verticalCenter: parent.verticalCenter; text: satir.modelData.tarihYazi; color: satir.sec ? "white" : Tema.metin2; font.family: Tema.yazi; font.pixelSize: 12 }
                        Text { width: 90; anchors.verticalCenter: parent.verticalCenter; text: satir.modelData.boyutYazi; color: satir.sec ? "white" : Tema.metin2; font.family: Tema.yazi; font.pixelSize: 12 }
                        Text { width: 120; anchors.verticalCenter: parent.verticalCenter; text: satir.modelData.tur; elide: Text.ElideRight; color: satir.sec ? "white" : Tema.metin2; font.family: Tema.yazi; font.pixelSize: 12 }
                    }
                    OgeFare { id: lf; oge: satir.modelData; sira: satir.index; suruklenen: hayalet }
                    DropArea { id: dl; anchors.fill: parent; enabled: satir.modelData.klasor && !satir.sec
                               onEntered: (d) => d.accept(d.proposedAction)
                               onDropped: (d) => { if (d.hasUrls) { Dosya.tasi(d.urls, satir.modelData.yol, d.proposedAction === Qt.CopyAction); d.acceptProposedAction() } } }
                }
            }
        }
        Item { id: hayalet; width: 1; height: 1 }
        component EtiketNoktalari: Row {
            property var liste: []
            spacing: -3
            Repeater { model: parent.liste
                Rectangle { required property var modelData; width: 10; height: 10; radius: 5; color: p.etiketRengi(modelData); border.width: 1; border.color: Tema.zemin } }
        }

        // Sütun görünümü (Finder): kökten bulunulan klasöre kadar her klasör bir sütun, en sağda seçili dosyanın önizlemesi.
        // Klasöre tek tık içine girer; üst sütunlarda yol üstündeki klasör vurgulu kalır; ← üst klasör, → içine gir.
        ListView {
            id: sutunG
            visible: p.gorunumTuru === "sutun"
            anchors.fill: parent
            orientation: ListView.Horizontal
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            C.ScrollBar.horizontal: C.ScrollBar { }
            property var zincir: []
            function yenile() {
                if (p.gorunumTuru !== "sutun") { if (zincir.length) zincir = []; return }
                var l = []
                if (!p.sanal && !p.aramaDerin && !p.copta) {
                    var ev = Dosya.ev(""), bk = p.buradakiKonum
                    var kok = bk ? bk.konum.yol : p.dizin.indexOf(ev) === 0 ? ev : "/"
                    var parca = p.dizin.substring(kok.length).split("/").filter(function (x) { return x })
                    var y = kok
                    l.push(y)
                    for (var i = 0; i < parca.length; i++) { y = (y === "/" ? "" : y) + "/" + parca[i]; l.push(y) }
                } else l.push(p.dizin)
                var z = l.map(function (d, i) { return { yol: d, son: i === l.length - 1, cocuk: i < l.length - 1 ? l[i + 1] : "" } })
                z.push({ onizleme: true, yol: "", son: false, cocuk: "" })
                zincir = z
                Qt.callLater(function () { sutunG.positionViewAtEnd() })
            }
            Connections { target: p; function onGorunumTuruChanged() { sutunG.yenile() } }
            model: zincir
            delegate: Loader {
                required property var modelData
                height: sutunG.height
                sourceComponent: modelData.onizleme ? sutunOnizleme : sutunListe
                property var veri: modelData
            }
        }
        Component {
            id: sutunListe
            Rectangle {
                id: sl
                readonly property var v: parent ? parent.veri : ({})
                readonly property var liste: v.son ? p.gorunenler : Dosya.liste(v.yol, p.gizli, p.siralama)
                width: 230; height: parent ? parent.height : 0
                color: "transparent"
                Rectangle { anchors.right: parent.right; width: 1; height: parent.height; color: Tema.cizgi }
                MouseArea { anchors.fill: parent; acceptedButtons: Qt.LeftButton | Qt.RightButton
                            onPressed: { gorunum.forceActiveFocus(); if (!sl.v.son) p.git(sl.v.yol); else p.secili = ({}) }
                            onClicked: (m) => { if (m.button === Qt.RightButton && sl.v.son) { var q = mapToItem(null, m.x, m.y); p.zeminMenusu(q.x, q.y) } } }
                DropArea { anchors.fill: parent; enabled: !p.sanal && !p.copta
                           onEntered: (d) => d.accept(d.proposedAction)
                           onDropped: (d) => { if (d.hasUrls) { Dosya.tasi(d.urls, sl.v.yol, d.proposedAction === Qt.CopyAction); d.acceptProposedAction() } } }
                ListView {
                    anchors.fill: parent; anchors.margins: 4; anchors.rightMargin: 5
                    clip: true; boundsBehavior: Flickable.StopAtBounds
                    C.ScrollBar.vertical: C.ScrollBar { }
                    model: sl.liste
                    delegate: Rectangle {
                        id: so
                        required property var modelData
                        required property int index
                        readonly property bool yolda: !sl.v.son && sl.v.cocuk === modelData.yol
                        readonly property bool sec: sl.v.son && !!p.secili[modelData.yol]
                        width: ListView.view.width; height: 24; radius: 5
                        color: sec ? Tema.vurgu : yolda ? Tema.secimSoluk : "transparent"
                        Drag.active: sof.drag.active
                        Drag.dragType: Drag.Automatic
                        Drag.supportedActions: Qt.MoveAction | Qt.CopyAction
                        Drag.mimeData: { "text/uri-list": (sl.v.son ? p.seciliYollar() : [so.modelData.yol]).map(function (y) { return Dosya.url(y) }).join("\r\n") }
                        UygSimge { x: 6; anchors.verticalCenter: parent.verticalCenter; boyut: 16; ad: so.modelData.simge; opacity: so.modelData.gizli ? 0.55 : 1 }
                        Text { x: 28; width: parent.width - 28 - 18 - en.width; anchors.verticalCenter: parent.verticalCenter; text: so.modelData.ad; elide: Text.ElideMiddle
                               color: so.sec ? "white" : Tema.metin; font.family: Tema.yazi; font.pixelSize: 13 }
                        EtiketNoktalari { id: en; anchors.right: parent.right; anchors.rightMargin: 18; anchors.verticalCenter: parent.verticalCenter; liste: so.modelData.etiketler || [] }
                        Simge { visible: so.modelData.klasor; anchors.right: parent.right; anchors.rightMargin: 4; anchors.verticalCenter: parent.verticalCenter
                                kod: Tema.i.ileri; boyut: 14; color: so.sec ? "white" : Tema.metin3 }
                        OgeFare { id: sof; enabled: sl.v.son; oge: so.modelData; sira: so.index; suruklenen: hayalet; tekTikAc: true }
                        MouseArea { anchors.fill: parent; enabled: !sl.v.son; acceptedButtons: Qt.LeftButton | Qt.RightButton
                                    onClicked: (m) => {
                                        gorunum.forceActiveFocus()
                                        if (m.button === Qt.RightButton) { var q = mapToItem(null, m.x, m.y); p.ogeMenusu(so.modelData, q.x, q.y); return }
                                        if (so.modelData.klasor) p.git(so.modelData.yol); else { p.git(sl.v.yol); p.tek(so.modelData.yol) } } }
                        DropArea { anchors.fill: parent; enabled: so.modelData.klasor && !so.sec
                                   onEntered: (d) => d.accept(d.proposedAction)
                                   onDropped: (d) => { if (d.hasUrls) { Dosya.tasi(d.urls, so.modelData.yol, d.proposedAction === Qt.CopyAction); d.acceptProposedAction() } } }
                    }
                }
            }
        }
        Component {
            id: sutunOnizleme
            Item {
                readonly property var s: p.seciliOgeler()
                readonly property var o: s.length === 1 && !s[0].klasor ? s[0] : null
                width: o ? Math.max(260, sutunG.width - 230 * (sutunG.count - 1)) : Math.max(1, sutunG.width - 230 * (sutunG.count - 1))
                height: parent ? parent.height : 0
                Column {
                    visible: !!parent.o
                    anchors.centerIn: parent; width: Math.min(parent.width - 40, 320); spacing: 8
                    Item { width: parent.width; height: Math.min(220, width)
                        Image { anchors.fill: parent; visible: !!(parent.parent.parent.o && parent.parent.parent.o.resim); fillMode: Image.PreserveAspectFit; asynchronous: true
                                sourceSize.width: 640; source: visible ? Dosya.url(parent.parent.parent.o.yol) : "" }
                        UygSimge { anchors.centerIn: parent; boyut: 128; visible: !(parent.parent.parent.o && parent.parent.parent.o.resim); ad: parent.parent.parent.o ? parent.parent.parent.o.simge : "" } }
                    Text { width: parent.width; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.WrapAnywhere; maximumLineCount: 3; elide: Text.ElideRight
                           text: parent.parent.o ? parent.parent.o.ad : ""; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 14; font.weight: Font.DemiBold }
                    Text { width: parent.width; horizontalAlignment: Text.AlignHCenter; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 12
                           text: parent.parent.o ? parent.parent.o.tur + " · " + parent.parent.o.boyutYazi + "\nDeğiştirilme: " + parent.parent.o.tarihYazi : "" }
                    Dugme { anchors.horizontalCenter: parent.horizontalCenter; yazi: "Aç"; onTiklandi: if (parent.parent.o) p.ac(parent.parent.o) }
                }
            }
        }

        // Galeri görünümü: üstte büyük önizleme, altta küçük resim şeridi (← → ile gezinilir)
        Item {
            id: galeriG
            visible: p.gorunumTuru === "galeri"
            anchors.fill: parent
            readonly property var o: { var s = p.seciliOgeler(); return s.length ? s[0] : (p.gorunenler.length ? p.gorunenler[0] : null) }
            MouseArea { anchors.fill: parent; acceptedButtons: Qt.LeftButton | Qt.RightButton
                        onPressed: gorunum.forceActiveFocus()
                        onClicked: (m) => { if (m.button === Qt.RightButton) { var q = mapToItem(null, m.x, m.y); if (galeriG.o) p.ogeMenusu(galeriG.o, q.x, q.y); else p.zeminMenusu(q.x, q.y) } }
                        onDoubleClicked: if (galeriG.o) p.ac(galeriG.o) }
            Item {
                id: galeriBuyuk
                x: 24; y: 16; width: parent.width - 48; height: parent.height - galeriSerit.height - 70
                Image { anchors.fill: parent; visible: !!(galeriG.o && galeriG.o.resim); fillMode: Image.PreserveAspectFit; asynchronous: true
                        sourceSize.width: 1600; source: visible ? Dosya.url(galeriG.o.yol) : "" }
                UygSimge { anchors.centerIn: parent; boyut: Math.min(160, parent.height); visible: !!galeriG.o && !galeriG.o.resim; ad: galeriG.o ? galeriG.o.simge : "" }
                Text { anchors.centerIn: parent; visible: !galeriG.o && p.gorunenler.length > 0; text: "Önizlemek için bir öğe seçin"; color: Tema.metin3; font.family: Tema.yazi; font.pixelSize: 14 }
            }
            Text { anchors.horizontalCenter: parent.horizontalCenter; y: galeriBuyuk.y + galeriBuyuk.height + 8; width: parent.width - 40
                   horizontalAlignment: Text.AlignHCenter; elide: Text.ElideMiddle; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 13; font.weight: Font.DemiBold
                   text: galeriG.o ? galeriG.o.ad + "   ·   " + galeriG.o.tur + (galeriG.o.klasor ? "" : ", " + galeriG.o.boyutYazi) : "" }
            ListView {
                id: galeriSerit
                anchors.bottom: parent.bottom; anchors.bottomMargin: 8; x: 12; width: parent.width - 24; height: 86
                orientation: ListView.Horizontal; spacing: 6; clip: true; boundsBehavior: Flickable.StopAtBounds
                model: p.gorunumTuru === "galeri" ? p.gorunenler : []
                C.ScrollBar.horizontal: C.ScrollBar { }
                delegate: Rectangle {
                    id: gk
                    required property var modelData
                    required property int index
                    readonly property bool sec: !!p.secili[modelData.yol]
                    width: 76; height: 76; radius: 8
                    color: sec ? Tema.secimSoluk : "transparent"
                    border.width: sec ? 2 : 0; border.color: Tema.vurgu
                    Drag.active: gf.drag.active
                    Drag.dragType: Drag.Automatic
                    Drag.supportedActions: Qt.MoveAction | Qt.CopyAction
                    Drag.mimeData: { "text/uri-list": p.seciliYollar().map(function (y) { return Dosya.url(y) }).join("\r\n") }
                    UygSimge { anchors.centerIn: parent; boyut: 60; ad: gk.modelData.resim ? gk.modelData.yol : gk.modelData.simge }
                    OgeFare { id: gf; oge: gk.modelData; sira: gk.index; suruklenen: hayalet }
                }
            }
        }

        Column {
            anchors.centerIn: parent
            visible: p.gorunenler.length === 0 && p.gorunumTuru !== "sutun"
            spacing: 6
            Simge { anchors.horizontalCenter: parent.horizontalCenter; kod: p.copta ? Tema.i.cop : p.arama ? Tema.i.ara : Tema.i.klasor; boyut: 48; color: Tema.metin3 }
            Text { anchors.horizontalCenter: parent.horizontalCenter; color: Tema.metin3; font.family: Tema.yazi; font.pixelSize: 14
                   text: p.copta ? "Çöp Sepeti boş" : p.arama ? (p.aramaDerin ? "Sonuç bulunamadı" : "Bu klasörde eşleşme yok — tüm alt klasörlerde aramak için Enter'a basın") : p.dizin === "son://" ? "Son açtığınız dosyalar burada görünür" : p.sanal ? "Bu etiketle işaretli öğe yok — öğeleri buraya sürükleyerek etiketleyebilirsiniz" : "Bu klasör boş" }
        }
    }

    // ── Yol çubuğu ve durum ────────────────────────────────────
    Rectangle {
        anchors.bottom: parent.bottom; width: parent.width; height: 26
        color: Tema.yuzey
        Rectangle { width: parent.width; height: 1; color: Tema.cizgi }
        Row {
            x: 10; anchors.verticalCenter: parent.verticalCenter; spacing: 2
            Repeater {
                model: {
                    if (p.copta) return [["Çöp Sepeti", p.copDizini]]
                    if (p.sanal) return [[p.baslikYazi(), p.dizin]]
                    if (p.aygit) return [[p.aygit.ad, ""]]
                    var ev = Dosya.ev(""), d = p.dizin, l = [], bk = p.buradakiKonum
                    var kok = bk ? bk.konum.yol : d.indexOf(ev) === 0 ? ev : "/"
                    l.push([bk ? bk.aygit.ad + ((bk.aygit.konumlar || []).length > 1 ? " · " + bk.konum.ad : "")
                               : kok === ev ? (Sistem.durum.kullanici || "Ev") : "Bilgisayar", kok])
                    var kalan = d.substring(kok.length).split("/").filter(function (x) { return x })
                    var yol = kok === "/" ? "" : kok
                    for (var i = 0; i < kalan.length; i++) { yol += "/" + kalan[i]; l.push([kalan[i], yol]) }
                    return l
                }
                Row { required property var modelData; required property int index; spacing: 2
                    Text { visible: index > 0; text: "›"; color: Tema.metin3; font.pixelSize: 13; anchors.verticalCenter: parent.verticalCenter }
                    Text { text: modelData[0]; color: ym.containsMouse ? Tema.vurgu : Tema.metin2; font.family: Tema.yazi; font.pixelSize: 11; anchors.verticalCenter: parent.verticalCenter
                           MouseArea { id: ym; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: if (modelData[1]) p.git(modelData[1]) } } }
            }
        }
        Text {
            anchors.right: parent.right; anchors.rightMargin: 12; anchors.verticalCenter: parent.verticalCenter
            color: Tema.metin3; font.family: Tema.yazi; font.pixelSize: 11
            visible: !p.aygit
            text: { var n = p.seciliYollar().length; return (n ? n + " / " : "") + p.gorunenler.length + " öğe" + (p.copta || p.sanal ? "" : ", " + Dosya.bosAlan(p.dizin)) }
        }
    }

    // ── Bilgi Al paneli ────────────────────────────────────────
    C.Popup {
        id: bilgiPaneli
        property var b: ({})
        function goster(yol) { b = Dosya.bilgi(yol); open() }
        modal: true; dim: true
        width: 320; x: (parent.width - width) / 2; y: 50
        padding: 20
        background: Cam { radius: 14 }
        contentItem: Column {
            spacing: 12
            Row { spacing: 12
                UygSimge { boyut: 56; ad: bilgiPaneli.b.resim ? bilgiPaneli.b.yol || "" : bilgiPaneli.b.simge || "" }
                Column { anchors.verticalCenter: parent.verticalCenter; width: 200
                    Text { width: parent.width; text: bilgiPaneli.b.ad || ""; wrapMode: Text.WrapAnywhere; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 15; font.weight: Font.Bold }
                    Text { text: bilgiPaneli.b.boyutYazi || ""; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 12 } } }
            Rectangle { width: 280; height: 1; color: Tema.cizgi }
            Repeater {
                model: [["Tür", bilgiPaneli.b.tur], ["Konum", bilgiPaneli.b.konum], ["Değiştirilme", bilgiPaneli.b.tarihYazi], ["MIME", bilgiPaneli.b.mime]]
                Row { required property var modelData; spacing: 8
                    Text { width: 86; text: modelData[0] + ":"; horizontalAlignment: Text.AlignRight; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 12 }
                    Text { width: 186; text: modelData[1] || "—"; wrapMode: Text.WrapAnywhere; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 12 } }
            }
            Row { spacing: 8; anchors.right: parent.right
                Dugme { yazi: "Yeniden Adlandır"; visible: bilgiPaneli.b.yol !== p.dizin; onTiklandi: { bilgiPaneli.close(); p.adlandir(bilgiPaneli.b.yol) } }
                Dugme { yazi: "Tamam"; birincil: true; onTiklandi: bilgiPaneli.close() } }
        }
    }

    // ── Hızlı Bakış ────────────────────────────────────────────
    // macOS Hızlı Bakış: resim, PDF (ilk sayfa), video/ses (oynatıcı), metin; ← → ile sıradaki öğe, Boşluk/Esc kapatır
    C.Popup {
        id: hizli
        property var o: ({})
        readonly property bool acik: opened
        readonly property string mime: o.mime || ""
        readonly property string tur: o.klasor ? "simge" : o.resim ? "resim" : mime.indexOf("video/") === 0 ? "video" : mime.indexOf("audio/") === 0 ? "ses"
                                      : mime === "application/pdf" ? "pdf"
                                      : (mime.indexOf("text/") === 0 || /json|xml|javascript|x-shellscript|x-python|x-desktop|toml|yaml|x-php|sql/.test(mime)) && (o.boyut || 0) < 5000000 ? "metin" : "simge"
        property string onizleme: ""
        property string metin: ""
        function goster(x) { o = x; open() }
        onOChanged: {
            onizleme = ""; metin = ""
            if (!o || !o.yol) return
            if (tur === "pdf" || tur === "video") Dosya.onizlemeIste(o.yol)
            if (tur === "metin") metin = Dosya.metinOnizleme(o.yol)
        }
        onClosed: { o = ({}); gorunum.forceActiveFocus() }
        Connections { target: Dosya; function onOnizlemeHazir(yol, url) { if (yol === hizli.o.yol) hizli.onizleme = url } }
        width: Math.min(parent.width - 80, 860); height: Math.min(parent.height - 50, 620)
        x: (parent.width - width) / 2; y: (parent.height - height) / 2
        padding: 0; modal: false
        background: Cam { radius: 14 }
        contentItem: Item {
            focus: true
            Keys.onSpacePressed: hizli.close()
            Keys.onEscapePressed: hizli.close()
            Keys.onLeftPressed: p.komsuSec(-1)
            Keys.onRightPressed: p.komsuSec(1)
            Keys.onUpPressed: p.komsuSec(-1)
            Keys.onDownPressed: p.komsuSec(1)
            SimgeDugme { id: hk; x: 8; y: 8; kod: Tema.i.kapat; onTiklandi: hizli.close() }
            Text { x: 46; y: 14; width: parent.width - 46 - acDugme.width - 30; text: hizli.o.ad || ""; elide: Text.ElideMiddle; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 13; font.weight: Font.DemiBold }
            Dugme { id: acDugme; anchors.right: parent.right; anchors.rightMargin: 12; y: 8
                    yazi: { var l = hizli.o.yol && !hizli.o.klasor ? Dosya.birlikteAc(hizli.o.yol) : []; return l.length ? l[0].ad + " ile Aç" : "Aç" }
                    onTiklandi: { var x = hizli.o; hizli.close(); p.ac(x) } }
            Item {
                id: hizliAlan
                anchors.fill: parent; anchors.margins: 16; anchors.topMargin: 46
                Image { visible: hizli.tur === "resim" || ((hizli.tur === "pdf") && hizli.onizleme !== ""); anchors.fill: parent
                        source: hizli.tur === "resim" ? Dosya.url(hizli.o.yol) : hizli.tur === "pdf" ? hizli.onizleme : ""
                        fillMode: Image.PreserveAspectFit; asynchronous: true; sourceSize.width: 1600 }
                Loader { anchors.fill: parent; active: hizli.acik && (hizli.tur === "video" || hizli.tur === "ses")
                         source: "HizliOynatici.qml"
                         onLoaded: { item.video = hizli.tur === "video"; item.simge = hizli.o.simge || ""; item.kaynak = Dosya.url(hizli.o.yol) }
                         Connections { target: hizli; function onOChanged() { if (parent.item && (hizli.tur === "video" || hizli.tur === "ses")) { parent.item.video = hizli.tur === "video"; parent.item.simge = hizli.o.simge || ""; parent.item.kaynak = Dosya.url(hizli.o.yol) } } } }
                Flickable { visible: hizli.tur === "metin"; anchors.fill: parent; clip: true; contentHeight: mt.height; boundsBehavior: Flickable.StopAtBounds
                    C.ScrollBar.vertical: C.ScrollBar { }
                    Text { id: mt; width: parent.width - 12; text: hizli.metin; wrapMode: Text.WrapAnywhere; textFormat: Text.PlainText
                           color: Tema.metin; font.family: "monospace"; font.pixelSize: 12 } }
                Column { visible: hizli.tur === "simge" || (hizli.tur === "pdf" && hizli.onizleme === ""); anchors.centerIn: parent; spacing: 10
                    UygSimge { anchors.horizontalCenter: parent.horizontalCenter; boyut: 128; ad: hizli.o.simge || "" }
                    Text { anchors.horizontalCenter: parent.horizontalCenter; text: (hizli.o.tur || "") + " · " + (hizli.o.boyutYazi || ""); color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 13 }
                    Text { anchors.horizontalCenter: parent.horizontalCenter; text: "Değiştirilme: " + (hizli.o.tarihYazi || ""); color: Tema.metin3; font.family: Tema.yazi; font.pixelSize: 12 } }
            }
        }
    }

    // ── Kopyalama / taşıma ilerlemesi (macOS'taki "Kopyalanıyor…" penceresi) ─────
    Rectangle {
        id: ilerlemePaneli
        visible: p.islemListesi.length > 0
        z: 20
        anchors.right: parent.right; anchors.bottom: parent.bottom; anchors.margins: 14; anchors.bottomMargin: 40
        width: Math.min(380, parent.width - 28); height: ilerlemeSutun.height + 24
        radius: 12; color: Tema.koyu ? "#2C2C2E" : "#FFFFFF"; border.color: Tema.cizgi
        Column {
            id: ilerlemeSutun
            x: 14; y: 12; width: parent.width - 28; spacing: 12
            Repeater {
                model: p.islemListesi
                Item {
                    required property var modelData
                    width: parent.width; height: 46
                    Text { width: parent.width - 30; text: modelData.baslik || ""; elide: Text.ElideMiddle; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 12; font.weight: Font.DemiBold }
                    SimgeDugme { anchors.right: parent.right; y: -4; width: 24; height: 24; boyut: 16; kod: 0xF0159    // close-circle: iptal
                                 onTiklandi: Dosya.islemIptal(modelData.kimlik) }
                    Rectangle { y: 22; width: parent.width; height: 6; radius: 3; color: Tema.koyu ? "#48484A" : "#E5E5EA"
                        Rectangle { width: parent.width * (modelData.oran || 0); height: parent.height; radius: 3; color: Tema.vurgu
                                    Behavior on width { NumberAnimation { duration: 200 } } } }
                    Text { y: 32; text: modelData.ayrinti || ""; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 11 }
                }
            }
        }
    }

    // ── Sunucuya Bağlan (Ctrl+K): smb://, sftp://, ftp://, dav:// ─────
    C.Popup {
        id: sunucu
        property bool bekliyor: false
        property bool parolaGerek: false
        property string hata: ""
        property alias kullanici: kAlan
        function ac() { hata = ""; parolaGerek = false; bekliyor = false; open(); adres.forceActiveFocus(); adres.selectAll() }
        function baglan() {
            if (!adres.text.trim() || bekliyor) return
            hata = ""; bekliyor = true
            Dosya.sunucuyaBaglan(adres.text, kAlan.text, pAlan.text)
            Sistem.ayarla("dosyalar_son_sunucu", adres.text.trim())
        }
        modal: true; dim: true
        width: 420; x: (parent.width - width) / 2; y: 60; padding: 22
        background: Rectangle { radius: 12; color: Tema.koyu ? "#2C2C2E" : "#FFFFFF"; border.color: Tema.cizgi }
        contentItem: Column {
            spacing: 10
            Text { text: "Sunucuya Bağlan"; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 15; font.weight: Font.Bold }
            Text { width: parent.width; wrapMode: Text.WordWrap; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 12
                   text: "Ağdaki bir bilgisayarın ya da NAS'ın paylaşımını açın. Örnek: smb://nas/belgeler, sftp://kullanici@sunucu" }
            Alan { id: adres; width: parent.width; placeholderText: "smb://sunucu/paylaşım"; text: Sistem.ayarlar.dosyalar_son_sunucu || ""; onAccepted: sunucu.baglan() }
            Alan { id: kAlan; visible: sunucu.parolaGerek; width: parent.width; placeholderText: "Kullanıcı adı"; onAccepted: pAlan.forceActiveFocus() }
            Alan { id: pAlan; visible: sunucu.parolaGerek; width: parent.width; placeholderText: "Parola"; echoMode: TextInput.Password; onAccepted: sunucu.baglan() }
            Text { visible: sunucu.hata !== ""; width: parent.width; wrapMode: Text.WordWrap; text: sunucu.hata; color: Tema.kirmizi; font.family: Tema.yazi; font.pixelSize: 12 }
            Row { anchors.right: parent.right; spacing: 8
                Text { visible: sunucu.bekliyor; anchors.verticalCenter: parent.verticalCenter; text: "Bağlanılıyor…"; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 12 }
                Dugme { yazi: "Vazgeç"; onTiklandi: sunucu.close() }
                Dugme { yazi: "Bağlan"; birincil: true; etkin: adres.text.trim() !== "" && !sunucu.bekliyor; onTiklandi: sunucu.baglan() } }
        }
    }

    IceAktar {
        id: iceAktarma
        anchors.fill: parent
        z: 10
        tel: p.tel
        onKlasoruGoster: (y) => p.git(y)
    }

    AcilirMenu { id: menu }
    Iletisim { id: iletisim }
}
