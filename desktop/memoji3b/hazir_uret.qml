import QtQuick
import QtQuick.Window
import Angora

// Önceden çizilmiş Memoji resimleri (tablet ve 3B çekimi olmayan aygıtlar için): masaüstünde bir kez çalıştırılır.
//   python3 desktop/memoji3b/hazir_uret.py <çıktı dizini>
// Üretir: hazir/<kod>.png (Hazır Yüzler küçük resmi), hazir/<kod>/<ifade>.png (14 çıkartma), hazir/<kod>/profil.png,
//         secenek/<kategori>_<kod>.png (varsayılan karakter üzerinde her parça; Memoji Stüdyosu kategorileriyle aynı kadraj)
// Çizim Memoji Stüdyosu'nun çizicisiyle aynıdır: 2x çizilip küçültülür, 8x MSAA, şeffaf zemin.
Window {
    id: w
    width: 1100; height: 1100; visible: true; color: "transparent"
    property string cikti: Qt.application.arguments[Qt.application.arguments.length - 1]
    property var isler: []
    property int sira: 0

    Memoji3B { id: v; visible: false }       // listeler ve varsayılan buradan
    Memoji3B {
        id: c
        width: 640; height: 640
        canli: false; kaliteli: true
    }
    function hazirAyar(a) { return v.donustur(Object.assign({ surum: 3 }, a)) }
    function ile(alan, kod) { var y = Object.assign({}, v.varsayilan); y[alan] = kod; return v.donustur(y) }

    Component.onCompleted: {
        var l = [], vr = v.veri, yok = [{ kod: "yok" }]
        var hazirlar = v.hazirYuzler.concat([{ kod: "varsayilan", a: {} }])
        for (var i = 0; i < hazirlar.length; i++) {
            var h = hazirlar[i], ay = hazirAyar(h.a)
            l.push({ ayar: ay, ifade: "gulumse", yak: 1.15, odak: -0.15, boyut: 300, yol: "hazir/" + h.kod + ".png" })
            l.push({ ayar: ay, ifade: "gulumse", boyut: 512, yol: "hazir/" + h.kod + "/profil.png" })
            for (var j = 0; j < v.ifadeListesi.length; j++)
                l.push({ ayar: ay, ifade: v.ifadeListesi[j][0], boyut: 320, yol: "hazir/" + h.kod + "/" + v.ifadeListesi[j][0] + ".png" })
        }
        // Memoji Stüdyosu (uygulamalar/memoji/Ana.qml) kategorileriyle aynı alan, seçenek ve kadraj
        var kat = [
            { id: "sac", alan: "sac", s: yok.concat(vr.saclar), yak: 1.3, odak: 0.06 },
            { id: "kas", alan: "kas", s: vr.kaslar, yak: 2.2, odak: 0.24 },
            { id: "goz", alan: "goz", s: v.gozSekilleri, yak: 2.1, odak: 0.04, ifade: "normal" },
            { id: "kafa", alan: "yuz", s: v.yuzSekilleri, yak: 1.15, odak: -0.2 },
            { id: "yas", alan: "yas", s: v.yaslar, yak: 1.15, odak: -0.15 },
            { id: "burun", alan: "burun", s: v.burunlar, yak: 2.2, odak: -0.16, bas: { yaw: 18, pitch: -4 } },
            { id: "agiz", alan: "agiz", s: v.agizlar, yak: 2.2, odak: -0.42 },
            { id: "kulak", alan: "kulak", s: vr.kulaklar, yak: 1.25, odak: -0.05, bas: { yaw: -62 } },
            { id: "sakal", alan: "sakal", s: yok.concat(vr.sakallar), yak: 1.6, odak: -0.42 },
            { id: "gozluk", alan: "gozluk", s: yok.concat(vr.gozlukler), yak: 2.0, odak: 0.02 },
            { id: "baslik", alan: "baslik", s: yok.concat(vr.basliklar), yak: 0.95, odak: 0.05 },
            { id: "makyaj", alan: "kupe", s: v.kupeler, yak: 1.5, odak: -0.05, bas: { yaw: -40 } },
            { id: "kiyafet", alan: "kiyafet", s: vr.kiyafetler || [], yak: 0.8, odak: -0.55 }
        ]
        for (var k = 0; k < kat.length; k++)
            for (var m = 0; m < kat[k].s.length; m++)
                l.push({ ayar: ile(kat[k].alan, kat[k].s[m].kod), ifade: kat[k].ifade || "gulumse", yak: kat[k].yak, odak: kat[k].odak,
                         bas: kat[k].bas || {}, boyut: 300, yol: "secenek/" + kat[k].id + "_" + kat[k].s[m].kod + ".png" })
        // Hazır yüz listesi: tablette Memoji'nin en yakın hazır yüzünü bulmak için (angora/kilit_arka.py en_yakin_hazir)
        Uret.yaz(cikti + "/hazir/hazir.json", JSON.stringify(v.hazirYuzler.map(function (h) { return { kod: h.kod, ad: h.ad, a: h.a } })))
        if (Uret.yalnizListe) { Qt.quit(); return }
        isler = l
        console.log("is", l.length)
        sonraki()
    }
    function sonraki() {
        if (sira >= isler.length) { console.log("bitti"); Qt.quit(); return }
        var i = isler[sira]
        c.width = 2 * i.boyut; c.height = c.width
        c.ayar = i.ayar
        c.yakinlik = i.yak || 1
        c.odakY = i.odak !== undefined ? i.odak : -0.12 + 0.18 * (c.yakinlik - 1)
        c.ifadeUygula(i.ifade)
        if (i.bas && (i.bas.yaw || i.bas.pitch || i.bas.roll)) c.bas = i.bas
        zaman.restart()
    }
    Timer {
        id: zaman; interval: 120
        onTriggered: c.grabToImage(function (r) {
            var i = w.isler[w.sira]
            Uret.kaydet(r.image, w.cikti + "/" + i.yol)
            w.sira++
            w.sonraki()
        }, Qt.size(c.width / 2, c.height / 2))
    }
}
