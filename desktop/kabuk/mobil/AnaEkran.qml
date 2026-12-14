import QtQuick
import QtQuick.Window
import org.kde.layershell as LS
import Angora
import ".."

// Ana ekran: sayfalı uygulama ızgarası, sayfa noktaları, altta dock. Tablette yatayda ilk sayfanın solunda widget'lar
// (iPadOS gibi). Uygulamalar .desktop kayıtlarından gelir (Sistem.uygulamalar): Angora uygulamaları, Debian
// paketleri, Flatpak ve ileride Waydroid'in ürettiği Android uygulamaları aynı ızgarada durur.
// Yüzey üst katmandadır ve durum/ev çubuklarının arasını kaplar; uygulama açıkken gizlenir (uygulama altında çalışır).
//
// Etkileşim (iOS/iPadOS):
//   - sayfalar arası kaydırma: sayfa hafif küçülüp solar, duvar kâğıdı yavaş kayar (paralaks)
//   - simgeye uzun basma: simge yükselir, arka kararır, hızlı eylem menüsü; basılıyken sürüklemek düzenlemeyi açar
//   - düzenleme kipi: simgeler titrer, sürükleyip yer değiştirir (öbürleri yay animasyonuyla açılır), dock'a
//     bırakılan eklenir, dock'tan ızgaraya bırakılan çıkar; kenarda bekletince sayfa döner; widget eklenir/çıkarılır
//   - ızgarada aşağı çekme: Spotlight araması (parmağı izler)
Window {
    id: w
    color: "transparent"
    title: "Angora Ana Ekran"
    visible: kabuk.evde || kabuk.aciliyor !== "" || w.acilisEtkin
    LS.Window.layer: LS.Window.LayerTop
    LS.Window.anchors: LS.Window.AnchorTop | LS.Window.AnchorBottom | LS.Window.AnchorLeft | LS.Window.AnchorRight
    LS.Window.exclusionZone: 0
    // Klasör adı düzenlenirken klavye alır (ekran klavyesi açılır)
    LS.Window.keyboardInteractivity: w.klasorAdDuzenle ? LS.Window.KeyboardInteractivityOnDemand : LS.Window.KeyboardInteractivityNone
    LS.Window.scope: "angora-ana-ekran"

    // ── Ölçüler (telefon/tablet, dikey/yatay) ────────────────
    readonly property bool genis: kabuk.genis
    // Düzen yüksekliği: Spotlight klavyesi açılınca pencere kısalır (klavye alan ayırır); düzen o sırada eski boyda
    // kalır, ızgara ve dock yerinden oynamaz (klavye zaten üstlerini örter)
    property real boy: 0
    Component.onCompleted: boy = height
    onHeightChanged: if (!kabuk.arama || boy === 0 || height > boy) boy = height
    readonly property bool yatay: width > boy
    readonly property int simge: genis ? (yatay ? 62 : 68) : 58
    readonly property int sutun: genis ? (yatay ? 6 : 5) : (yatay ? 7 : 4)
    readonly property int widgetSayisi: kabuk.wd.model("bugun").count
    readonly property bool widgetli: genis && yatay && (widgetSayisi > 0 || kabuk.duzenleme)
    readonly property int widgetSutun: widgetli ? 2 : 0
    readonly property int kenar: genis ? (yatay ? 44 : 36) : 18
    readonly property int dockBoy: simge + (genis ? 30 : 26)
    readonly property int dockY: boy - dockBoy - (genis ? 10 : 8)
    readonly property int izgaraUst: genis ? 22 : 18
    readonly property int izgaraAlt: dockY - 30
    readonly property real hucreEn: (width - 2 * kenar) / sutun
    readonly property int satir: Math.max(2, Math.floor((izgaraAlt - izgaraUst) / (simge + 44)))
    readonly property real hucreBoy: (izgaraAlt - izgaraUst) / satir
    readonly property int ilkSayfaKapasite: (sutun - widgetSutun) * satir
    readonly property int sayfaKapasite: sutun * satir
    readonly property int dockEnFazla: genis ? 6 : 4

    // ── Uygulamalar ──────────────────────────────────────────
    readonly property var tumu: {
        var sira = kabuk.a.launchpad_sira || [], u = Sistem.uygulamalar.slice(), sonuc = [], var_ = {}, harita = {}
        u.forEach(function (x) { harita[x.id] = x })
        sira.forEach(function (id) { if (harita[id] && !var_[id]) { sonuc.push(harita[id]); var_[id] = true } })
        u.filter(function (x) { return !var_[x.id] }).sort(function (a, b) { return a.ad.localeCompare(b.ad, "tr") })
         .forEach(function (x) { sonuc.push(x) })
        return sonuc
    }
    readonly property var dockKimlikleri: kabuk.a.mobil_dock || ["angora-dosyalar", "angora-mesajlar", "angora-notlar", "angora-takvim", "angora-muzik", "angora-ayarlar"]
    readonly property var dock: {
        var l = [], hepsi = Sistem.uygulamalar
        dockKimlikleri.forEach(function (id) { for (var i = 0; i < hepsi.length; i++) if (hepsi[i].id === id) { l.push(hepsi[i]); break } })
        return l.slice(0, dockEnFazla)
    }
    // iPad gibi: dock'un sağında, dock'ta olmayan son açık uygulamalar (en çok 3)
    readonly property var sonAcik: {
        if (!genis || kabuk.duzenleme) return []
        var l = [], dk = dock.map(function (u) { return u.id })
        kabuk.pencereler.forEach(function (p) {
            var u = kabuk.pencereUygulamasi(p)
            if (u && dk.indexOf(u.id) < 0 && !l.some(function (x) { return x.id === u.id })) l.push(u)
        })
        return l.slice(0, 3)
    }
    // ── Klasörler (iPadOS): ayar "mobil_klasorler" = { "klasor:<kimlik>": { ad, uygulamalar: [kimlik…] } }.
    // Klasör, ızgara sırasında (launchpad_sira) kendi kimliğiyle durur; içindeki uygulamalar ızgarada görünmez.
    // İçinde 2'den az (kurulu) uygulama kalan klasör kendiliğinden dağılır.
    readonly property var klasorler: kabuk.a.mobil_klasorler || ({})
    readonly property var klasorOgeleri: {
        var harita = {}, dk = dockKimlikleri, sonuc = {}
        Sistem.uygulamalar.forEach(function (x) { harita[x.id] = x })
        for (var k in klasorler) {
            var us = (klasorler[k].uygulamalar || []).filter(function (id) { return harita[id] && dk.indexOf(id) < 0 })
            if (us.length >= 2)
                sonuc[k] = { id: k, klasor: true, ad: klasorler[k].ad || "Klasör", uygulamalar: us.map(function (id) { return harita[id] }) }
        }
        return sonuc
    }
    function klasoru(uygId) {       // uygulamanın içinde bulunduğu klasörün kimliği ("" = yok)
        for (var k in klasorOgeleri) if (klasorOgeleri[k].uygulamalar.some(function (u) { return u.id === uygId })) return k
        return ""
    }
    readonly property var izgara: {          // ızgaradaki uygulamalar ve klasörler (dock'takiler, klasördekiler hariç), sırayla
        var dk = dock.map(function (u) { return u.id }), ko = klasorOgeleri, icerde = {}, var_ = {}, sonuc = []
        for (var k in ko) ko[k].uygulamalar.forEach(function (u) { icerde[u.id] = true })
        var sira = kabuk.a.launchpad_sira || []
        var konum = {}
        sira.forEach(function (id, i) { if (konum[id] === undefined) konum[id] = i })
        // tumu zaten sıralı (önce launchpad_sira, sonra ada göre); klasörler sıradaki yerlerine yerleşir
        var klasorler_ = Object.keys(ko).sort(function (a, b) { return (konum[a] === undefined ? 1e9 : konum[a]) - (konum[b] === undefined ? 1e9 : konum[b]) })
        var uyglar = tumu.filter(function (u) { return dk.indexOf(u.id) < 0 && !icerde[u.id] })
        var i = 0, j = 0
        while (i < uyglar.length || j < klasorler_.length) {
            var ku = j < klasorler_.length ? (konum[klasorler_[j]] === undefined ? 1e9 : konum[klasorler_[j]]) : 1e10
            var uu = i < uyglar.length ? (konum[uyglar[i].id] === undefined ? 1e9 - 1 : konum[uyglar[i].id]) : 1e10
            if (ku <= uu) sonuc.push(ko[klasorler_[j++]])
            else sonuc.push(uyglar[i++])
        }
        return sonuc
    }
    // İki uygulamanın kategorisinden klasör adı (iPadOS da öyle adlandırır); ortak kategori yoksa ilkinin, o da yoksa "Klasör"
    function klasorAdi(a, b) {
        var adlar = [["Game", "Oyunlar"], ["AudioVideo", "Eğlence"], ["Audio", "Eğlence"], ["Video", "Eğlence"],
                     ["Graphics", "Yaratıcılık"], ["Office", "Üretkenlik"], ["Development", "Geliştirme"],
                     ["Education", "Eğitim"], ["Science", "Bilim"], ["Network", "İnternet"], ["Settings", "Araçlar"],
                     ["System", "Araçlar"], ["Utility", "Araçlar"]]
        function ad(u) {
            var k = ((u && u.kategori) || "").split(";")
            for (var i = 0; i < adlar.length; i++) if (k.indexOf(adlar[i][0]) >= 0) return adlar[i][1]
            return ""
        }
        var x = ad(a), y = ad(b)
        return x && x === y ? x : (x || y || "Klasör")
    }
    // Klasör kayıtlarını ve ızgara sırasını birlikte yazar; tek uygulama kalan klasör dağılır, uygulama klasörün yerine geçer
    function klasorKaydet(kl, sira) {
        for (var k in kl) {
            var l = (kl[k].uygulamalar || [])
            if (l.length < 2) {
                var i = sira.indexOf(k)
                if (i >= 0) sira.splice.apply(sira, [i, 1].concat(l))
                else sira = sira.concat(l)
                delete kl[k]
                if (acikKlasor === k) klasorKapat()
            }
        }
        Sistem.ayarla("mobil_klasorler", kl)
        Sistem.ayarla("launchpad_sira", sira)
    }
    function klasorKopya() { return JSON.parse(JSON.stringify(klasorler)) }
    // Izgaranın tam sırası (dock'takiler sonda, klasör içindekiler sıradan çıkarılmış)
    function siraListesi() {
        var dk = dockKimlikleri, l = izgara.map(function (u) { return u.id })
        return l.concat(dk.filter(function (x) { return l.indexOf(x) < 0 }))
    }
    readonly property var sayfalar: {
        var s = [], i = 0
        s.push(izgara.slice(0, ilkSayfaKapasite)); i = ilkSayfaKapasite
        while (i < izgara.length) { s.push(izgara.slice(i, i + sayfaKapasite)); i += sayfaKapasite }
        // Düzenlerken sona boş bir sayfa: simge yeni sayfaya taşınabilsin
        if (kabuk.duzenleme && s[s.length - 1].length > 0 && s.length > 0) s.push([])
        return s
    }
    function sayfaBasi(p) { return p === 0 ? 0 : ilkSayfaKapasite + (p - 1) * sayfaKapasite }
    // Sayfadaki yerel sıranın ızgara konumu (sayfa içi koordinat)
    function hucreYeri(p, yerel) {
        var bas = p === 0 ? widgetSutun : 0, sut = sutun - bas
        return Qt.point(kenar + (bas + yerel % sut) * hucreEn, izgaraUst + Math.floor(yerel / sut) * hucreBoy)
    }

    // Uygulamanın simgesinin ekrandaki yeri (uygulama kapanırken kart simgesine küçülür); görünmüyorsa boş dikdörtgen
    function simgeYeri(id) {
        var dk = dock.map(function (u) { return u.id }).concat(sonAcik.map(function (u) { return u.id }))
        var i = dk.indexOf(id)
        if (i >= 0) {
            var x0 = (width - dockKutu.width) / 2 + dockKutu.bosluk + i * (simge + dockKutu.bosluk) + (i >= dock.length ? dockKutu.bosluk + 1 : 0)
            return Qt.rect(x0, kabuk.ustYukseklik + dockY + (dockBoy - simge) / 2, simge, simge)
        }
        var g = -1, kk = klasoru(id)            // klasördeki uygulama: klasörün simgesine küçülür
        if (kk) id = kk
        for (var j = 0; j < izgara.length; j++) if (izgara[j].id === id) { g = j; break }
        if (g < 0) return Qt.rect(0, 0, 0, 0)
        var p = sayfaGorunumu.currentIndex, bas = sayfaBasi(p), kap = p === 0 ? ilkSayfaKapasite : sayfaKapasite
        if (g < bas || g >= bas + kap) return Qt.rect(0, 0, 0, 0)
        var h = hucreYeri(p, g - bas)
        return Qt.rect(h.x + (hucreEn - simge) / 2, kabuk.ustYukseklik + h.y + (hucreBoy - simge - 22) / 2 - 2, simge, simge)
    }

    // ── Düzenleme: sürükle-bırak ─────────────────────────────
    property string suruklenen: ""           // uygulama kimliği
    property bool dockKaynak: false          // sürüklenen dock'tan mı geldi
    property int kaynakSira: -1              // ızgaradaki genel sıra (dock'tan geliyorsa -1)
    property int hedefSira: -1               // ızgarada bırakılacak genel sıra; -1 = yok
    property bool dockHedef: false           // dock'un üstünde
    property point parmak: Qt.point(0, 0)
    property string kaynakKlasor: ""         // sürüklenen uygulama bir klasörün içinden çıkarılıyor
    property string birlesmeAday: ""         // parmak bu simgenin tam üstünde (klasör olacak / klasöre girecek)
    property bool birlesmeHazir: false       // aday üstünde kısa süre beklendi: bırakınca birleşir
    readonly property var suruklenenUyg: {
        for (var i = 0; i < tumu.length; i++) if (tumu[i].id === suruklenen) return tumu[i]
        return klasorOgeleri[suruklenen] || null
    }

    function surukleBasla(uyg, dockten, x, y, klasorden) {
        kabuk.duzenleme = true
        suruklenen = uyg.id; dockKaynak = dockten; kaynakKlasor = klasorden || ""
        kaynakSira = -1
        for (var i = 0; i < izgara.length; i++) if (izgara[i].id === uyg.id) { kaynakSira = i; break }
        parmak = Qt.point(x, y); hedefHesapla()
        kabuk.titret(10)
    }
    function surukleTasi(x, y) { parmak = Qt.point(x, y); hedefHesapla() }
    function hedefHesapla() {
        var x = parmak.x, y = parmak.y
        dockHedef = y > dockY - 12 && y < dockY + dockBoy + 12
        if (dockHedef) { hedefSira = -1; birlesmeAday = ""; return }
        var p = sayfaGorunumu.currentIndex, bas = p === 0 ? widgetSutun : 0, sut = sutun - bas
        var c = Math.floor((x - kenar) / hucreEn) - bas
        var r = Math.floor((y - izgaraUst) / hucreBoy)
        if (c < 0 || c >= sut || r < 0 || r >= satir) { hedefSira = -1; birlesmeAday = ""; return }
        var yerel = Math.min(r * sut + c, (p === 0 ? ilkSayfaKapasite : sayfaKapasite) - 1)
        var g = sayfaBasi(p) + yerel
        // Parmak bir simgenin tam ortasındaysa (kenarlarında değil): yer değiştirme yok, birleşme adayı
        // (klasör sürüklenirken klasör oluşmaz; klasörün içine klasör konmaz)
        var h = hucreYeri(p, yerel)
        var mx = h.x + hucreEn / 2, my = h.y + (hucreBoy - simge - 22) / 2 - 2 + simge / 2
        if (!(suruklenenUyg && suruklenenUyg.klasor) && Math.abs(x - mx) < simge * 0.36 && Math.abs(y - my) < simge * 0.36) {
            for (var k = 0; k < izgara.length; k++) {
                if (izgara[k].id !== suruklenen && gorunenSira(k) === g) {
                    if (birlesmeAday !== izgara[k].id) { birlesmeAday = izgara[k].id; birlesmeHazir = false; birlesmeSayac.restart() }
                    return
                }
            }
        }
        birlesmeAday = ""; birlesmeHazir = false
        hedefSira = Math.min(g, izgara.length - (kaynakSira >= 0 ? 1 : 0))
    }
    Timer { id: birlesmeSayac; interval: 380; onTriggered: if (w.birlesmeAday) { w.birlesmeHazir = true; kabuk.titret(8) } }
    function surukleBitir() {
        if (!suruklenen) return
        var id = suruklenen, dk = dockKimlikleri.slice(), kl = klasorKopya(), sira = siraListesi()
        var kaynak = kaynakKlasor
        function klasordenCikar() {      // klasörden sürüklenen uygulama artık o klasörde değil
            if (kaynak && kl[kaynak]) kl[kaynak].uygulamalar = kl[kaynak].uygulamalar.filter(function (x) { return x !== id })
        }
        if (birlesmeAday && birlesmeHazir) {
            var hedef = birlesmeAday
            sira = sira.filter(function (x) { return x !== id })
            klasordenCikar()
            if (klasorOgeleri[hedef]) {                       // var olan klasöre eklenir
                if (kl[hedef].uygulamalar.indexOf(id) < 0) kl[hedef].uygulamalar.push(id)
            } else {                                         // iki uygulamadan yeni klasör: hedefin yerinde
                var kimlik = "klasor:" + Date.now().toString(36)
                var ha = Sistem.uygulama(hedef), sa = Sistem.uygulama(id)
                kl[kimlik] = { ad: klasorAdi(ha, sa), uygulamalar: [hedef, id] }
                var yer = sira.indexOf(hedef)
                if (yer >= 0) sira.splice(yer, 1, kimlik); else sira.push(kimlik)
                yeniKlasor = kimlik
            }
            if (dockKaynak) Sistem.ayarla("mobil_dock", dk.filter(function (x) { return x !== id }))
            klasorKaydet(kl, sira)
            kabuk.titret(16)
            if (yeniKlasor) { var yk = yeniKlasor; yeniKlasor = ""; Qt.callLater(function () { w.klasorAc(yk, true) }) }
        } else if (dockHedef) {
            if (!dockKaynak && dk.indexOf(id) < 0 && !klasorOgeleri[id]) {
                if (dock.length < dockEnFazla) {
                    dk.push(id); Sistem.ayarla("mobil_dock", dk); kabuk.titret(14)
                    if (kaynak) { klasordenCikar(); klasorKaydet(kl, sira) }
                }
                else kabuk.titret(30)            // dock dolu: simge yerine döner
            }
        } else if (hedefSira >= 0) {
            var l = izgara.map(function (u) { return u.id })
            if (kaynakSira >= 0) l.splice(kaynakSira, 1)
            l.splice(Math.min(hedefSira, l.length), 0, id)
            // Dock'takiler de sırada kalsın (dock'tan çıkınca eski yerlerine dönmesinler diye sona)
            l = l.concat(dk.filter(function (x) { return l.indexOf(x) < 0 }))
            if (kaynak) { klasordenCikar(); klasorKaydet(kl, l) }
            else Sistem.ayarla("launchpad_sira", l)
            if (dockKaynak) Sistem.ayarla("mobil_dock", dk.filter(function (x) { return x !== id }))
        }
        suruklenen = ""; hedefSira = -1; kaynakSira = -1; dockHedef = false; dockKaynak = false
        kaynakKlasor = ""; birlesmeAday = ""; birlesmeHazir = false
        if (kaynak && acikKlasor === kaynak) klasorKapat()
    }
    property string yeniKlasor: ""
    // Sürüklerken genel sıranın görünen yeri: kaynak boşalır, hedeften sonrakiler bir kayar
    function gorunenSira(g) {
        if (!suruklenen || hedefSira < 0) {
            if (suruklenen && kaynakSira >= 0 && g > kaynakSira) return g - 1      // simge dock'a giderken boşluk kapanır
            return g
        }
        var s = kaynakSira >= 0 ? kaynakSira : 1e9
        var gg = g > s ? g - 1 : g
        return gg >= hedefSira ? gg + 1 : gg
    }
    // Kenarda bekletince sayfa çevrilir
    Timer {
        id: kenarSayac
        interval: 650
        running: w.suruklenen !== "" && !w.dockHedef && (w.parmak.x < 34 || w.parmak.x > w.width - 34)
        repeat: true
        onTriggered: {
            if (w.parmak.x < 34 && sayfaGorunumu.currentIndex > 0) sayfaGorunumu.currentIndex--
            else if (w.parmak.x > w.width - 34 && sayfaGorunumu.currentIndex < sayfaGorunumu.count - 1) sayfaGorunumu.currentIndex++
            w.hedefHesapla()
        }
    }

    // ── Hızlı eylem menüsü (uzun basma) ──────────────────────
    property var menuUyg: null
    property rect menuYer: Qt.rect(0, 0, 0, 0)
    property bool menuDock: false
    function menuAc(uyg, yer, dockte) {
        menuUyg = uyg; menuYer = yer; menuDock = dockte
        kabuk.titret(18)
    }
    function menuKapat() { menuUyg = null }
    readonly property var menuOgeleri: {
        if (!menuUyg) return []
        if (menuUyg.klasor) return [{ ad: "Yeniden Adlandır", kod: 0xF03EB, is: "adlandir" },
                                    { ad: "Ana Ekranı Düzenle", kod: Tema.i.izgara, is: "duzenle" }]
        var l = [], id = menuUyg.id, p = kabuk.uygulamaPenceresi(id)
        // Ayarlar: doğrudan bölümüne gitme kısayolları (yalnız donanımı olanlar)
        if (id === "angora-ayarlar") {
            var dd = Sistem.durum
            if (dd.wifiVar) l.push({ ad: "Wi‑Fi", kod: Tema.i.wifi, is: "ayar:wifi" })
            if (dd.btVar) l.push({ ad: "Bluetooth", kod: Tema.i.bt, is: "ayar:bluetooth" })
            if (dd.pil >= 0) l.push({ ad: "Pil", kod: Tema.i.pil, is: "ayar:pil" })
        }
        if (Sistem.yeniPencereVar(id)) l.push({ ad: "Yeni Pencere", kod: Tema.i.pencere, is: "yeni" })
        if (menuDock) l.push({ ad: "Dock'tan Kaldır", kod: Tema.i.eksi, is: "dockCikar" })
        else if (dock.length < dockEnFazla) l.push({ ad: "Dock'a Ekle", kod: Tema.i.dock, is: "dockEkle" })
        if (p) l.push({ ad: "Uygulamayı Kapat", kod: Tema.i.kapat, is: "kapat", tehlike: true })
        l.push({ ad: "Ana Ekranı Düzenle", kod: Tema.i.izgara, is: "duzenle" })
        return l
    }
    function menuEylem(is_) {
        var u = menuUyg
        menuKapat()
        if (!u) return
        var dk = dockKimlikleri.slice()
        if (is_.indexOf("ayar:") === 0) Sistem.ayarlariAc(is_.slice(5))
        else if (is_ === "yeni") Sistem.yeniPencere(u.id)
        else if (is_ === "dockEkle") { if (dk.indexOf(u.id) < 0) { dk.push(u.id); Sistem.ayarla("mobil_dock", dk) } }
        else if (is_ === "dockCikar") Sistem.ayarla("mobil_dock", dk.filter(function (x) { return x !== u.id }))
        else if (is_ === "kapat") { var p = kabuk.uygulamaPenceresi(u.id); if (p) Mobil.kapat(p.id) }
        else if (is_ === "duzenle") kabuk.duzenleme = true
        else if (is_ === "adlandir") klasorAc(u.id, true)
    }
    Connections {
        target: kabuk
        function onDuzenlemeChanged() { if (!kabuk.duzenleme) { w.surukleBitir(); w.widgetSecici = false } else w.menuKapat() }
        function onEvdeChanged() {
            w.menuKapat()
            if (!kabuk.evde) w.klasorKapat()
            if (kabuk.evde) { w.acilisBitir(); w.donusBasla() }
        }
        // Kilit açılınca ana ekran, kilit ekranı yukarı kayarken büyükten yerine oturur (iOS)
        function onKilitliChanged() { if (!kabuk.kilitli && kabuk.evde) w.donusBasla() }
    }
    property bool widgetSecici: false

    // ── Duvar kâğıdı (sayfa değişiminde paralaks) ─────────────
    readonly property real sayfaKonum: sayfaGorunumu.count > 1 ? sayfaGorunumu.contentX / Math.max(1, sayfaGorunumu.contentWidth - w.width) : 0
    // Hareket durumları (hepsi yalnız ölçek/saydamlık sürer; doku boyutu değişmez → kare başına yeniden çizim yok):
    //   aramaT  Spotlight çekilişi (parmakla doğrudan; açılışı kabuk.aramaAc canlandırır)
    //   menuT   hızlı eylem menüsü açıkken ızgara geri çekilir
    //   acilisZ uygulama açılırken ızgara, dokunulan simgeye doğru yakınlaşır
    readonly property real aramaT: kabuk.aramaIlerleme
    property real menuT: w.menuUyg ? 1 : 0
    Behavior on menuT { Gecis { tur: "orta" } }
    readonly property real acilisZ: w.acilisEtkin && !Hareket.azalt ? Math.min(1, acilisYay.deger) : 0
    Item {
        id: icerik
        anchors.fill: parent
        clip: true
        // Uygulama açılışı sürerken ızgara kartın arkasında kalır; kart sönerken (devir) altındaki pencere görünsün diye gizlenir.
        // Ana ekran dışından açılışta (bildirim, Spotlight) ızgara hiç görünmez, yalnız kart.
        visible: kabuk.evde || (w.acilisEtkin && acilis.evden && !w.devirde)
        DuvarResmi {
            readonly property real pay: w.sayfalar.length > 1 && !Hareket.azalt ? w.width * 0.05 : 0
            x: -pay * w.sayfaKonum; width: w.width + pay; height: parent.height
            kaydirY: kabuk.ustYukseklik; ekranBoy: kabuk.ekranBoy
            scale: (1 + 0.04 * w.aramaT) * (1 + 0.03 * w.acilisZ) * (Hareket.azalt ? 1 : 1 + (katman.donusOlcek - 1) * 0.35)
        }
        // Spotlight çekilirken ve hızlı eylem menüsünde arka plan kararır
        Rectangle { anchors.fill: parent; color: "black"; opacity: Math.max(0.28 * w.aramaT, 0.3 * w.menuT, 0.4 * w.klasorT) }
    }

    // Uygulamadan dönüş (iOS): ızgara biraz büyükten yaya oturur, saydamlık hızla dolar. Hareketi Azalt: yalnız solma.
    Yay { id: donusYay; tur: "varsayilan"; deger: 1; esik: 0.0005 }
    NumberAnimation { id: donusSaydam; target: katman; property: "donusO"; from: 0; to: 1; duration: Hareket.sure(220)
                      easing.type: Easing.BezierSpline; easing.bezierCurve: Hareket.egri }
    function donusBasla() {
        if (!Hareket.azalt) { donusYay.koy(1.09); donusYay.git(1, 0) }
        donusSaydam.restart()
    }

    Item {
        id: katman
        anchors.fill: parent
        visible: icerik.visible
        readonly property real donusOlcek: donusYay.deger
        property real donusO: 1
        // Spotlight çekilirken ızgara geri çekilir; menüde ve klasör açıkken uzaklaşır; uygulama açılırken simgeye yakınlaşır
        scale: donusOlcek * (1 - 0.06 * w.aramaT) * (1 - 0.03 * w.menuT) * (1 - 0.05 * w.klasorT)
        opacity: donusO * (1 - 0.75 * w.aramaT) * (1 - 0.55 * w.klasorT)
        transform: Scale {
            origin.x: acilis.bas.x + acilis.bas.width / 2; origin.y: acilis.bas.y + acilis.bas.height / 2
            xScale: 1 + 0.12 * w.acilisZ; yScale: xScale
        }

        // Aşağı çekince Spotlight (yatay sayfa kaydırmayla karışmaz: yalnız dikey eksen)
        DragHandler {
            id: aramaCek
            target: null
            xAxis.enabled: false
            enabled: !kabuk.duzenleme && !w.menuUyg && w.suruklenen === ""
            dragThreshold: 14
            property real bas: 0
            onActiveChanged: {
                if (active) return
                var v = centroid.velocity.y
                if (kabuk.aramaIlerleme > 0.45 || v > 600) kabuk.aramaAc()
                else aramaGeri.restart()
            }
            onTranslationChanged: if (active && translation.y > 0) kabuk.aramaIlerleme = Math.min(1, translation.y / 170)
        }
        NumberAnimation { id: aramaGeri; target: kabuk; property: "aramaIlerleme"; to: 0; duration: Hareket.sure(240)
                          easing.type: Easing.BezierSpline; easing.bezierCurve: Hareket.cikis }

        // ── Sayfalar ──
        ListView {
            id: sayfaGorunumu
            anchors.fill: parent
            orientation: ListView.Horizontal
            snapMode: ListView.SnapOneItem
            highlightRangeMode: ListView.StrictlyEnforceRange
            boundsBehavior: Flickable.DragOverBounds
            flickDeceleration: 4000
            highlightMoveDuration: 300
            model: w.sayfalar.length
            interactive: w.sayfalar.length > 1 && w.suruklenen === "" && !w.menuUyg
            clip: false
            delegate: Item {
                id: sayfa
                required property int index
                width: w.width; height: w.height
                readonly property var ogeler: w.sayfalar[index] || []
                // Sayfa kayarken: ortadan uzaklaştıkça hafif küçülür ve solar (iOS 17)
                readonly property real uzaklik: Math.max(-1, Math.min(1, (x - sayfaGorunumu.contentX) / w.width))
                scale: Tema.azHareket ? 1 : 1 - 0.07 * Math.abs(uzaklik)
                opacity: 1 - 0.45 * Math.abs(uzaklik)
                // Boş alana dokunma: düzenlemeden/menüden çıkış; uzun basma: düzenleme (sayfanın içinde: kaydırmayla uyumlu)
                MouseArea {
                    anchors.fill: parent
                    pressAndHoldInterval: 500
                    onClicked: { if (w.menuUyg) w.menuKapat(); else if (kabuk.duzenleme) kabuk.duzenleme = false }
                    onPressAndHold: if (!kabuk.duzenleme) { kabuk.duzenleme = true; kabuk.titret(18) }
                }

                // İlk sayfa (tablet, yatay): widget sütunu (düzenlerken widget'lar titrer, (−) ile çıkar, + ile eklenir)
                Flickable {
                    visible: sayfa.index === 0 && w.widgetli
                    x: w.kenar + 6; y: w.izgaraUst
                    width: w.hucreEn * 2 - 18
                    // Yükseklik tam sığan son widget'ın altında biter: yarısı kesik (boş kutu gibi görünen) widget kalmaz;
                    // sığmayanlara kaydırarak ulaşılır
                    readonly property real alan: w.izgaraAlt - w.izgaraUst
                    height: {
                        var y = wSutun.yerler, m = wSutun.model, enIyi = 0
                        if (!m || kabuk.duzenleme) return alan
                        for (var i = 0; i < y.length && i < m.count; i++) {
                            if (wSutun.gizli(m.get(i).t)) continue
                            var t = kabuk.wd.tabanlar[m.get(i).b] || [158, 158], alt = y[i].y + t[1] * wSutun.olcek
                            if (alt <= alan + 0.5) enIyi = Math.max(enIyi, alt)
                        }
                        return enIyi > 0 ? enIyi + 2 : alan
                    }
                    contentHeight: wSutun.height + 8
                    clip: true
                    boundsBehavior: Flickable.DragOverBounds
                    WidgetSutun { id: wSutun; width: parent.width; hedef: "bugun"; dugme: false; gorunur: w.visible; duzenleme: kabuk.duzenleme }
                }

                Repeater {
                    model: sayfa.ogeler
                    delegate: Item {
                        id: hucre
                        required property var modelData
                        required property int index
                        readonly property int genel: w.sayfaBasi(sayfa.index) + index
                        readonly property int gorunen: w.gorunenSira(genel) - w.sayfaBasi(sayfa.index)
                        readonly property point yer: w.hucreYeri(sayfa.index, Math.max(0, gorunen))
                        x: yer.x; y: yer.y
                        width: w.hucreEn; height: w.hucreBoy
                        // Sürüklenen simge gizlenmez, saydamlaşır: görünmez olsa dokunuşu (sürüklemeyi) kaybederdi
                        opacity: w.suruklenen === modelData.id || gorunen >= (sayfa.index === 0 ? w.ilkSayfaKapasite : w.sayfaKapasite) ? 0 : 1
                        Behavior on x { enabled: w.suruklenen !== ""; SpringAnimation { spring: 4; damping: 0.42; epsilon: 0.3 } }
                        Behavior on y { enabled: w.suruklenen !== ""; SpringAnimation { spring: 4; damping: 0.42; epsilon: 0.3 } }
                        readonly property bool aday: w.birlesmeAday === modelData.id
                        // Birleşme (iPadOS): üstünde beklenen simgenin arkasında klasör zemini açılır
                        Rectangle {
                            anchors.horizontalCenter: parent.horizontalCenter
                            y: (parent.height - w.simge - 22) / 2 - 2 - (width - w.simge) / 2
                            width: w.simge * 1.22; height: width; radius: width * 0.225
                            color: Tema.koyu ? "#59FFFFFF" : "#80FFFFFF"
                            opacity: hucre.aday && w.birlesmeHazir && !hucre.modelData.klasor ? 1 : 0
                            scale: opacity > 0 ? 1 : 0.7
                            Behavior on opacity { NumberAnimation { duration: 160 } }
                            Behavior on scale { SpringAnimation { spring: 5; damping: 0.4; epsilon: 0.005 } }
                        }
                        UygulamaSimgesi { visible: hucre.modelData.klasor !== true
                                          anchors.horizontalCenter: parent.horizontalCenter; y: (parent.height - height) / 2 - 2
                                          uyg: hucre.modelData; boyut: w.simge
                                          scale: hucre.aday ? (w.birlesmeHazir ? 0.86 : 1.06) : 1
                                          Behavior on scale { SpringAnimation { spring: 5; damping: 0.38; epsilon: 0.005 } } }
                        KlasorSimgesi { visible: hucre.modelData.klasor === true
                                        anchors.horizontalCenter: parent.horizontalCenter; y: (parent.height - height) / 2 - 2
                                        klasor: hucre.modelData; boyut: w.simge
                                        scale: hucre.aday ? (w.birlesmeHazir ? 1.14 : 1.06) : 1
                                        Behavior on scale { SpringAnimation { spring: 5; damping: 0.38; epsilon: 0.005 } } }
                    }
                }
            }
        }

        // ── Sayfa noktaları (iOS: aşağı çekmenin ipucu yerine sayfa sayısı) ──
        Row {
            anchors.horizontalCenter: parent.horizontalCenter
            y: w.dockY - 22
            spacing: 9
            visible: w.sayfalar.length > 1
            Repeater {
                model: w.sayfalar.length
                delegate: Rectangle {
                    required property int index
                    readonly property bool secili: index === sayfaGorunumu.currentIndex
                    width: secili ? 18 : 7; height: 7; radius: 3.5
                    color: secili ? "white" : "#73FFFFFF"
                    Behavior on width { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
                    Behavior on color { ColorAnimation { duration: 160 } }
                    MouseArea { anchors.fill: parent; anchors.margins: -8; onClicked: sayfaGorunumu.currentIndex = index }
                }
            }
        }

        // ── Dock ──
        Item {
            id: dockKutu
            readonly property int bosluk: w.genis ? 16 : 14
            readonly property bool yerAc: w.dockHedef && !w.dockKaynak && w.dock.length < w.dockEnFazla
            readonly property int sayi: w.dock.length + w.sonAcik.length + (yerAc ? 1 : 0)
            width: sayi * w.simge + (sayi - 1) * bosluk + 2 * bosluk + (w.sonAcik.length ? bosluk + 1 : 0)
            Behavior on width { SpringAnimation { spring: 4; damping: 0.45; epsilon: 0.3 } }
            height: w.dockBoy
            anchors.horizontalCenter: parent.horizontalCenter
            y: w.dockY
            visible: sayi > 0 || kabuk.duzenleme
            scale: w.dockHedef && !w.dockKaynak ? 1.03 : 1
            Behavior on scale { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
            BuzluCam { anchors.fill: parent; radius: w.genis ? 28 : 30; ekranX: dockKutu.x; ekranY: dockKutu.y + kabuk.ustYukseklik
                       renk: Tema.koyu ? "#661C1C1E" : "#73F2F2F7" }
            Row {
                x: dockKutu.bosluk; anchors.verticalCenter: parent.verticalCenter
                spacing: dockKutu.bosluk
                Repeater { model: w.dock; delegate: UygulamaSimgesi { required property var modelData; uyg: modelData; boyut: w.simge; adGoster: false; dockte: true
                                                                    opacity: w.suruklenen === modelData.id ? 0 : 1 } }
                Item { visible: dockKutu.yerAc; width: w.simge; height: w.simge }
                Rectangle { visible: w.sonAcik.length > 0; width: 1; height: w.simge * 0.8; anchors.verticalCenter: parent.verticalCenter
                            color: Tema.koyu ? "#40FFFFFF" : "#33000000" }
                Repeater { model: w.sonAcik; delegate: UygulamaSimgesi { required property var modelData; uyg: modelData; boyut: w.simge; adGoster: false } }
            }
        }

        // ── Düzenleme kipi düğmeleri ──
        Row {
            visible: opacity > 0
            opacity: kabuk.duzenleme ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: 180 } }
            anchors.right: parent.right; anchors.rightMargin: w.kenar
            y: 6
            spacing: 10
            HapDugme { visible: w.genis && w.yatay; metin: "Widget Ekle"; kod: Tema.i.arti; onTik: w.widgetSecici = true }
            HapDugme { metin: "Bitti"; vurgu: true; onTik: kabuk.duzenleme = false }
        }
    }

    // ── Sürüklenen simge (parmağın altında, büyütülmüş) ──
    UygSimge {
        visible: w.suruklenen !== "" && w.suruklenenUyg !== null && w.suruklenenUyg.klasor !== true
        z: 5
        width: w.simge * 1.12; height: width; boyut: width; plaka: true
        x: w.parmak.x - width / 2; y: w.parmak.y - height / 2
        ad: w.suruklenenUyg ? w.suruklenenUyg.simge || "" : ""
        opacity: 0.94
    }
    KlasorSimgesi {
        visible: w.suruklenen !== "" && w.suruklenenUyg !== null && w.suruklenenUyg.klasor === true
        z: 5
        enabled: false
        klasor: visible ? w.suruklenenUyg : ({ id: "", ad: "", uygulamalar: [] })
        boyut: w.simge; scale: 1.12
        x: w.parmak.x - boyut / 2; y: w.parmak.y - boyut / 2
        opacity: 0.94
    }

    // ── Hızlı eylem menüsü ──
    Item {
        id: menuKatman
        anchors.fill: parent
        z: 3
        visible: w.menuUyg !== null
        MouseArea { anchors.fill: parent; onClicked: w.menuKapat() }
        // Yükselen simge (arka kararırken önde kalır)
        UygSimge {
            x: w.menuYer.x; y: w.menuYer.y
            width: w.menuYer.width; height: width; boyut: width; plaka: true
            ad: w.menuUyg ? w.menuUyg.simge || "" : ""
            scale: menuKatman.visible ? 1.08 : 1
            Behavior on scale { SpringAnimation { spring: 5; damping: 0.4 } }
        }
        Item {
            id: menuKutu
            readonly property bool ustte: w.menuYer.y + w.menuYer.height + 12 + height > w.height - 8
            width: 250; height: menuSutun.height
            x: Math.max(12, Math.min(w.width - width - 12, w.menuYer.x + w.menuYer.width / 2 - width / 2))
            y: ustte ? w.menuYer.y - height - 14 : w.menuYer.y + w.menuYer.height + 14
            transformOrigin: ustte ? Item.Bottom : Item.Top
            scale: menuKatman.visible ? 1 : 0.6
            opacity: menuKatman.visible ? 1 : 0
            Behavior on scale { SpringAnimation { spring: 5; damping: 0.42; epsilon: 0.01 } }
            Behavior on opacity { NumberAnimation { duration: 140 } }
            Rectangle { anchors.fill: parent; radius: 14; color: Tema.koyu ? "#F22C2C2E" : "#F7F2F2F7"
                        border.width: 0.5; border.color: Tema.koyu ? "#33FFFFFF" : "#1A000000" }
            Column {
                id: menuSutun
                width: parent.width
                Repeater {
                    model: w.menuOgeleri
                    delegate: Item {
                        required property var modelData
                        required property int index
                        width: menuSutun.width; height: 46
                        Rectangle { anchors.fill: parent; anchors.margins: 1; radius: 12; color: Tema.koyu ? "#22FFFFFF" : "#14000000"; visible: mf.pressed }
                        Rectangle { visible: index > 0; width: parent.width; height: 0.5; color: Tema.koyu ? "#33FFFFFF" : "#26000000" }
                        Text { x: 16; anchors.verticalCenter: parent.verticalCenter; text: modelData.ad
                               color: modelData.tehlike ? "#FF453A" : Tema.metin; font.family: Tema.yazi; font.pixelSize: 15 }
                        Simge { anchors.right: parent.right; anchors.rightMargin: 16; anchors.verticalCenter: parent.verticalCenter
                                kod: modelData.kod; boyut: 19; color: modelData.tehlike ? "#FF453A" : Tema.metin }
                        MouseArea { id: mf; anchors.fill: parent; onClicked: w.menuEylem(modelData.is) }
                    }
                }
            }
        }
    }

    // ── Klasör görünümü (iPadOS): klasör simgesinden büyüyerek açılır, adı düzenlenir, simge dışarı sürüklenir ──
    property string acikKlasor: ""
    // 0 = simgede, 1 = açık. Yayla sürülür: açılış hafif taşıp oturur, kapanış taşmasız; yarıda tersine dönerse hız korunur
    readonly property real klasorT: klasorYay.deger
    property bool klasorKapaniyor: false
    Yay {
        id: klasorYay
        tur: w.klasorKapaniyor ? "hizli" : "yayli"
        onBitti: if (w.klasorKapaniyor) { w.klasorKapaniyor = false; w.acikKlasor = "" }
    }
    property rect klasorKaynak: Qt.rect(0, 0, 0, 0)
    property bool klasorAdDuzenle: false
    readonly property var acikKlasorOge: acikKlasor ? (klasorOgeleri[acikKlasor] || null) : null
    function klasorAc(k, adlandir) {
        var g = -1
        for (var i = 0; i < izgara.length; i++) if (izgara[i].id === k) { g = i; break }
        if (g < 0) return
        // Klasörün sayfasına geçilir; açılış klasörün simgesinden başlar
        var p = 0
        while (p + 1 < sayfalar.length && g >= sayfaBasi(p + 1)) p++
        if (sayfaGorunumu.currentIndex !== p) sayfaGorunumu.currentIndex = p
        var h = hucreYeri(p, g - sayfaBasi(p))
        klasorKaynak = Qt.rect(h.x + (hucreEn - simge) / 2, h.y + (hucreBoy - simge - 22) / 2 - 2, simge, simge)
        menuKapat()
        acikKlasor = k
        klasorAdDuzenle = adlandir === true
        klasorKapaniyor = false
        klasorYay.git(1)
        kabuk.titret(8)
        if (klasorAdDuzenle) Qt.callLater(function () { klasorAdi_.forceActiveFocus(); klasorAdi_.selectAll() })
    }
    function klasorKapat() {
        if (!acikKlasor || klasorKapaniyor) return
        if (klasorAdi_.activeFocus) klasorAdi_.editingFinished()
        klasorAdDuzenle = false
        klasorKapaniyor = true
        klasorYay.git(0)
    }
    Item {
        id: klasorKatman
        anchors.fill: parent
        z: 2
        visible: w.acikKlasor !== "" && w.acikKlasorOge !== null
        // Klasörden dışarı sürüklenirken görünüm kaybolur (sürükleme sürer, simge ana ekrana bırakılır)
        opacity: w.kaynakKlasor !== "" && w.suruklenen !== "" ? 0 : 1
        Behavior on opacity { NumberAnimation { duration: 200 } }
        MouseArea { anchors.fill: parent; onClicked: w.klasorKapat() }
        readonly property int sut: w.genis ? 4 : 3
        readonly property int adet: w.acikKlasorOge ? w.acikKlasorOge.uygulamalar.length : 0
        readonly property real hucre: w.simge + (w.genis ? 46 : 34)
        readonly property int satirSayi: Math.max(1, Math.min(Math.ceil(adet / sut), Math.floor((w.height * 0.62) / hucre)))
        Item {
            id: klasorPanel
            width: klasorKatman.sut * klasorKatman.hucre + 40
            height: klasorKatman.satirSayi * klasorKatman.hucre + 40
            x: (w.width - width) / 2; y: (w.height - height) / 2 + 18
            // Yakınlaştırma: panel klasör simgesinin yerinden ve boyundan büyüyerek gelir
            // (Hareketi Azalt: yakınlaşma yok, panel yerinde solar)
            readonly property real kucuk: w.klasorKaynak.width / width
            readonly property real yz: Hareket.azalt ? 1 : w.klasorT
            scale: kucuk + (1 - kucuk) * yz
            opacity: Hareket.azalt ? w.klasorT : 1
            transform: Translate {
                x: (w.klasorKaynak.x + w.klasorKaynak.width / 2 - (klasorPanel.x + klasorPanel.width / 2)) * (1 - klasorPanel.yz)
                y: (w.klasorKaynak.y + w.klasorKaynak.height / 2 - (klasorPanel.y + klasorPanel.height / 2)) * (1 - klasorPanel.yz)
            }
            MouseArea { anchors.fill: parent }              // panel içine dokunuş klasörü kapatmasın
            Rectangle { anchors.fill: parent; radius: 38 * (0.6 + 0.4 * Math.min(1, klasorPanel.yz))
                        color: Tema.koyu ? "#EB2A2A2D" : "#F0F2F2F7"; border.width: 0.5; border.color: "#33FFFFFF" }
            Flickable {
                anchors.fill: parent; anchors.margins: 20
                contentHeight: Math.ceil(klasorKatman.adet / klasorKatman.sut) * klasorKatman.hucre
                clip: true
                interactive: contentHeight > height && w.suruklenen === ""
                opacity: Math.max(0, (w.klasorT - 0.35) / 0.65)
                Grid {
                    columns: klasorKatman.sut
                    Repeater {
                        model: w.acikKlasorOge ? w.acikKlasorOge.uygulamalar : []
                        delegate: Item {
                            required property var modelData
                            width: klasorKatman.hucre; height: klasorKatman.hucre
                            UygulamaSimgesi { anchors.horizontalCenter: parent.horizontalCenter; y: (parent.height - height) / 2
                                              uyg: modelData; boyut: w.simge; klasorde: w.acikKlasor; adMetin: Tema.metin
                                              opacity: w.suruklenen === modelData.id ? 0 : 1 }
                        }
                    }
                }
            }
        }
        // Klasör adı: panelin üstünde; dokununca düzenlenir (boş bırakılırsa eski ad kalır)
        TextInput {
            id: klasorAdi_
            anchors.horizontalCenter: parent.horizontalCenter
            y: klasorPanel.y - height - 18
            width: Math.min(w.width - 80, 520)
            horizontalAlignment: TextInput.AlignHCenter
            opacity: w.klasorT
            text: w.acikKlasorOge ? w.acikKlasorOge.ad : ""
            color: "white"; selectionColor: Tema.vurgu; selectedTextColor: "white"
            font.family: Tema.yazi; font.pixelSize: w.genis ? 34 : 28; font.weight: Font.Bold
            maximumLength: 40
            readOnly: !w.klasorAdDuzenle
            Rectangle { z: -1; anchors.centerIn: parent; width: Math.max(parent.contentWidth + 36, 120); height: parent.height + 14; radius: height / 2
                        color: "#40FFFFFF"; visible: w.klasorAdDuzenle }
            MouseArea { anchors.fill: parent; enabled: !w.klasorAdDuzenle
                        onClicked: { w.klasorAdDuzenle = true; klasorAdi_.forceActiveFocus(); klasorAdi_.selectAll() } }
            onAccepted: focus = false
            onEditingFinished: {
                var ad = text.trim(), k = w.acikKlasor
                if (k && ad && w.klasorler[k] && ad !== w.klasorler[k].ad) {
                    var kl = w.klasorKopya(); kl[k].ad = ad; Sistem.ayarla("mobil_klasorler", kl)
                }
                w.klasorAdDuzenle = false
            }
        }
    }

    // ── Widget seçici (düzenleme kipinde "Widget Ekle") ──
    Item {
        anchors.fill: parent
        visible: w.widgetSecici
        MouseArea { anchors.fill: parent; onClicked: w.widgetSecici = false }
        Rectangle { anchors.fill: parent; color: "black"; opacity: 0.35 }
        Item {
            id: secKutu
            width: Math.min(560, w.width - 40); height: Math.min(w.height - 60, 420)
            anchors.centerIn: parent
            scale: w.widgetSecici ? 1 : 0.9
            Behavior on scale { SpringAnimation { spring: 5; damping: 0.45; epsilon: 0.01 } }
            Rectangle { anchors.fill: parent; radius: 22; color: Tema.koyu ? "#F21C1C1E" : "#F7F2F2F7" }
            MouseArea { anchors.fill: parent }        // içerideki dokunuş kapatmasın
            Text { x: 22; y: 18; text: "Widget Ekle"; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 20; font.weight: Font.Bold }
            GridView {
                id: secIzgara
                x: 14; y: 56; width: parent.width - 28; height: parent.height - 70
                clip: true
                cellWidth: width / 3; cellHeight: 112
                model: kabuk.wd.katalog.filter(function (m) { return m.id !== "yigin" && !kabuk.wd.gizli(m.id) && (m.boyutlar || ["k"]).indexOf("k") >= 0 })
                delegate: Item {
                    required property var modelData
                    width: secIzgara.cellWidth; height: secIzgara.cellHeight
                    Rectangle {
                        width: 60; height: 60; radius: 15; anchors.horizontalCenter: parent.horizontalCenter; y: 8
                        color: modelData.renk || Tema.vurgu
                        scale: sf.pressed ? 0.9 : 1
                        Behavior on scale { NumberAnimation { duration: 120 } }
                        Text { anchors.centerIn: parent; text: String.fromCodePoint(parseInt(modelData.simge || "F0570", 16))
                               color: "white"; font.family: Tema.mdi; font.pixelSize: 32 }
                    }
                    Text { y: 76; width: parent.width - 8; x: 4; horizontalAlignment: Text.AlignHCenter; elide: Text.ElideRight
                           text: modelData.ad; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 13 }
                    MouseArea { id: sf; anchors.fill: parent
                                onClicked: { kabuk.wd.ekle("bugun", modelData.id, "k"); w.widgetSecici = false; kabuk.titret(12) } }
                }
            }
        }
    }

    // ── Uygulama açılışı (iOS): dokunulan simgenin yerinden ekranı dolduran kart (yay, ~0,4 sn). Yeni açılışta pencere
    // gelene dek ortada uygulamanın simgesi durur (açılış ekranı); açık uygulamaya dönüşte kartta son görüntüsü vardır
    // ve pencere kartın altında öne gelir. Kart dolunca ve pencere hazırsa kart söner (devir), ızgara gizlenir.
    // phoc uygulama yüzeyini kendisi çizer, kabuk onu dönüştüremez: hareket bu vekil kartla yapılır.
    // Yalnız konum/boyut/saydamlık değişir; simge dokusu sabit boyda (her karede yeniden çizim yok).
    // Hareketi Azalt: kart büyümez, tam ekranda solarak belirir.
    property bool acilisEtkin: false
    readonly property bool devirde: devirAnim.running
    function acilisBasla(kimlik, yer, acikti) {
        if (!yer || yer.width <= 0) yer = Qt.rect(w.width / 2 - simge / 2, w.height / 2 - simge / 2 + kabuk.ustYukseklik, simge, simge)
        devirAnim.stop()
        acilis.kimlik = kimlik; acilis.acikti = acikti; acilis.evden = kabuk.evde
        acilis.bas = Qt.rect(yer.x, yer.y - kabuk.ustYukseklik, yer.width, yer.height)
        acilis.devirSaydam = 1
        acilisYay.koy(0)
        acilisEtkin = true
        acilisYay.git(1, 0)
    }
    // Kart doldu ve pencere geldi (ya da açık uygulamaydı) → kart söner
    function acilisDevret() {
        if (!acilisEtkin || devirAnim.running || acilisYay.deger < 0.96) return
        if (acilis.acikti || kabuk.aciliyor === "") devirAnim.restart()
    }
    function acilisBitir() { devirAnim.stop(); acilisYay.dur(); acilisEtkin = false }
    Yay { id: acilisYay; tur: "varsayilan"; onDegerChanged: w.acilisDevret(); onBitti: w.acilisDevret() }
    SequentialAnimation {
        id: devirAnim
        NumberAnimation { target: acilis; property: "devirSaydam"; to: 0; duration: Hareket.sure(170)
                          easing.type: Easing.BezierSpline; easing.bezierCurve: Hareket.egri }
        ScriptAction { script: w.acilisEtkin = false }
    }
    Connections {
        target: kabuk
        function onAciliyorChanged() {
            if (kabuk.aciliyor !== "") w.acilisBasla(kabuk.aciliyor, kabuk.aciliyorYer, false)
            else w.acilisDevret()
        }
        function onUygulamaAciliyor(kimlik, yer, acikti) { if (acikti) w.acilisBasla(kimlik, yer, true) }
    }
    Item {
        id: acilis
        z: 6
        visible: w.acilisEtkin
        property string kimlik: ""
        property bool acikti: false
        property bool evden: true
        property rect bas: Qt.rect(0, 0, 0, 0)
        property real devirSaydam: 1
        readonly property real t: Hareket.azalt ? 1 : acilisYay.deger
        x: bas.x * (1 - t); y: bas.y * (1 - t)
        width: bas.width + (w.width - bas.width) * t
        height: bas.height + (w.height - bas.height) * t
        opacity: (Hareket.azalt ? Math.min(1, acilisYay.deger) : 1) * devirSaydam
        readonly property string resim: acikti && kimlik ? Mobil.kart(kimlik) : ""
        Rectangle {
            anchors.fill: parent
            radius: (w.simge * 0.225) * Math.max(0, 1 - acilis.t) + 12 * Math.min(1, acilis.t)
            color: Tema.zemin
        }
        // Açık uygulamanın son görüntüsü (değiştirici kartıyla aynı küçük resim): kart büyürken belirir
        Image {
            anchors.fill: parent
            source: acilis.resim
            fillMode: Image.PreserveAspectCrop
            asynchronous: false; cache: false; smooth: true
            visible: status === Image.Ready
            opacity: Math.max(0, Math.min(1, (acilis.t - 0.15) * 2))
        }
        // boyut (doku çözünürlüğü) sabit: canlandırmada değişirse her karede simge yeniden çizdirilir, işlemci kilitlenir
        UygSimge {
            anchors.centerIn: parent; boyut: Math.round(w.simge * 1.3); plaka: true
            // simgenin boyundan açılış ekranındaki boya (ızgara simgesinin 1,3 katı)
            scale: (acilis.bas.width + (boyut - acilis.bas.width) * Math.min(1, acilis.t)) / Math.max(1, boyut)
            opacity: acilis.acikti && acilis.resim ? 1 - Math.min(1, acilis.t * 2) : 1
            ad: (Sistem.uygulama(acilis.kimlik) || {}).simge || ""
        }
    }

    // ── Hap düğme (Bitti / Widget Ekle) ──
    component HapDugme: Item {
        id: hd
        property string metin: ""
        property int kod: 0
        property bool vurgu: false
        signal tik()
        width: hr.implicitWidth + 28; height: 34
        scale: hm.pressed ? 0.93 : 1
        Behavior on scale { NumberAnimation { duration: 120 } }
        Rectangle { anchors.fill: parent; radius: 17; color: hd.vurgu ? "#E6FFFFFF" : "#59000000"
                    border.width: hd.vurgu ? 0 : 0.5; border.color: "#40FFFFFF" }
        Row {
            id: hr
            anchors.centerIn: parent; spacing: 6
            Simge { visible: hd.kod !== 0; kod: hd.kod; boyut: 16; color: hd.vurgu ? "#1D1D1F" : "white"; anchors.verticalCenter: parent.verticalCenter }
            Text { text: hd.metin; color: hd.vurgu ? "#1D1D1F" : "white"; font.family: Tema.yazi; font.pixelSize: 14; font.weight: Font.DemiBold
                   anchors.verticalCenter: parent.verticalCenter }
        }
        MouseArea { id: hm; anchors.fill: parent; anchors.margins: -6; onClicked: hd.tik() }
    }

    // ── Klasör simgesi: yarı saydam kare içinde ilk dokuz uygulamanın küçük simgesi ──
    component KlasorSimgesi: Item {
        id: ks
        property var klasor: ({ id: "", ad: "", uygulamalar: [] })
        property int boyut: 60
        width: boyut; height: boyut + 22
        readonly property real faz: (Math.abs((klasor.id || "").length * 41 % 13) / 13)
        readonly property int rozet: {
            var r = Sistem.rozetler || {}, t = 0
            ;(klasor.uygulamalar || []).forEach(function (u) { if (r[u.id] && r[u.id].sayi > 0) t += r[u.id].sayi })
            return t
        }
        Item {
            id: kplaka
            width: ks.boyut; height: ks.boyut
            // Klasör açıkken simgesi boş görünür (içerik büyüyen panelde)
            opacity: w.acikKlasor === ks.klasor.id ? 1 - w.klasorT : 1
            // Basınca küçülür (iOS 0,92), bırakınca yayla yerine oturur
            scale: kfa.pressed && !kabuk.duzenleme ? Hareket.basma : 1
            Behavior on scale { NumberAnimation { duration: kfa.pressed ? 90 : Hareket.sure(300); easing.type: Easing.OutBack; easing.overshoot: 2.2 } }
            SequentialAnimation on rotation {
                running: kabuk.duzenleme && w.visible && !Tema.azHareket
                loops: Animation.Infinite
                NumberAnimation { to: -2.2; duration: 115 + 30 * ks.faz; easing.type: Easing.InOutSine }
                NumberAnimation { to: 2.2; duration: 115 + 30 * ks.faz; easing.type: Easing.InOutSine }
                onRunningChanged: if (!running) kplaka.rotation = 0
            }
            Rectangle { anchors.fill: parent; radius: ks.boyut * 0.225
                        color: Tema.koyu ? "#5C3A3A3C" : "#73FFFFFF"; border.width: 0.5; border.color: "#40FFFFFF" }
            Grid {
                anchors.centerIn: parent
                columns: 3; spacing: Math.round(ks.boyut * 0.045)
                Repeater {
                    model: (ks.klasor.uygulamalar || []).slice(0, 9)
                    delegate: UygSimge { required property var modelData
                                         width: Math.round(ks.boyut * 0.25); height: width; boyut: width; plaka: true; ad: modelData.simge || "" }
                }
            }
            Rectangle {
                visible: ks.rozet > 0 && !kabuk.duzenleme
                x: parent.width - width * 0.7; y: -5
                width: Math.max(height, krz.implicitWidth + 10); height: 22; radius: 11; color: "#FF3B30"
                Text { id: krz; anchors.centerIn: parent; text: ks.rozet > 99 ? "99+" : String(ks.rozet)
                       color: "white"; font.family: Tema.yazi; font.pixelSize: 13; font.weight: Font.DemiBold }
            }
        }
        Text {
            y: ks.boyut + 6; width: ks.boyut + 34; x: -17
            horizontalAlignment: Text.AlignHCenter; elide: Text.ElideRight
            text: ks.klasor.ad || ""; color: "white"; style: Text.Raised; styleColor: "#59000000"
            font.family: Tema.yazi; font.pixelSize: w.genis ? 12 : 11; font.weight: Font.Medium
        }
        MouseArea {
            id: kfa
            anchors.fill: kplaka
            pressAndHoldInterval: 420
            preventStealing: kabuk.duzenleme
            property point bas: Qt.point(0, 0)
            property bool tasiyor: false
            onPressed: (m) => { bas = Qt.point(m.x, m.y); tasiyor = false }
            onPressAndHold: {
                if (kabuk.duzenleme) return
                var p = kplaka.mapToItem(null, 0, 0)
                w.menuAc(ks.klasor, Qt.rect(p.x, p.y, ks.boyut, ks.boyut), false)
            }
            onPositionChanged: (m) => {
                if (!tasiyor && kabuk.duzenleme && Math.abs(m.x - bas.x) + Math.abs(m.y - bas.y) > 10) {
                    tasiyor = true
                    var p0 = mapToItem(null, m.x, m.y)
                    w.surukleBasla(ks.klasor, false, p0.x, p0.y)
                }
                if (tasiyor) { var p = mapToItem(null, m.x, m.y); w.surukleTasi(p.x, p.y) }
            }
            onReleased: if (tasiyor) { tasiyor = false; w.surukleBitir() }
            onCanceled: if (tasiyor) { tasiyor = false; w.surukleBitir() }
            onClicked: if (!w.menuUyg) w.klasorAc(ks.klasor.id, false)
        }
        Accessible.role: Accessible.Button
        Accessible.name: "Klasör: " + (ks.klasor.ad || "")
        Accessible.onPressAction: w.klasorAc(ks.klasor.id, false)
    }

    // ── Uygulama simgesi (ızgara ve dock) ──
    component UygulamaSimgesi: Item {
        id: us
        property var uyg: ({})
        property int boyut: 60
        property bool adGoster: true
        property bool dockte: false
        property string klasorde: ""            // klasör görünümündeki simge: sürükleyince klasörden çıkar
        property color adMetin: "white"
        width: boyut; height: boyut + (adGoster ? 22 : 0)
        readonly property bool acik: kabuk.uygulamaPenceresi(uyg.id) !== null
        // Düzenleme kipi: her simge biraz farklı hızda titrer (iOS)
        readonly property real faz: (Math.abs((uyg.id || "").length * 37 % 11) / 11)
        Item {
            id: plaka
            width: us.boyut; height: us.boyut
            // Basınca küçülür (iOS 0,92), bırakınca yayla yerine oturur
            scale: fa.pressed && !kabuk.duzenleme ? Hareket.basma : 1
            Behavior on scale { NumberAnimation { duration: fa.pressed ? 90 : Hareket.sure(300); easing.type: Easing.OutBack; easing.overshoot: 2.2 } }
            SequentialAnimation on rotation {
                running: kabuk.duzenleme && w.visible && !Tema.azHareket
                loops: Animation.Infinite
                NumberAnimation { to: -2.2; duration: 115 + 30 * us.faz; easing.type: Easing.InOutSine }
                NumberAnimation { to: 2.2; duration: 115 + 30 * us.faz; easing.type: Easing.InOutSine }
                onRunningChanged: if (!running) plaka.rotation = 0
            }
            // Simge gölgesi (hafif: tek yarı saydam katman, efekt yok)
            Rectangle { x: 1; y: 2; width: parent.width - 2; height: parent.height - 1; radius: us.boyut * 0.225; color: "#26000000" }
            UygSimge { anchors.fill: parent; boyut: us.boyut; plaka: true; ad: us.uyg.simge || "" }
            Rectangle { anchors.fill: parent; radius: us.boyut * 0.225; color: "#000000"; opacity: fa.pressed && !kabuk.duzenleme ? 0.25 : 0 }
            // Rozet (okunmamış ileti, güncelleme…)
            Rectangle {
                readonly property var r: (Sistem.rozetler || {})[us.uyg.id]
                visible: !!r && r.sayi > 0 && !kabuk.duzenleme
                x: parent.width - width * 0.7; y: -5
                width: Math.max(height, rz.implicitWidth + 10); height: 22; radius: 11
                color: "#FF3B30"
                Text { id: rz; anchors.centerIn: parent; text: parent.r ? (parent.r.sayi > 99 ? "99+" : String(parent.r.sayi)) : ""
                       color: "white"; font.family: Tema.yazi; font.pixelSize: 13; font.weight: Font.DemiBold }
            }
        }
        // Dock'ta açık uygulamanın altında küçük nokta
        Rectangle { visible: !us.adGoster && us.acik; width: 4; height: 4; radius: 2; color: Tema.koyu ? "#CCFFFFFF" : "#99000000"
                    anchors.horizontalCenter: parent.horizontalCenter; y: us.boyut + 5 }
        Text {
            visible: us.adGoster
            y: us.boyut + 6; width: us.boyut + 34; x: -17
            horizontalAlignment: Text.AlignHCenter; elide: Text.ElideRight
            text: us.uyg.ad || ""; color: us.adMetin; style: us.adMetin === "#ffffff" ? Text.Raised : Text.Normal; styleColor: "#59000000"
            font.family: Tema.yazi; font.pixelSize: w.genis ? 12 : 11; font.weight: Font.Medium
        }
        MouseArea {
            id: fa
            anchors.fill: plaka
            pressAndHoldInterval: 420
            preventStealing: kabuk.duzenleme || w.menuUyg !== null
            property point bas: Qt.point(0, 0)
            property bool tasiyor: false
            function ekranda(mx, my) { var p = mapToItem(null, mx, my); return p }
            onPressed: (m) => { bas = Qt.point(m.x, m.y); tasiyor = false }
            onPressAndHold: (m) => {
                if (kabuk.duzenleme) return
                var p = plaka.mapToItem(null, 0, 0)
                w.menuAc(us.uyg, Qt.rect(p.x, p.y, us.boyut, us.boyut), us.dockte)
            }
            onPositionChanged: (m) => {
                var uzak = Math.abs(m.x - bas.x) + Math.abs(m.y - bas.y)
                // Düzenlemede doğrudan; menü açıkken basılı sürüklemek de düzenlemeyi açar ve simgeyi taşır (iOS)
                if (!tasiyor && uzak > 10 && (kabuk.duzenleme || w.menuUyg !== null)) {
                    tasiyor = true
                    w.menuKapat()
                    var p0 = ekranda(m.x, m.y)
                    w.surukleBasla(us.uyg, us.dockte, p0.x, p0.y, us.klasorde)
                }
                if (tasiyor) { var p = ekranda(m.x, m.y); w.surukleTasi(p.x, p.y) }
            }
            onReleased: if (tasiyor) { tasiyor = false; w.surukleBitir() }
            onCanceled: if (tasiyor) { tasiyor = false; w.surukleBitir() }
            onClicked: {
                if (kabuk.duzenleme || w.menuUyg) return
                kabuk.titret(Hareket.titresim)
                var p = plaka.mapToItem(null, 0, 0)
                kabuk.uygulamaAc(us.uyg.id, Qt.rect(p.x, p.y + kabuk.ustYukseklik, us.boyut, us.boyut))
            }
        }
        Accessible.role: Accessible.Button
        Accessible.name: us.uyg.ad || ""
        Accessible.onPressAction: kabuk.uygulamaAc(us.uyg.id)
    }
}
