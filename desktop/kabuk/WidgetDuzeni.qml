import QtQuick

// Widget yerleşimi ve ayarları. Kalıcı biçim (Sistem.ayarlar):
//   widgetlar:   { merkez: [Oge], bugun: [Oge], masaustu: [Oge + x, y, e] }
//                e: widget'ın durduğu ekranın adı (eDP-1, HDMI-A-1…); boşsa ana ekran. Ekranı takılı değilse widget
//                ana ekranda boş bir yere geçici olarak yerleşir (kayıt değişmez); ekran geri takılınca yerine döner.
//   widget_ayar: { <örnek kimliği>: { alan: değer } }        (her örneğin kendi ayarları; Notlar metni vb.)
//   Oge = { k: kimlik, t: widget türü, b: "k"|"o"|"b"|"cb" }  ya da yığın: { k, t: "yigin", b, ogeler: [Oge], akilli }
// Görünüm ListModel'lerle çizilir; bir widget değişince yalnız o satır güncellenir, diğerleri yeniden yüklenmez.
QtObject {
    id: d

    readonly property var katalog: typeof Sistem !== "undefined" && Sistem.widget ? Sistem.widget.katalog : []
    readonly property var turler: { var m = {}; for (var i = 0; i < katalog.length; i++) m[katalog[i].id] = katalog[i]; return m }
    function manifest(t) { return turler[t] || null }
    // Donanımı olmayan widget'lar gizlenir (yerleşimde yer tutmaz, galeride görünmez); donanım takılınca geri gelir.
    //   pil: bilgisayarın pili ya da pil bildiren bağlı cihaz (Bluetooth kulaklık, fare…) yoksa (galeride Bluetooth varsa durur)
    //   ag:  hiç ağ donanımı (Wi‑Fi / Ethernet) yoksa
    // Metin olarak tutulur: yalnız gerçekten değişince yerleşim yeniden hesaplanır.
    readonly property string gizliTurler: {
        if (typeof Sistem === "undefined") return ""
        var s = Sistem.durum, l = []
        if (!(s.pil >= 0) && !(s.cihazlar || []).length) l.push("pil")
        if (s.wifiVar !== true && s.ethernetVar !== true && s.agBagli !== true) l.push("ag")
        return l.join(",")
    }
    function gizli(t) { return gizliTurler !== "" && gizliTurler.split(",").indexOf(t) >= 0 }
    readonly property var tabanlar: ({ k: [158, 158], o: [338, 158], b: [338, 354], cb: [718, 354] })
    readonly property var boyutAdlari: ({ k: "Küçük", o: "Orta", b: "Büyük", cb: "Çok Büyük" })
    readonly property var hedefAdlari: ({ merkez: "Bildirim Merkezi", bugun: "Bugün", masaustu: "Masaüstü" })
    // Konum seçilmemiş widget'lar için: genel widget konumu, yoksa sistem saat diliminin şehri; o da yoksa null
    // (widget "Konum seç" boş durumunu gösterir — uydurma varsayılan yok)
    // Konum Servisleri açık ve widget'lara izin verilmişse mevcut konum ({kaynak: "konum"} seçimi ya da seçim yoksa);
    // izin yoksa / kapalıysa elle seçilen şehir ya da saat diliminin şehri (konum_arka.py)
    readonly property var mevcutKonum: typeof Konum !== "undefined" && Konum.mevcut && Konum.mevcut.enlem !== undefined ? Konum.mevcut : null
    readonly property var varsayilanKonum: {
        var g = Sistem.ayarlar.widget_konum
        if (g && g.kaynak === "konum" && mevcutKonum) return mevcutKonum
        if (g && g.enlem !== undefined) return g
        if (mevcutKonum) return mevcutKonum
        var s = Sistem.widget ? Sistem.widget.sistemKonumu : null
        return s && s.enlem !== undefined ? s : null
    }

    property ListModel merkez: ListModel { }
    property ListModel bugun: ListModel { }
    property ListModel masaustu: ListModel { }      // tüm ekranların masaüstü widget'ları
    function model(h) { return h === "bugun" ? bugun : h === "masaustu" ? masaustu : merkez }

    // ── Ekranlar (Kabuk verir) ───────────────────────────────
    property string anaEkran: ""
    property var bagliEkranlar: []
    property string hedefEkran: ""                    // galeriden eklenen widget'ın gideceği ekran
    onAnaEkranChanged: Qt.callLater(_esitle)
    onBagliEkranlarChanged: Qt.callLater(_esitle)
    function ekranOf(o) { return o.e && bagliEkranlar.indexOf(o.e) >= 0 ? o.e : anaEkran }
    // Her ekranın kendi ListModel'i (yalnız o ekranda görünen widget'lar)
    property var _ekranModelleri: ({})
    property Component _modelC: Component { ListModel { } }
    function masaustuModel(ad) {
        if (!_ekranModelleri[ad]) {
            var m = _modelC.createObject(d)
            _ekranModelleri[ad] = m
            _esitleModel(m, _ekranListesi(ad))
        }
        return _ekranModelleri[ad]
    }
    // Ekrandaki widget'lar; başka (takılı olmayan) ekranınkiler ilk boş yere geçici olarak yerleştirilir
    function _ekranListesi(ad) {
        var yerli = [], yetim = []
        duzen.masaustu.forEach(function (o) {
            if (ekranOf(o) !== ad) return
            if (!o.e || o.e === ad) yerli.push(o); else yetim.push(o)
        })
        var dolu = yerli.slice()
        yetim.forEach(function (o) {
            var yer = _sigdirListe(dolu, o.x || 0, o.y || 0, o.b, ad)
            var k = Object.assign({}, o); k.x = yer[0]; k.y = yer[1]
            dolu.push(k); yerli.push(k)
        })
        return yerli
    }

    function _yeniK() { return "w" + Date.now().toString(36) + Math.floor(Math.random() * 1e6).toString(36) }
    readonly property var varsayilan: ({
        merkez: [{ k: "m1", t: "takvim", b: "k" }, { k: "m2", t: "hava", b: "k" }, { k: "m3", t: "pil", b: "o" }],
        bugun: [{ k: "b1", t: "saat", b: "k" }, { k: "b2", t: "hatirlaticilar", b: "k" }, { k: "b3", t: "hava", b: "o" },
                { k: "b4", t: "takvim", b: "b" }],
        masaustu: []
    })

    property var duzen: ({ merkez: [], bugun: [], masaustu: [] })
    property int surum: 0               // her yerleşim değişikliğinde artar (bağlamalar için)
    property string _son: ""
    function _oku() {
        var a = Sistem.ayarlar.widgetlar
        var s = JSON.stringify(a || null)
        if (s === _son) return
        _son = s
        var y = a && typeof a === "object" ? JSON.parse(s) : JSON.parse(JSON.stringify(varsayilan))
        ;["merkez", "bugun", "masaustu"].forEach(function (h) { if (!Array.isArray(y[h])) y[h] = [] })
        duzen = y
        _esitle()
        surum++
    }
    function _esitle() {
        ;["merkez", "bugun", "masaustu"].forEach(function (h) { _esitleModel(model(h), duzen[h]) })
        for (var ad in _ekranModelleri) _esitleModel(_ekranModelleri[ad], _ekranListesi(ad))
    }
    function _satir(o) {
        return { k: o.k, t: o.t, b: o.b || "k", sx: o.x || 0, sy: o.y || 0, e: o.e || "",
                 ic: o.t === "yigin" ? JSON.stringify(o.ogeler || []) : "", akilli: o.akilli !== false }
    }
    function _esitleModel(m, l) {
        var var_ = {}
        l.forEach(function (o) { var_[o.k] = true })
        for (var i = m.count - 1; i >= 0; i--) if (!var_[m.get(i).k]) m.remove(i)
        for (var j = 0; j < l.length; j++) {
            var s = _satir(l[j]), bul = -1
            for (var q = j; q < m.count; q++) if (m.get(q).k === s.k) { bul = q; break }
            if (bul < 0) { m.insert(j, s); continue }
            if (bul !== j) m.move(bul, j, 1)
            var mevcut = m.get(j)
            for (var r in s) if (mevcut[r] !== s[r]) m.setProperty(j, r, s[r])
        }
    }
    function _kaydet() {
        _son = JSON.stringify(duzen)
        _esitle()
        surum++
        Sistem.ayarla("widgetlar", JSON.parse(_son))
    }
    property Connections _baglanti: Connections { target: Sistem; function onAyarlarDegisti() { d._oku() } }
    Component.onCompleted: _oku()

    // ── Örnek ayarları ───────────────────────────────────────
    // Manifest varsayılanları + kullanıcının değerleri; konum alanı boşsa genel widget konumu.
    function ayar(k, t) {
        var m = manifest(t)
        var tum = Sistem.ayarlar.widget_ayar || {}
        var kendi = (k && tum[k]) || {}
        var s = {}
        if (m) (m.ayarlar || []).forEach(function (a) {
            // JSON null QML'e undefined gelir; "varsayilan" anahtarı varsa (null dahil) otomatik konum verilmez
            var tanimli = Object.prototype.hasOwnProperty.call(a, "varsayilan")
            if (tanimli) s[a.ad] = a.varsayilan === undefined ? null : a.varsayilan
            else if (a.tur === "konum") s[a.ad] = varsayilanKonum
        })
        for (var a in kendi) if (kendi[a] !== null && kendi[a] !== undefined)
            s[a] = kendi[a].kaynak === "konum" && kendi[a].enlem === undefined ? (mevcutKonum || varsayilanKonum) : kendi[a]
        return s
    }
    function ayarla(k, ad, deger) {
        if (!k) return
        var tum = JSON.parse(JSON.stringify(Sistem.ayarlar.widget_ayar || {}))
        tum[k] = tum[k] || {}
        tum[k][ad] = deger
        Sistem.ayarla("widget_ayar", tum)
    }
    function _ayarSil(k) {
        var tum = JSON.parse(JSON.stringify(Sistem.ayarlar.widget_ayar || {}))
        if (tum[k] === undefined) return
        delete tum[k]
        Sistem.ayarla("widget_ayar", tum)
    }

    // ── Yerleşim işlemleri ───────────────────────────────────
    function _bul(h, k) {
        var l = duzen[h]
        for (var i = 0; i < l.length; i++) {
            if (l[i].k === k) return { liste: l, i: i, oge: l[i] }
            if (l[i].t === "yigin") for (var j = 0; j < (l[i].ogeler || []).length; j++)
                if (l[i].ogeler[j].k === k) return { liste: l[i].ogeler, i: j, oge: l[i].ogeler[j], yigin: l[i] }
        }
        return null
    }
    function bul(h, k) { var b = _bul(h, k); return b ? b.oge : null }
    // Yeni widget; masaüstünde konum verilmezse ilk boş hücre (ekran verilmezse galerinin açık olduğu ekran).
    // Döner: yeni kimlik
    function ekle(h, t, b, sira, x, y, ekran) {
        var o = { k: _yeniK(), t: t, b: b || "k" }
        if (t === "yigin") o.ogeler = [{ k: _yeniK(), t: "takvim", b: o.b }, { k: _yeniK(), t: "hava", b: o.b },
                                       { k: _yeniK(), t: "fotograflar", b: o.b }, { k: _yeniK(), t: "hatirlaticilar", b: o.b }]
        if (h === "masaustu") {
            var ek = ekran || hedefEkran || anaEkran
            var yer = (x === undefined) ? bosHucre(o.b, ek) : _sigdir(x, y, o.b, "", ek)
            o.x = yer[0]; o.y = yer[1]; o.e = ek
            duzen.masaustu.push(o)
        } else if (sira === undefined || sira < 0 || sira > duzen[h].length) duzen[h].push(o)
        else duzen[h].splice(sira, 0, o)
        _kaydet()
        return o.k
    }
    function kaldir(h, k) {
        var b = _bul(h, k)
        if (!b) return
        b.liste.splice(b.i, 1)
        if (b.yigin && b.yigin.ogeler.length === 1) {          // tek kalan yığın düz widget'a döner
            var tek = b.yigin.ogeler[0], u = _bul(h, b.yigin.k)
            tek.x = b.yigin.x; tek.y = b.yigin.y; if (b.yigin.e) tek.e = b.yigin.e
            u.liste.splice(u.i, 1, tek)
        }
        _kaydet()
        _ayarSil(k)
    }
    function tasi(h, k, yeniSira) {
        var b = _bul(h, k)
        if (!b || b.yigin) return
        b.liste.splice(b.i, 1)
        b.liste.splice(Math.max(0, Math.min(b.liste.length, yeniSira)), 0, b.oge)
        _kaydet()
    }
    // Görünümdeki sırayı (sürükleme sırasında ListModel'de değişen) kalıcı yap
    function siraKaydet(h) {
        var m = model(h), yeni = []
        for (var i = 0; i < m.count; i++) { var b = _bul(h, m.get(i).k); if (b) yeni.push(b.oge) }
        duzen[h] = yeni
        _kaydet()
    }
    function boyutla(h, k, boyut) {
        var b = _bul(h, k)
        if (!b) return
        var hedef = b.yigin || b.oge
        hedef.b = boyut
        if (hedef.ogeler) hedef.ogeler.forEach(function (o) { o.b = boyut })
        if (h === "masaustu") {
            var ek = ekranOf(hedef)
            var yer = _sigdir(hedef.x, hedef.y, boyut, hedef.k, ek)
            hedef.x = yer[0]; hedef.y = yer[1]; hedef.e = ek
        }
        _kaydet()
    }
    function konumla(k, x, y) {
        var b = _bul("masaustu", k)
        if (!b) return
        var ek = ekranOf(b.oge)
        var yer = _sigdir(x, y, b.oge.b, k, ek)
        b.oge.x = yer[0]; b.oge.y = yer[1]; b.oge.e = ek
        _kaydet()
    }
    // Yığın: kaynak widget hedefin yığınına eklenir (aynı boyuta getirilir)
    function yiginla(h, hedefK, kaynakK) {
        var a = _bul(h, hedefK), b = _bul(h, kaynakK)
        if (!a || !b || hedefK === kaynakK || a.yigin) return
        b.liste.splice(b.i, 1)
        a = _bul(h, hedefK)
        var kaynak = b.oge
        if (kaynak.t === "yigin") return
        kaynak.b = a.oge.b
        if (a.oge.t === "yigin") a.oge.ogeler.push(kaynak)
        else {
            var y = { k: _yeniK(), t: "yigin", b: a.oge.b, ogeler: [a.oge, kaynak], akilli: true, x: a.oge.x, y: a.oge.y, e: a.oge.e }
            delete a.oge.x; delete a.oge.y; delete a.oge.e
            a.liste.splice(a.i, 1, y)
        }
        _kaydet()
    }
    function yiginSirala(h, yiginK, k, yon) {
        var b = _bul(h, k)
        if (!b || !b.yigin) return
        var j = Math.max(0, Math.min(b.liste.length - 1, b.i + yon))
        b.liste.splice(b.i, 1)
        b.liste.splice(j, 0, b.oge)
        _kaydet()
    }
    function yiginAkilli(h, yiginK, acik) {
        var b = _bul(h, yiginK)
        if (!b) return
        b.oge.akilli = acik
        _kaydet()
    }

    // ── Masaüstü ızgarası: 90 px hücre; küçük widget 2×2 hücre. Her ekranın kendi ızgarası (sütun, satır) ──
    readonly property int hucre: 90
    readonly property var hucreBoyu: ({ k: [2, 2], o: [4, 2], b: [4, 4], cb: [8, 4] })
    property var izgaralar: ({})
    function izgara(ad) { return izgaralar[ad] || [14, 8] }
    function izgaraAyarla(ad, c, r) {
        var z = izgaralar[ad]
        if (!ad || (z && z[0] === c && z[1] === r)) return
        var y = Object.assign({}, izgaralar); y[ad] = [c, r]
        izgaralar = y
        Qt.callLater(_esitle)        // geçici yerleşenler yeni ızgaraya göre yeniden dizilir
    }
    function _cakisirListe(l, x, y, b, haric) {
        var s = hucreBoyu[b] || [2, 2]
        for (var i = 0; i < l.length; i++) {
            var o = l[i]
            if (o.k === haric) continue
            var t = hucreBoyu[o.b] || [2, 2], ox = o.x || 0, oy = o.y || 0
            if (x < ox + t[0] && ox < x + s[0] && y < oy + t[1] && oy < y + s[1]) return true
        }
        return false
    }
    function _sigdirListe(l, x, y, b, ad, haric) {
        var s = hucreBoyu[b] || [2, 2], z = izgara(ad)
        x = Math.max(0, Math.min(z[0] - s[0], Math.round(x)))
        y = Math.max(0, Math.min(z[1] - s[1], Math.round(y)))
        if (!_cakisirListe(l, x, y, b, haric)) return [x, y]
        // En yakın boş yer
        var en = null, enU = 1e9
        for (var yy = 0; yy <= z[1] - s[1]; yy++)
            for (var xx = 0; xx <= z[0] - s[0]; xx++)
                if (!_cakisirListe(l, xx, yy, b, haric)) { var u = Math.abs(xx - x) + Math.abs(yy - y); if (u < enU) { enU = u; en = [xx, yy] } }
        return en || [x, y]
    }
    // Aynı ekranda kendi yerinde duran widget'lara göre sığdır
    function _sigdir(x, y, b, haric, ad) {
        ad = ad || anaEkran
        var l = duzen.masaustu.filter(function (o) { return ekranOf(o) === ad && (!o.e || o.e === ad) })
        return _sigdirListe(l, x, y, b, ad, haric)
    }
    function bosHucre(b, ad) { return _sigdir(0, 0, b, "", ad) }
}
