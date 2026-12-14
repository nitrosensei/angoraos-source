import QtQuick
import QtQuick.Controls.Basic as C
import QtCore
import Angora

// Metin Düzenleyici: macOS TextEdit hissinde düz metin, kod ve zengin metin (RTF/HTML) düzenleyici.
// Sekmeler, Bul/Değiştir (Türkçe İ/ı doğru), sözdizimi renklendirme, yazım denetimi, Markdown ön izlemesi,
// kendiliğinden taslak (çökme/kapanma sonrası kurtarma), dışarıdan değişen dosyayı fark etme, yazdır/PDF.
// Arka uç 'Metin' (angora/metin_arka.py). Renkler Renkler.qml'de: hepsi Tema'dan, koyu/açık geçiş anında.
Pencere {
    id: p
    title: b ? b.ad : "Metin Düzenleyici"
    altBaslik: !b ? "" : b.degisti ? "Düzenlendi" : b.buyuk ? "Salt okunur" : (b.yol !== "" ? Metin.klasorAdi(b.yol) : "")
    width: 900; height: 660
    minimumWidth: 560; minimumHeight: 380
    kapatKisayolu: false

    Renkler { id: r }

    // ── Ayarlar (tüm belgeler için) ─────────────────────────────
    Settings {
        id: ay
        category: "metin"
        property string aile: "JetBrains Mono"
        property int boyut: 14
        property bool kaydirma: true
        property bool satirNo: true
        property int sekme: 4
        property bool bosluk: true
        property bool yazim: true
        property bool satirVurgu: true
        property bool onizleme: true
        property bool otoKaydet: false
    }
    readonly property var ayar: ({ aile: ay.aile, boyut: ay.boyut, kaydirma: ay.kaydirma, satirNo: ay.satirNo, sekme: ay.sekme,
                                   bosluk: ay.bosluk, yazim: ay.yazim, satirVurgu: ay.satirVurgu, onizleme: ay.onizleme })
    function boyutAyarla(n) { ay.boyut = Math.max(8, Math.min(48, n)) }

    // Tema değişince (koyu/açık, vurgu, yüksek karşıtlık) sözdizimi paleti arka uca gider, belgeler yeniden boyanır
    Connections { target: r; function onArkaPaletChanged() { Metin.paletAyarla(r.arkaPalet) } }

    // ── Belgeler (sekmeler) ─────────────────────────────────────
    property var belgeler: []
    property int etkin: 0
    readonly property var b: belgeler.length > etkin ? belgeler[etkin] : null
    property int _adsiz: 0
    property int _sira: 0
    property bool _kapatOnay: false
    property var sonlar: Metin.sonAcilanlar()
    Connections { target: Metin; function onSonDegisti() { p.sonlar = Metin.sonAcilanlar() } }

    Component { id: belgeBileseni; Belge { } }

    function _rastgele() { return Date.now().toString(36) + Math.random().toString(36).slice(2, 8) }
    function _olustur(kimlik) {
        var o = belgeBileseni.createObject(kap, { renk: r, kimlik: kimlik || _rastgele(), sira: ++_sira })
        o.anchors.fill = kap
        o.ayar = Qt.binding(function () { return p.ayar })
        o.pencereEtkin = Qt.binding(function () { return p.active })
        o.visible = Qt.binding(function () { return p.b === o })
        o.metinDegisti.connect(function () { p._taslakIste(o) })
        o.baglamIstegi.connect(function (gx, gy) { p.baglamMenusu(o, gx, gy) })
        return o
    }
    function _ekle(o) {
        var l = belgeler.slice(); l.push(o)
        belgeler = l
        etkin = l.length - 1
    }
    function yeniBelge() {
        var o = _olustur()
        _adsiz++
        o.adsizAd = _adsiz > 1 ? "Adsız " + _adsiz : "Adsız"
        _ekle(o)
        Qt.callLater(o.odakla)
        return o
    }
    function sec(i) { if (i >= 0 && i < belgeler.length) { etkin = i; Qt.callLater(function () { if (p.b) p.b.odakla() }) } }

    function acDosya(y, kod, zengin) {
        y = Metin.yerelYol(y)
        for (var i = 0; i < belgeler.length; i++) if (belgeler[i].yol === y) { sec(i); return }
        var bi = Metin.bilgi(y)
        if (!bi.var) { iletisim.bilgi("“" + Metin.dosyaAdi(y) + "” açılamadı", "Dosya bulunamadı; taşınmış ya da silinmiş olabilir."); return }
        if (bi.klasor) { secici.acIcin(function (yy) { p.acDosya(yy) }, y); return }
        if (bi.ikili && !zengin && kod === undefined) {
            iletisim.soru("“" + bi.ad + "” bir metin dosyası değil gibi görünüyor",
                          "Bu dosya bir program, resim ya da başka bir biçimde olabilir. Açarsanız anlamsız karakterler görürsünüz; kaydederseniz bozulabilir.",
                          "Yine de Aç", function () { p.acDosya(y, "") })
            return
        }
        var o = b && b.bos ? b : null
        var yeni = !o
        if (yeni) o = _olustur()
        var h = o.ac(y, kod || "", zengin)
        if (h !== "") {
            if (yeni) o.destroy()
            iletisim.bilgi("“" + Metin.dosyaAdi(y) + "” açılamadı", h)
            return
        }
        if (yeni) _ekle(o)
        else { var l = belgeler.slice(); belgeler = l }        // sekme adı tazelensin
        Metin.taslakSil(o.kimlik)
        Qt.callLater(o.odakla)
    }
    function acDiyalog() { secici.acIcin(function (y) { p.acDosya(y) }, b && b.yol ? Metin.klasor(b.yol) : "") }

    // ── Kaydetme ────────────────────────────────────────────────
    function kaydet(o, sonra) {
        if (!o || o.buyuk) return
        if (o.yol === "" || o.farkliKaydetGerek || !o.yazilabilir) { farkliKaydet(o, sonra); return }
        _yaz(o, o.yol, sonra, false)
    }
    function farkliKaydet(o, sonra) {
        if (!o || o.buyuk) return
        var bic = o.zengin ? [{ ad: "Zengin Metin (RTF)", uz: "rtf" }, { ad: "Web Sayfası (HTML)", uz: "html" }, { ad: "Düz Metin (biçimsiz)", uz: "txt" }] : []
        var ad = o.yol !== "" ? Metin.dosyaAdi(o.yol) : o.adsizAd + (o.zengin ? ".rtf" : ".txt")
        if (o.farkliKaydetGerek) ad = ad.replace(/\.(rtf|html?|txt|md)$/i, "") + (o.zengin ? ".rtf" : ".txt")
        var bn = 0
        if (o.zengin) { if (/\.html?$/i.test(ad)) bn = 1; else if (!/\.rtf$/i.test(ad)) bn = 2 }
        secici.kaydetIcin(ad, bic, bn, function (y) { p._yaz(o, y, sonra, true) }, o.yol !== "" ? Metin.klasor(o.yol) : "")
    }
    function _yaz(o, y, sonra, farkli) {
        var h = Metin.kaydet(o.belge(), y, o.kodlama, o.satirSonu, o.zengin)
        if (h !== "") {
            iletisim.soru("“" + Metin.dosyaAdi(y) + "” kaydedilemedi", h, "Farklı Kaydet…", function () { p.farkliKaydet(o, sonra) })
            return false
        }
        if (o.yol !== y) {
            if (o.yol !== "") Metin.birak(o.yol)
            var eskiDil = o.dil
            o.yol = y
            var yeniDil = Metin.dilBul(y, "")
            if (!o.zengin && (eskiDil === "duz" || farkli)) o.dilDegistir(yeniDil)
            p.belgeler = p.belgeler.slice()
        }
        o.farkliKaydetGerek = false; o.yazilabilir = true
        o.mtime = Metin.mtime(y); o.disaridanDegisti = false; o.silindi = false; o.kurtarildi = false
        Metin.taslakSil(o.kimlik)
        if (sonra) sonra()
        return true
    }
    function diskSurumuneDon(o) {
        if (!o || o.yol === "") return
        iletisim.soru("“" + o.ad + "” diskteki son kaydedilen haline döndürülsün mü?", "Kaydedilmemiş değişiklikleriniz kaybolur.", "Geri Döndür",
                      function () { o.yenidenYukle(); Metin.taslakSil(o.kimlik) }, { tehlike: true })
    }

    // ── Kapatma ─────────────────────────────────────────────────
    function kapatSekme(o) {
        if (!o) return
        if (o.degisti) {
            sec(belgeler.indexOf(o))
            kaydetSor.sor(o.ad, o.yol !== "", function () { p.kaydet(o, function () { p._kaldir(o) }) },
                          function () { p._kaldir(o) }, null)
            return
        }
        _kaldir(o)
    }
    function _kaldir(o) {
        var i = belgeler.indexOf(o)
        if (i < 0) return
        if (o.yol !== "" && belgeler.filter(function (x) { return x.yol === o.yol }).length === 1) Metin.birak(o.yol)
        Metin.taslakSil(o.kimlik)
        if (bulCubugu.belge === o) bulCubugu.kapat()
        Metin.belgeBirak(o.belge())
        var l = belgeler.slice(); l.splice(i, 1)
        if (etkin >= l.length) etkin = Math.max(0, l.length - 1)
        else if (i < etkin) etkin--
        belgeler = l
        o.destroy()
        if (l.length === 0) { _kapatOnay = true; p.close() }
        else Qt.callLater(function () { if (p.b) p.b.odakla() })
    }
    function _sirayla() {
        var kirli = belgeler.filter(function (x) { return x.degisti })
        if (!kirli.length) { _kapatOnay = true; p.close(); return }
        var o = kirli[0]
        sec(belgeler.indexOf(o))
        kaydetSor.sor(o.ad, o.yol !== "", function () { p.kaydet(o, p._sirayla) },
                      function () { Metin.degistiIsaretle(o.belge(), false); Metin.taslakSil(o.kimlik); p._sirayla() }, null)
    }
    onClosing: (close) => {
        if (!_kapatOnay && belgeler.some(function (x) { return x.degisti })) { close.accepted = false; _sirayla(); return }
        for (var i = 0; i < belgeler.length; i++) if (!belgeler[i].degisti) Metin.taslakSil(belgeler[i].kimlik)
    }

    // ── Taslaklar (kendiliğinden, çökme/kapanma sonrası kurtarma) ─
    property var _bekleyen: ({})
    function _taslakIste(o) { var t = _bekleyen; t[o.kimlik] = o; _bekleyen = t; taslakZaman.restart() }
    Timer {
        id: taslakZaman; interval: 1500
        onTriggered: {
            var t = p._bekleyen; p._bekleyen = ({})
            for (var k in t) {
                var o = t[k]
                if (p.belgeler.indexOf(o) < 0 || o.buyuk) continue
                if (!o.degisti) { Metin.taslakSil(o.kimlik); continue }
                if (ay.otoKaydet && o.yol !== "" && o.yazilabilir && !o.farkliKaydetGerek && !o.disaridanDegisti
                        && Metin.kaydet(o.belge(), o.yol, o.kodlama, o.satirSonu, o.zengin) === "") {
                    o.mtime = Metin.mtime(o.yol); Metin.taslakSil(o.kimlik); continue
                }
                Metin.taslakKaydet(o.kimlik, o.taslakBilgisi(), o.belge(), o.zengin)
            }
        }
    }

    // ── Dışarıdan değişiklik ────────────────────────────────────
    Connections {
        target: Metin
        function onDosyaDegisti(y, var_) {
            for (var i = 0; i < p.belgeler.length; i++) {
                var o = p.belgeler[i]
                if (o.yol !== y) continue
                if (!var_) o.silindi = true
                else { o.silindi = false; o.disaridanDegisti = true }
            }
        }
    }
    onActiveChanged: if (active) {
        for (var i = 0; i < belgeler.length; i++) {
            var o = belgeler[i]
            if (o.yol === "" || o.disaridanDegisti) continue
            var m = Metin.mtime(o.yol)
            if (m === 0 && !o.silindi) o.silindi = true
            else if (m > o.mtime + 0.001) o.disaridanDegisti = true
        }
    }

    // ── Açılış ──────────────────────────────────────────────────
    Component.onCompleted: {
        Metin.paletAyarla(r.arkaPalet)
        var t = Metin.taslaklar()
        for (var i = 0; i < t.length; i++) {
            var o = _olustur(t[i].kimlik)
            if (o.taslaktan(t[i])) _ekle(o); else { o.destroy(); Metin.taslakSil(t[i].kimlik) }
        }
        _argumanlar(Uyg.argumanlar)
        if (!belgeler.length) yeniBelge()
        Qt.callLater(function () { if (p.b) p.b.odakla() })
    }
    function _argumanlar(a) {
        for (var i = 0; i < a.length; i++) if (a[i] && a[i].charAt(0) !== "-") acDosya(a[i])
    }
    Connections { target: Uyg; function onIstendi(a) { if (a.length) p._argumanlar(a); else p.yeniBelge() } }

    // ── Bağlam menüsü (sağ tık) ─────────────────────────────────
    function baglamMenusu(o, gx, gy) {
        var t = o.duzenleyici, secimVar = t.selectionStart !== t.selectionEnd
        var l = []
        if ((o.zengin || o.dil === "duz" || o.dil === "markdown") && ay.yazim && Metin.yazimHazir && !o.buyuk) {
            var s = Metin.sozcukAt(o.belge(), t.cursorPosition)
            if (s.yanlis) {
                var on = Metin.oneriler(s.kelime)
                if (!on.length) l.push({ yazi: "Öneri yok", devre: true })
                on.forEach(function (x) { l.push({ yazi: x, eylem: function () { t.remove(s.s, s.e); t.insert(s.s, x) } }) })
                l.push({ ayrac: true },
                       { yazi: "“" + s.kelime + "” Sözlüğe Ekle", simge: 0xF00BE, eylem: function () { Metin.sozlugeEkle(s.kelime) } },
                       { yazi: "Yoksay", simge: 0xF0208, eylem: function () { Metin.yoksay(s.kelime) } },
                       { ayrac: true })
            }
        }
        l.push({ yazi: "Kes", simge: Tema.i.kes, kisayol: "Ctrl+X", devre: !secimVar, eylem: function () { t.cut() } },
               { yazi: "Kopyala", simge: Tema.i.kopyala, kisayol: "Ctrl+C", devre: !secimVar, eylem: function () { t.copy() } },
               { yazi: "Yapıştır", simge: Tema.i.yapistir, kisayol: "Ctrl+V", devre: !t.canPaste, eylem: function () { t.paste() } },
               { yazi: "Tümünü Seç", kisayol: "Ctrl+A", eylem: function () { t.selectAll() } },
               { ayrac: true },
               { yazi: secimVar ? "Seçimi Bul" : "Bul…", simge: Tema.i.ara, kisayol: "Ctrl+F", eylem: function () { bulCubugu.ac(false) } })
        if (!o.zengin && Metin.yorumIsareti(o.dil)[0] !== "")
            l.push({ yazi: "Yorum Satırı Yap / Kaldır", simge: 0xF0182, kisayol: "Ctrl+/", eylem: function () { o.yorumYap() } })
        if (o.zengin)
            l.push({ ayrac: true },
                   { yazi: "Kalın", kisayol: "Ctrl+B", tik: !!o.bicimDurum.kalin, eylem: function () { o.bicimUygula("kalin") } },
                   { yazi: "İtalik", kisayol: "Ctrl+I", tik: !!o.bicimDurum.italik, eylem: function () { o.bicimUygula("italik") } },
                   { yazi: "Altı Çizili", kisayol: "Ctrl+U", tik: !!o.bicimDurum.alti, eylem: function () { o.bicimUygula("alti") } })
        menu.goster(gx, gy, l)
    }

    // ── Alt çubuk menüleri ──────────────────────────────────────
    function altMenu(tur, gx, gy) {
        var o = b, l = []
        if (!o) return
        if (tur === "git") { satiraGit(); return }
        if (tur === "dil") {
            l = Metin.diller().map(function (d) { return { yazi: d.ad, tik: d.kimlik === o.dil, eylem: function () { o.dilDegistir(d.kimlik) } } })
        } else if (tur === "sekme") {
            l = [{ yazi: "Boşlukla girinti", tik: ay.bosluk, eylem: function () { ay.bosluk = true } },
                 { yazi: "Sekme karakteriyle girinti", tik: !ay.bosluk, eylem: function () { ay.bosluk = false } },
                 { ayrac: true }]
            ;[2, 4, 8].forEach(function (n) { l.push({ yazi: "Genişlik: " + n, tik: ay.sekme === n, eylem: function () { ay.sekme = n } }) })
        } else if (tur === "kod") {
            var kodlar = Metin.kodlamalar()
            var yeniden = kodlar.map(function (k) { return { yazi: k.ad, tik: k.kimlik === o.kodlama, eylem: function () { p.kodlaYenidenAc(o, k.kimlik) } } })
            var kaydet_ = kodlar.map(function (k) { return { yazi: k.ad, tik: k.kimlik === o.kodlama,
                eylem: function () { if (o.kodlama !== k.kimlik) { o.kodlama = k.kimlik; Metin.degistiIsaretle(o.belge(), true) } } } })
            l = [{ yazi: "Bu kodlamayla yeniden aç", devre: o.yol === "", alt: yeniden },
                 { yazi: "Kaydederken kullan", devre: o.buyuk, alt: kaydet_ }]
        } else if (tur === "ss") {
            l = [["LF", "LF — Linux ve macOS"], ["CRLF", "CRLF — Windows"], ["CR", "CR — eski Mac"]].map(function (x) {
                return { yazi: x[1], tik: o.satirSonu === x[0], eylem: function () { if (o.satirSonu !== x[0]) { o.satirSonu = x[0]; Metin.degistiIsaretle(o.belge(), true) } } } })
        } else if (tur === "bicim") {
            l = [{ yazi: "Düz Metne Dönüştür", kisayol: "Ctrl+Shift+T", eylem: function () { p.donustur() } }]
        }
        menu.goster(gx, gy - Math.min(l.length * 26 + 12, 400), l)
    }
    function kodlaYenidenAc(o, k) {
        if (o.yol === "") return
        var yap = function () { var h = o.yenidenYukle(k); if (h) iletisim.bilgi("Yeniden açılamadı", h) }
        if (o.degisti) iletisim.soru("Dosya “" + Metin.kodAdi(k) + "” ile yeniden açılsın mı?", "Kaydedilmemiş değişiklikleriniz kaybolur.", "Yeniden Aç", yap, { tehlike: true })
        else yap()
    }
    function donustur() {
        var o = b
        if (!o || o.buyuk) return
        if (o.zengin) iletisim.soru("Düz metne dönüştürülsün mü?", "Kalın, italik, renk ve hizalama gibi bütün biçimler kaldırılır. Bu işlem geri alınamaz.",
                                    "Dönüştür", function () { o.duzeDonustur(); p.belgeler = p.belgeler.slice() })
        else { o.zengineDonustur(); p.belgeler = p.belgeler.slice() }
    }
    function satiraGit() {
        if (!b) return
        var n = b.satirSayisi()
        iletisim.soru("Satıra git", "1 ile " + n.toLocaleString(Qt.locale("tr_TR")) + " arasında bir satır numarası yazın.", "Git",
                      function (v) { var s = parseInt(String(v).replace(/\D/g, "")); if (s > 0) p.b.satiraGit(Math.min(s, n)) },
                      { alan: true, varsayilan: String(b.konum[0]) })
    }
    function pdfAktar() {
        var o = b
        if (!o || o.buyuk) return
        var ad = (o.yol !== "" ? Metin.dosyaAdi(o.yol).replace(/\.[^.]+$/, "") : o.adsizAd) + ".pdf"
        secici.kaydetIcin(ad, [], 0, function (y) {
            var h = Metin.pdfAktar(o.belge(), y, o.zengin, o.aile, o.boyut, o.ad)
            if (h) iletisim.bilgi("PDF oluşturulamadı", h)
        }, o.yol !== "" ? Metin.klasor(o.yol) : "")
    }

    // ── Menü çubuğu (kabuğun global menüsü) ─────────────────────
    menuler: {
        var o = b
        var var_ = !!o, duz = var_ && !o.zengin && !o.buyuk, zen = var_ && o.zengin, yaz = var_ && !o.buyuk
        var d = var_ ? o.bicimDurum : ({})
        var son = sonlar.map(function (s) { return { yazi: s.ad + "  —  " + s.klasor, eylem: function () { p.acDosya(s.yol) } } })
        return [
            { baslik: "Dosya", ogeler: [
                { yazi: "Yeni", kisayol: "Ctrl+N", eylem: function () { p.yeniBelge() } },
                { yazi: "Yeni Sekme", kisayol: "Ctrl+T", eylem: function () { p.yeniBelge() } },
                { yazi: "Aç…", kisayol: "Ctrl+O", eylem: function () { p.acDiyalog() } },
                { ayrac: true }].concat(son.length ? son.concat([{ yazi: "Son Açılanları Temizle", eylem: function () { Metin.sonTemizle() } }, { ayrac: true }]) : []).concat([
                { yazi: "Kapat", kisayol: "Ctrl+W", devre: !var_, eylem: function () { p.kapatSekme(p.b) } },
                { yazi: "Kaydet", kisayol: "Ctrl+S", devre: !yaz, eylem: function () { p.kaydet(p.b) } },
                { yazi: "Farklı Kaydet…", kisayol: "Ctrl+Shift+S", devre: !yaz, eylem: function () { p.farkliKaydet(p.b) } },
                { yazi: "Diskteki Sürüme Dön…", devre: !yaz || o.yol === "" || !o.degisti, eylem: function () { p.diskSurumuneDon(p.b) } },
                { yazi: "Değişiklikleri Kendiliğinden Kaydet", tik: ay.otoKaydet, eylem: function () { ay.otoKaydet = !ay.otoKaydet } },
                { ayrac: true },
                { yazi: "PDF Olarak Dışa Aktar…", devre: !yaz, eylem: function () { p.pdfAktar() } },
                { yazi: "Yazdır…", kisayol: "Ctrl+P", devre: !yaz, eylem: function () { yazdirPaneli.ac(p.b.ad) } }]) },
            { baslik: "Düzen", ogeler: [
                { yazi: "Geri Al", kisayol: "Ctrl+Z", devre: !yaz || !o.duzenleyici.canUndo, eylem: function () { p.b.duzenleyici.undo() } },
                { yazi: "Yinele", kisayol: "Ctrl+Shift+Z", devre: !yaz || !o.duzenleyici.canRedo, eylem: function () { p.b.duzenleyici.redo() } },
                { ayrac: true },
                { yazi: "Kes", kisayol: "Ctrl+X", devre: !yaz, eylem: function () { p.b.duzenleyici.cut() } },
                { yazi: "Kopyala", kisayol: "Ctrl+C", devre: !yaz, eylem: function () { p.b.duzenleyici.copy() } },
                { yazi: "Yapıştır", kisayol: "Ctrl+V", devre: !yaz, eylem: function () { p.b.duzenleyici.paste() } },
                { yazi: "Tümünü Seç", kisayol: "Ctrl+A", devre: !yaz, eylem: function () { p.b.duzenleyici.selectAll() } },
                { ayrac: true },
                { yazi: "Bul…", kisayol: "Ctrl+F", devre: !var_, eylem: function () { bulCubugu.ac(false) } },
                { yazi: "Bul ve Değiştir…", kisayol: "Ctrl+H", devre: !yaz, eylem: function () { bulCubugu.ac(true) } },
                { yazi: "Sonrakini Bul", kisayol: "F3", devre: !var_, eylem: function () { p.sonrakiniBul(1) } },
                { yazi: "Öncekini Bul", kisayol: "Shift+F3", devre: !var_, eylem: function () { p.sonrakiniBul(-1) } },
                { yazi: "Satıra Git…", kisayol: "Ctrl+G", devre: !var_, eylem: function () { p.satiraGit() } },
                { ayrac: true },
                { yazi: "Yorum Satırı Yap / Kaldır", kisayol: "Ctrl+/", devre: !duz || Metin.yorumIsareti(o.dil)[0] === "", eylem: function () { p.b.yorumYap() } },
                { yazi: "Yazım Denetimi", tik: ay.yazim, eylem: function () { ay.yazim = !ay.yazim } }] },
            { baslik: "Biçim", ogeler: [
                { yazi: "Yazı Tipleri…", devre: !var_, eylem: function () { yaziPaneli.ac(aaDugme) } },
                { yazi: "Büyüt", kisayol: "Ctrl++", eylem: function () { p.boyutAyarla(ay.boyut + 1) } },
                { yazi: "Küçült", kisayol: "Ctrl+-", eylem: function () { p.boyutAyarla(ay.boyut - 1) } },
                { yazi: "Gerçek Boyut", kisayol: "Ctrl+0", eylem: function () { ay.boyut = 14 } },
                { ayrac: true },
                { yazi: "Kalın", kisayol: "Ctrl+B", devre: !zen, tik: !!d.kalin, eylem: function () { p.b.bicimUygula("kalin") } },
                { yazi: "İtalik", kisayol: "Ctrl+I", devre: !zen, tik: !!d.italik, eylem: function () { p.b.bicimUygula("italik") } },
                { yazi: "Altı Çizili", kisayol: "Ctrl+U", devre: !zen, tik: !!d.alti, eylem: function () { p.b.bicimUygula("alti") } },
                { yazi: "Üstü Çizili", devre: !zen, tik: !!d.ustu, eylem: function () { p.b.bicimUygula("ustu") } },
                { ayrac: true },
                { yazi: "Sola Hizala", devre: !zen, tik: zen && d.hiza === "sol", eylem: function () { p.b.bicimUygula("sol") } },
                { yazi: "Ortala", devre: !zen, tik: zen && d.hiza === "orta", eylem: function () { p.b.bicimUygula("orta") } },
                { yazi: "Sağa Hizala", devre: !zen, tik: zen && d.hiza === "sag", eylem: function () { p.b.bicimUygula("sag") } },
                { yazi: "İki Yana Yasla", devre: !zen, tik: zen && d.hiza === "yasla", eylem: function () { p.b.bicimUygula("yasla") } },
                { yazi: "Madde İşaretli Liste", devre: !zen, tik: d.liste === "madde", eylem: function () { p.b.bicimUygula("madde") } },
                { yazi: "Numaralı Liste", devre: !zen, tik: d.liste === "numara", eylem: function () { p.b.bicimUygula("numara") } },
                { ayrac: true },
                { yazi: zen ? "Düz Metne Dönüştür" : "Zengin Metne Dönüştür", kisayol: "Ctrl+Shift+T", devre: !yaz, eylem: function () { p.donustur() } }] },
            { baslik: "Görünüm", ogeler: [
                { yazi: "Satır Numaraları", tik: ay.satirNo, eylem: function () { ay.satirNo = !ay.satirNo } },
                { yazi: "Sözcük Kaydırma", kisayol: "Alt+Z", tik: ay.kaydirma, eylem: function () { ay.kaydirma = !ay.kaydirma } },
                { yazi: "Geçerli Satırı Vurgula", tik: ay.satirVurgu, eylem: function () { ay.satirVurgu = !ay.satirVurgu } },
                { yazi: "Markdown Ön İzlemesi", kisayol: "Ctrl+Shift+V", devre: !var_ || !o.markdown, tik: ay.onizleme && var_ && o.markdown, eylem: function () { ay.onizleme = !ay.onizleme } },
                { ayrac: true },
                { yazi: "Sonraki Sekme", kisayol: "Ctrl+Tab", devre: belgeler.length < 2, eylem: function () { p.sec((p.etkin + 1) % p.belgeler.length) } },
                { yazi: "Önceki Sekme", kisayol: "Ctrl+Shift+Tab", devre: belgeler.length < 2, eylem: function () { p.sec((p.etkin + p.belgeler.length - 1) % p.belgeler.length) } }] }
        ]
    }
    function sonrakiniBul(yon) {
        if (!bulCubugu.visible) { bulCubugu.ac(false); return }
        bulCubugu.adim(yon)
    }

    // ── Kısayollar ──────────────────────────────────────────────
    Shortcut { sequences: ["Ctrl+N", "Ctrl+T"]; onActivated: p.yeniBelge() }
    Shortcut { sequence: "Ctrl+O"; onActivated: p.acDiyalog() }
    Shortcut { sequence: "Ctrl+S"; onActivated: p.kaydet(p.b) }
    Shortcut { sequence: "Ctrl+Shift+S"; onActivated: p.farkliKaydet(p.b) }
    Shortcut { sequence: "Ctrl+W"; onActivated: p.kapatSekme(p.b) }
    Shortcut { sequence: "Ctrl+Q"; onActivated: p.close() }
    Shortcut { sequence: "Ctrl+P"; enabled: !!p.b && !p.b.buyuk; onActivated: yazdirPaneli.ac(p.b.ad) }
    Shortcut { sequence: "Ctrl+F"; onActivated: bulCubugu.ac(false) }
    Shortcut { sequence: "Ctrl+H"; onActivated: bulCubugu.ac(!!p.b && !p.b.buyuk) }
    Shortcut { sequence: "F3"; onActivated: p.sonrakiniBul(1) }
    Shortcut { sequence: "Shift+F3"; onActivated: p.sonrakiniBul(-1) }
    Shortcut { sequence: "Ctrl+G"; onActivated: p.satiraGit() }
    Shortcut { sequences: ["Ctrl++", "Ctrl+="]; onActivated: p.boyutAyarla(ay.boyut + 1) }
    Shortcut { sequence: "Ctrl+-"; onActivated: p.boyutAyarla(ay.boyut - 1) }
    Shortcut { sequence: "Ctrl+0"; onActivated: ay.boyut = 14 }
    Shortcut { sequence: "Alt+Z"; onActivated: ay.kaydirma = !ay.kaydirma }
    Shortcut { sequence: "Ctrl+Shift+T"; onActivated: p.donustur() }
    Shortcut { sequence: "Ctrl+Shift+V"; enabled: !!p.b && p.b.markdown; onActivated: ay.onizleme = !ay.onizleme }
    Shortcut { sequences: ["Ctrl+Tab", "Ctrl+PgDown"]; enabled: p.belgeler.length > 1; onActivated: p.sec((p.etkin + 1) % p.belgeler.length) }
    Shortcut { sequences: ["Ctrl+Shift+Tab", "Ctrl+PgUp"]; enabled: p.belgeler.length > 1; onActivated: p.sec((p.etkin + p.belgeler.length - 1) % p.belgeler.length) }

    // ── Araç çubuğu ─────────────────────────────────────────────
    araclar: [
        SimgeDugme { kod: 0xF06D0; ipucu: "Markdown ön izlemesi (Ctrl+Shift+V)"; visible: !!p.b && p.b.markdown; secili: ay.onizleme
                     onTiklandi: ay.onizleme = !ay.onizleme },
        SimgeDugme { id: aaDugme; kod: 0xF06D6; ipucu: "Yazı tipi ve boyutu"; etkin: !!p.b; secili: yaziPaneli.opened
                     onTiklandi: yaziPaneli.ac(aaDugme) },
        SimgeDugme { kod: Tema.i.ara; ipucu: "Bul (Ctrl+F)"; secili: bulCubugu.visible; onTiklandi: bulCubugu.visible ? bulCubugu.kapat() : bulCubugu.ac(false) },
        SimgeDugme { id: paylasDugme; kod: Tema.i.paylas; ipucu: "Paylaş ve dışa aktar"; etkin: !!p.b && !p.b.buyuk
                     onTiklandi: { var q = paylasDugme.mapToItem(null, 0, paylasDugme.height + 4)
                                   menu.goster(q.x - 200, q.y, [
                                       { yazi: "PDF Olarak Dışa Aktar…", simge: 0xF0226, eylem: function () { p.pdfAktar() } },
                                       { yazi: "Yazdır…", simge: Tema.i.yazici, kisayol: "Ctrl+P", eylem: function () { yazdirPaneli.ac(p.b.ad) } },
                                       { ayrac: true },
                                       { yazi: "Tüm Metni Kopyala", simge: Tema.i.kopyala, eylem: function () { Metin.panoya(Metin.duzMetin(p.b.belge())) } }]) } }
    ]

    // ── İçerik ──────────────────────────────────────────────────
    Item {
        id: govde
        anchors.fill: parent

        SekmeCubugu {
            id: sekmeler
            renk: r
            visible: p.belgeler.length > 1
            width: parent.width; height: visible ? 30 : 0
            belgeler: p.belgeler
            etkin: p.etkin
            onSec: (i) => p.sec(i)
            onKapat: (i) => p.kapatSekme(p.belgeler[i])
            onYeni: p.yeniBelge()
        }

        // Zengin metin biçim çubuğu (TextEdit'teki gibi)
        Rectangle {
            id: bicimCubugu
            anchors.top: sekmeler.bottom
            visible: !!p.b && p.b.zengin
            width: parent.width; height: visible ? 38 : 0
            color: r.serit
            Accessible.role: Accessible.ToolBar
            Accessible.name: "Biçim"
            readonly property var d: p.b ? p.b.bicimDurum : ({})
            Row {
                x: 10; anchors.verticalCenter: parent.verticalCenter; spacing: 2
                SimgeDugme { kod: 0xF0264; ipucu: "Kalın (Ctrl+B)"; secili: !!bicimCubugu.d.kalin; onTiklandi: p.b.bicimUygula("kalin") }
                SimgeDugme { kod: 0xF0277; ipucu: "İtalik (Ctrl+I)"; secili: !!bicimCubugu.d.italik; onTiklandi: p.b.bicimUygula("italik") }
                SimgeDugme { kod: 0xF0287; ipucu: "Altı çizili (Ctrl+U)"; secili: !!bicimCubugu.d.alti; onTiklandi: p.b.bicimUygula("alti") }
                SimgeDugme { kod: 0xF0281; ipucu: "Üstü çizili"; secili: !!bicimCubugu.d.ustu; onTiklandi: p.b.bicimUygula("ustu") }
                Rectangle { width: 1; height: 20; color: Tema.cizgi; anchors.verticalCenter: parent.verticalCenter }
                SimgeDugme { kod: 0xF0262; ipucu: "Sola hizala"; secili: bicimCubugu.d.hiza === "sol"; onTiklandi: p.b.bicimUygula("sol") }
                SimgeDugme { kod: 0xF0260; ipucu: "Ortala"; secili: bicimCubugu.d.hiza === "orta"; onTiklandi: p.b.bicimUygula("orta") }
                SimgeDugme { kod: 0xF0263; ipucu: "Sağa hizala"; secili: bicimCubugu.d.hiza === "sag"; onTiklandi: p.b.bicimUygula("sag") }
                SimgeDugme { kod: 0xF0261; ipucu: "İki yana yasla"; secili: bicimCubugu.d.hiza === "yasla"; onTiklandi: p.b.bicimUygula("yasla") }
                Rectangle { width: 1; height: 20; color: Tema.cizgi; anchors.verticalCenter: parent.verticalCenter }
                SimgeDugme { kod: 0xF0279; ipucu: "Madde işaretli liste"; secili: bicimCubugu.d.liste === "madde"; onTiklandi: p.b.bicimUygula("madde") }
                SimgeDugme { kod: 0xF027B; ipucu: "Numaralı liste"; secili: bicimCubugu.d.liste === "numara"; onTiklandi: p.b.bicimUygula("numara") }
                Rectangle { width: 1; height: 20; color: Tema.cizgi; anchors.verticalCenter: parent.verticalCenter }
                SimgeDugme { kod: Tema.i.eksi; ipucu: "Yazıyı küçült"; onTiklandi: p.b.bicimUygula("kucult") }
                Text { width: 28; horizontalAlignment: Text.AlignHCenter; anchors.verticalCenter: parent.verticalCenter
                       text: bicimCubugu.d.boyut || "—"; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: Tema.yz(12) }
                SimgeDugme { kod: Tema.i.arti; ipucu: "Yazıyı büyüt"; onTiklandi: p.b.bicimUygula("buyut") }
            }
            Rectangle { width: parent.width; height: 1; anchors.bottom: parent.bottom; color: Tema.cizgi }
        }

        BulCubugu {
            id: bulCubugu
            renk: r
            anchors.top: bicimCubugu.bottom
            width: parent.width
            visible: false
            belge: p.b
        }

        Item {
            id: kap
            anchors.top: bulCubugu.bottom; anchors.bottom: altCubuk.top
            width: parent.width
        }

        AltCubuk {
            id: altCubuk
            renk: r
            anchors.bottom: parent.bottom
            width: parent.width
            belge: p.b
            onMenuIste: (tur, gx, gy) => p.altMenu(tur, gx, gy)
        }

        // Dosya sürükle-bırak: her biri yeni sekmede açılır
        DropArea {
            anchors.fill: parent
            keys: ["text/uri-list"]
            onEntered: (e) => { e.accept(Qt.CopyAction) }
            onDropped: (e) => {
                var n = 0
                for (var i = 0; i < e.urls.length; i++) { var u = e.urls[i].toString(); if (u.indexOf("file:") === 0) { p.acDosya(u); n++ } }
                if (n) e.acceptProposedAction()
            }
            Rectangle { anchors.fill: parent; anchors.margins: 6; radius: 10; color: Tema.saydam(Tema.vurgu, 0.08)
                        border.width: 2; border.color: Tema.vurgu; visible: parent.containsDrag }
        }
    }

    AcilirMenu { id: menu; genislik: 270; parent: C.Overlay.overlay }
    Iletisim { id: iletisim; parent: C.Overlay.overlay }
    KaydetSor { id: kaydetSor; parent: C.Overlay.overlay }
    DosyaSecici { id: secici; parent: C.Overlay.overlay }
    YaziTipiPaneli {
        id: yaziPaneli
        aile: p.b && p.b.zengin ? Tema.yazi : ay.aile
        boyut: ay.boyut
        zengin: !!p.b && p.b.zengin
        onAileSecildi: (a) => { if (p.b && p.b.zengin) p.b.bicimUygula("aile:" + a); else ay.aile = a }
        onBoyutSecildi: (n) => p.boyutAyarla(n)
        onSifirla: { ay.aile = "JetBrains Mono"; ay.boyut = 14 }
    }
    YazdirPaneli {
        id: yazdirPaneli
        parent: C.Overlay.overlay
        onYazdir: (yazici, kopya) => {
            var h = Metin.yazdir(p.b.belge(), yazici, kopya, p.b.zengin, p.b.aile, p.b.boyut, p.b.ad)
            if (h) iletisim.bilgi("Yazdırılamadı", h)
        }
        onPdfIste: p.pdfAktar()
    }
}
