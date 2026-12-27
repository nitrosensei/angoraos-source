.pragma library
// Uygulamalar ekranının (eski adı Launchpad) sıra ve klasör işlemleri; Katman.qml kullanır, testi testler/test_klasor.py.
// Ayarlar tabletle ortaktır: "launchpad_sira" = [uygulama ya da klasör kimliği…],
// "mobil_klasorler" = { "klasor:<kimlik>": { ad, uygulamalar: [kimlik…] } }.
// İşlemler girdiyi değiştirmez, { sira, klasorler } döndürür. Tek uygulaması kalan klasör dağılır.

function kopya(kl) { return JSON.parse(JSON.stringify(kl || {})) }

// Izgara: uygulamalar + klasörler; önce kayıtlı sıra, kalanlar ada göre. En az iki kurulu uygulaması olmayan klasör
// görünmez, uygulaması ızgarada tek başına durur.
function izgara(uygulamalar, sira, klasorler) {
    var harita = {}, ogeler = {}, icerde = {}, sonuc = [], var_ = {}
    uygulamalar.forEach(function (u) { harita[u.id] = u })
    for (var k in (klasorler || {})) {
        var us = (klasorler[k].uygulamalar || []).filter(function (id) { return harita[id] && !icerde[id] })
        if (us.length < 2) continue
        us.forEach(function (id) { icerde[id] = true })
        ogeler[k] = { id: k, klasor: true, ad: klasorler[k].ad || "Klasör", simge: "", uygulamalar: us.map(function (id) { return harita[id] }) }
    }
    uygulamalar.forEach(function (u) { if (!icerde[u.id]) ogeler[u.id] = u })
    ;(sira || []).forEach(function (id) { if (ogeler[id] && !var_[id]) { sonuc.push(ogeler[id]); var_[id] = true } })
    var kalan = []
    for (var i in ogeler) if (!var_[i]) kalan.push(ogeler[i])
    kalan.sort(function (a, b) { return a.ad.localeCompare(b.ad, "tr") })
    return sonuc.concat(kalan)
}

function _cikar(kl, id) {
    for (var k in kl) kl[k].uygulamalar = (kl[k].uygulamalar || []).filter(function (x) { return x !== id })
}
function _duzelt(sira, kl) {
    for (var k in kl) {
        var l = kl[k].uygulamalar || []
        if (l.length >= 2) continue
        var i = sira.indexOf(k)
        l = l.filter(function (x) { return sira.indexOf(x) < 0 })
        if (i >= 0) sira.splice.apply(sira, [i, 1].concat(l)); else sira = sira.concat(l)
        delete kl[k]
    }
    return { sira: sira, klasorler: kl }
}

// Izgarada yere bırakma: yer, kaynak listeden çıkarıldıktan sonraki sıradır. Kaynak klasördeyse oradan çıkar.
function birak(sira, klasorler, kaynak, yer) {
    var kl = kopya(klasorler), l = sira.filter(function (x) { return x !== kaynak })
    if (!kl[kaynak]) _cikar(kl, kaynak)
    l.splice(Math.max(0, Math.min(yer, l.length)), 0, kaynak)
    return _duzelt(l, kl)
}
// Bir simgenin üstüne bırakma: hedef klasörse içine girer, uygulamaysa ikisinden yeni klasör olur (hedefin yerinde).
function birlestir(sira, klasorler, kaynak, hedef, yeniKimlik, ad) {
    var kl = kopya(klasorler), l = sira.slice()
    if (kaynak === hedef || kl[kaynak]) return { sira: l, klasorler: kl }       // klasörün içine klasör konmaz
    _cikar(kl, kaynak)
    l = l.filter(function (x) { return x !== kaynak })
    if (kl[hedef]) kl[hedef].uygulamalar.push(kaynak)
    else {
        _cikar(kl, hedef)
        kl[yeniKimlik] = { ad: ad || "Klasör", uygulamalar: [hedef, kaynak] }
        var i = l.indexOf(hedef)
        if (i >= 0) l.splice(i, 1, yeniKimlik); else l.push(yeniKimlik)
    }
    return _duzelt(l, kl)
}
// Klasörü dağıtma: uygulamalar klasörün yerine geçer
function dagit(sira, klasorler, k) {
    var kl = kopya(klasorler), l = sira.slice(), i = l.indexOf(k), us = kl[k] ? kl[k].uygulamalar : []
    if (i >= 0) l.splice.apply(l, [i, 1].concat(us))
    delete kl[k]
    return { sira: l, klasorler: kl }
}
function adlandir(klasorler, k, ad) {
    var kl = kopya(klasorler)
    if (kl[k] && String(ad).trim()) kl[k].ad = String(ad).trim()
    return kl
}
// Yeni klasörün adı: iki uygulamanın ortak kategorisi, yoksa birinin, o da yoksa "Klasör"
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
