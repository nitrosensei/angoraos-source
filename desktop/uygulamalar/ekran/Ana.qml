import QtQuick
import QtQml
import Angora

// Ekran Alıntısı (Windows'taki Win+Shift+S gibi). Kısayolla açılır, ekranı dondurur, alan seçtirir.
// Fotoğraf: fare bırakıldığı an alınır → panoya + ~/Resimler/Ekran Görüntüleri + bildirim (Düzenle / Klasörü Aç).
// Video: alan seçilir → Başlat → 3‑2‑1 → kayıt (Duraklat / Durdur) → dosya panoya + ~/Videolar/Ekran Kayıtları.
// Argümanlar: --alan (varsayılan), --video, --tam (Print), --pencere (Meta+Print), --duzenle <yol>, --arka (yerleşik bekle)
// Koordinatlar: tüm ekranları kapsayan mantıksal genel koordinat (KWin ile aynı); Ekran.olcek ile piksele çevrilir.
QtObject {
    id: ek

    // ── Seçim katmanı durumu ──────────────────────────────────
    property bool acik: false
    property string kip: "foto"                 // foto | video
    property string sekil: "dikdortgen"         // dikdortgen | pencere | tam | serbest
    property var secim: null                    // {x, y, en, boy}
    property bool surukleniyor: false
    property string tutamak: ""                 // yeni | tasi | k g d b kb kd gb gd (video alanı ayarlama)
    property point bas: Qt.point(0, 0)
    property var basSecim: null
    property var basEkran: null
    property bool videoSecildi: false
    property var kement: []
    property point fare: Qt.point(-10000, -10000)
    property int geriSayim: 0                   // fotoğraf gecikmesi
    property var kayitAlani: null
    property int kayitGeriSayim: 0
    property var duzenleyici: null

    readonly property var ekranlar: Qt.application.screens
    readonly property var anaEkran: ekranlar.length ? ekranlar[0] : null
    readonly property var fareEkrani: ekranBul(fare.x, fare.y)
    readonly property var farePencere: {
        if (sekil !== "pencere" || videoSecildi) return null
        var l = Ekran.pencereler
        for (var i = l.length - 1; i >= 0; i--) {
            var p = l[i]
            if (fare.x >= p.x && fare.x < p.x + p.en && fare.y >= p.y && fare.y < p.y + p.boy) return p
        }
        return null
    }
    // Parlak (karartılmamış) bölge
    readonly property var parlak: {
        if (sekil === "dikdortgen" || videoSecildi) return secim
        if (sekil === "pencere") return farePencere ? kes(farePencere, kokDik()) : (fareEkrani ? ekranDik(fareEkrani) : null)
        if (sekil === "tam") return fareEkrani ? ekranDik(fareEkrani) : null
        return null
    }

    // ── Yardımcılar ───────────────────────────────────────────
    function ekranBul(gx, gy) {
        for (var i = 0; i < ekranlar.length; i++) {
            var s = ekranlar[i]
            if (gx >= s.virtualX && gx < s.virtualX + s.width && gy >= s.virtualY && gy < s.virtualY + s.height) return s
        }
        return null
    }
    function ekranDik(s) { return { x: s.virtualX, y: s.virtualY, en: s.width, boy: s.height } }
    function kokDik() { return { x: Ekran.kokX, y: Ekran.kokY, en: Ekran.kokEn, boy: Ekran.kokBoy } }
    function kes(a, b) {
        var x = Math.max(a.x, b.x), y = Math.max(a.y, b.y)
        var r = Math.min(a.x + a.en, b.x + b.en), t = Math.min(a.y + a.boy, b.y + b.boy)
        return { x: x, y: y, en: Math.max(0, r - x), boy: Math.max(0, t - y), id: a.id || "", ad: a.ad || "" }
    }
    function piksel(v) { return Math.round(v * Ekran.olcek) }

    // ── Açma / kapama ─────────────────────────────────────────
    function istek(a) {
        var l = a || []
        var i = l.indexOf("--duzenle")
        if (i >= 0 && i + 1 < l.length) { Ekran.duzenle(l[i + 1]); return }
        if (l.indexOf("--arka") >= 0) { Ekran.kalici(); return }
        if (l.indexOf("--tam") >= 0) { Ekran.tamEkran(); return }
        if (l.indexOf("--pencere") >= 0) { Ekran.etkinPencere(); return }
        ac(l.indexOf("--video") >= 0 ? "video" : "foto")
    }
    function ac(k) {
        if (k === "video" && Ekran.kayitDurum !== "") {        // Meta+Shift+R kayıt sırasında: durdur
            Ekran.kayitKomut(Ekran.kayitDurum === "kayit" || Ekran.kayitDurum === "duraklatildi" ? "dur" : "iptal")
            return
        }
        if (acik) { kipSec(k); return }
        if (geriSayim > 0 || kayitGeriSayim > 0) return
        Ekran.yakala(k)
    }
    function sifirla() {
        secim = null; videoSecildi = false; kement = []; surukleniyor = false; tutamak = ""
    }
    function kapat() { acik = false; sifirla() }
    function kipSec(k) { if (kip !== k) { kip = k; if (k === "video" && sekil === "serbest") sekil = "dikdortgen"; sifirla() } }
    function sekilSec(s) { if (sekil !== s) { sekil = s; sifirla() } }

    // ── Fare ──────────────────────────────────────────────────
    function sinir() {   // video tek ekranda kaydedilir; fotoğraf tüm ekranlara yayılabilir
        return kip === "video" && basEkran ? ekranDik(basEkran) : kokDik()
    }
    function sinirla(r) {
        var b = sinir()
        var x = Math.max(b.x, Math.min(r.x, b.x + b.en)), y = Math.max(b.y, Math.min(r.y, b.y + b.boy))
        var sa = Math.max(b.x, Math.min(r.x + r.en, b.x + b.en)), al = Math.max(b.y, Math.min(r.y + r.boy, b.y + b.boy))
        return { x: x, y: y, en: sa - x, boy: al - y }
    }
    function tutamakBul(gx, gy) {
        if (!videoSecildi || !secim) return ""
        var s = secim, e = 9
        var sol = Math.abs(gx - s.x) <= e, sag = Math.abs(gx - s.x - s.en) <= e
        var ust = Math.abs(gy - s.y) <= e, alt = Math.abs(gy - s.y - s.boy) <= e
        var icX = gx > s.x - e && gx < s.x + s.en + e, icY = gy > s.y - e && gy < s.y + s.boy + e
        if (ust && sol) return "kb"
        if (ust && sag) return "kd"
        if (alt && sol) return "gb"
        if (alt && sag) return "gd"
        if (ust && icX) return "k"
        if (alt && icX) return "g"
        if (sol && icY) return "b"
        if (sag && icY) return "d"
        if (gx > s.x && gx < s.x + s.en && gy > s.y && gy < s.y + s.boy) return "tasi"
        return ""
    }

    function basildi(gx, gy) {
        fare = Qt.point(gx, gy)
        bas = Qt.point(gx, gy)
        if (kip === "video" && videoSecildi) {
            var t = tutamakBul(gx, gy)
            if (t !== "") {
                tutamak = t; basSecim = secim; surukleniyor = true
                basEkran = ekranBul(secim.x + secim.en / 2, secim.y + secim.boy / 2)
                return
            }
            if (sekil !== "dikdortgen") { videoSecildi = false; secim = null; return }   // yeniden seçsin
        }
        if (sekil === "dikdortgen") {
            basEkran = ekranBul(gx, gy)
            videoSecildi = false
            secim = { x: gx, y: gy, en: 0, boy: 0 }
            tutamak = "yeni"; surukleniyor = true
        } else if (sekil === "serbest") {
            kement = [gx, gy]; surukleniyor = true
        }
    }
    function suruklendi(gx, gy) {
        fare = Qt.point(gx, gy)
        if (!surukleniyor) return
        if (sekil === "serbest" && !videoSecildi) {
            var n = kement.length
            if (Math.abs(gx - kement[n - 2]) + Math.abs(gy - kement[n - 1]) >= 2) kement = kement.concat([gx, gy])
            return
        }
        if (tutamak === "yeni") {
            secim = sinirla({ x: Math.min(bas.x, gx), y: Math.min(bas.y, gy), en: Math.abs(gx - bas.x), boy: Math.abs(gy - bas.y) })
            return
        }
        var dx = gx - bas.x, dy = gy - bas.y, s = basSecim, b = sinir()
        if (tutamak === "tasi") {
            secim = { x: Math.max(b.x, Math.min(s.x + dx, b.x + b.en - s.en)), y: Math.max(b.y, Math.min(s.y + dy, b.y + b.boy - s.boy)),
                      en: s.en, boy: s.boy }
            return
        }
        var l = s.x, t = s.y, r = s.x + s.en, a = s.y + s.boy
        if (tutamak.indexOf("b") >= 0) l += dx
        if (tutamak.indexOf("d") >= 0) r += dx
        if (tutamak.indexOf("k") >= 0) t += dy
        if (tutamak.indexOf("g") >= 0) a += dy
        secim = sinirla({ x: Math.min(l, r), y: Math.min(t, a), en: Math.max(16, Math.abs(r - l)), boy: Math.max(16, Math.abs(a - t)) })
    }
    function birakildi(gx, gy) {
        fare = Qt.point(gx, gy)
        var surukluydu = surukleniyor
        surukleniyor = false
        if (kip === "video" && videoSecildi && tutamak !== "yeni") { tutamak = ""; return }
        if (sekil === "serbest") {
            var k = kement
            kement = []
            if (!surukluydu || k.length < 8) return
            kapat()
            Ekran.serbestKaydet(k)
            return
        }
        if (sekil === "dikdortgen") {
            tutamak = ""
            if (!surukluydu || !secim) return
            if (secim.en < 4 || secim.boy < 4) { secim = null; return }   // tıklama: Windows gibi bir şey yapma
            if (kip === "foto") { var s = secim; kapat(); Ekran.alanKaydet(s.x, s.y, s.en, s.boy) }
            else videoSecildi = true
            return
        }
        var hedef = parlak
        if (!hedef || hedef.en < 4 || hedef.boy < 4) return
        if (kip === "foto") {
            var p = sekil === "pencere" ? farePencere : null
            kapat()
            if (p) Ekran.pencereKaydet(p.id, hedef.x, hedef.y, hedef.en, hedef.boy)
            else Ekran.alanKaydet(hedef.x, hedef.y, hedef.en, hedef.boy)
        } else {
            var e = ekranBul(hedef.x + hedef.en / 2, hedef.y + hedef.boy / 2)
            secim = e ? kes(hedef, ekranDik(e)) : hedef
            basEkran = e
            videoSecildi = true
        }
    }
    function sagTik() {
        if (surukleniyor) { sifirla(); return }
        kapat()
    }
    function enter() {
        if (kip === "video" && videoSecildi) { kayitBaslat(); return }
        if (kip === "foto") {
            var e = fareEkrani || anaEkran
            if (!e) return
            var r = ekranDik(e)
            kapat()
            Ekran.alanKaydet(r.x, r.y, r.en, r.boy)
        }
    }

    // ── Fotoğraf gecikmesi (Windows: 3/5/10 sn) ───────────────
    function gecikmeli(sn) {
        kapat()
        geriSayim = sn
        gecikmeSayaci.restart()
    }
    property Timer gecikmeSayaci: Timer {
        interval: 1000; repeat: true
        onTriggered: {
            ek.geriSayim--
            if (ek.geriSayim <= 0) { stop(); gecikmeBitti.start() }
        }
    }
    property Timer gecikmeBitti: Timer { interval: 320; onTriggered: Ekran.yakala("foto") }   // sayaç penceresi kapansın

    // ── Video ─────────────────────────────────────────────────
    function kayitBaslat() {
        if (!secim) return
        var a = secim
        kayitAlani = { x: Math.round(a.x), y: Math.round(a.y), en: Math.round(a.en), boy: Math.round(a.boy) }
        kapat()
        Ekran.kayitHazirla(kayitAlani.x, kayitAlani.y, kayitAlani.en, kayitAlani.boy, Ekran.ayar.mik === true, Ekran.ayar.sistem !== false)
    }
    property Timer kayitSayaci: Timer {
        interval: 1000; repeat: true
        onTriggered: {
            ek.kayitGeriSayim--
            if (ek.kayitGeriSayim <= 0) { stop(); kayitBasla.start() }
        }
    }
    property Timer kayitBasla: Timer { interval: 220; onTriggered: if (Ekran.kayitDurum === "hazir") Ekran.kayitKomut("basla") }

    property Connections _ekran: Connections {
        target: Ekran
        function onHazir(k) {
            ek.kip = k
            if (k === "video" && ek.sekil === "serbest") ek.sekil = "dikdortgen"
            ek.sifirla()
            ek.acik = true
        }
        function onKayitDegisti() {
            if (Ekran.kayitDurum === "hazir" && ek.kayitGeriSayim === 0 && !ek.kayitSayaci.running) {
                ek.kayitGeriSayim = 3
                ek.kayitSayaci.restart()
            } else if (Ekran.kayitDurum === "") {
                ek.kayitSayaci.stop(); ek.kayitGeriSayim = 0
            }
        }
        function onDuzenleIstendi(yol) {
            if (ek.duzenleyici) { ek.duzenleyici.yukle(yol); ek.duzenleyici.raise(); ek.duzenleyici.requestActivate(); return }
            ek.duzenleyici = duzenBileseni.createObject(ek, { yol: yol })
        }
    }
    property Connections _uyg: Connections {
        target: Uyg
        function onIstendi(a) { ek.istek(a) }
    }
    property Binding _mesgul: Binding {
        target: Ekran; property: "arayuzAcik"
        value: ek.acik || ek.geriSayim > 0 || ek.kayitGeriSayim > 0 || ek.duzenleyici !== null
    }

    // ── Pencereler ────────────────────────────────────────────
    property Instantiator katmanlar: Instantiator {
        model: ek.ekranlar
        delegate: Secim { required property var modelData; ekran: modelData }
    }
    property var sayac: GeriSayim { }
    property var kayitPenceresi: KayitPenceresi { }
    property Component duzenBileseni: Component {
        Duzenleyici { onClosing: { ek.duzenleyici = null; destroy(300) } }
    }

    Component.onCompleted: istek(Uyg.argumanlar)
}
