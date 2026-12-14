import QtQuick
import QtQuick3D
import Angora.Memoji3B
import "../../memoji3b/veri.js" as Veri

// Angora Memoji 3B: iOS Memoji tarzı kişisel avatar (Qt Quick 3D).
// Model desktop/memoji3b/rain_uret.py üretir: taban kafa, gözler, kaşlar, kirpikler, dişler, at kuyruğu saç ve atlet/fular
// Blender Studio "Rain" karakterinden (Rain Rig © Blender Foundation | cloud.blender.org, CC-BY 4.0); yüz rig'i pozları
// ARKit 52 adlı şekil anahtarlarına pişirilmiştir. Karıştırma angora/memoji3b.py (MemojiAg) içinde.
//   ayar     : kayıtlı Memoji JSON'u (parçalar + renkler). Mark 1 (2D) kayıtları otomatik dönüştürülür.
//   ifadeler : { ARKitAdı: 0..1 }  (ör. Kamera.ifade → d.ifadeler, ya da hazirIfadeler["gulumse"])
//   bas      : { yaw, pitch, roll } derece (eulerRotation x=pitch, y=yaw, z=roll); kamera verisi ayna gibi çevrili
//   canli    : kamera verisi yokken nefes alma, hafif baş salınımı ve göz kırpma
// Göz kırpma ve kapaklar şekil anahtarıyla (eyeBlink*, eyeWide*, eyeSquint*), bakış göz küresini döndürerek (eyeLook*).
Item {
    id: k
    implicitWidth: 256; implicitHeight: 256
    property var ayar: ({})
    property var ifadeler: ({})
    property var bas: ({})
    property bool canli: true
    property real boyut: Math.min(width, height)
    property bool kenarYumusat: true          // MSAA (yazılımsal çizimde kapatılabilir)
    property real yakinlik: 1.0               // 1: baş + boyun; >1 daha yakın
    property real odakY: -0.27 + 0.3 * (yakinlik - 1)   // kameranın baktığı yükseklik

    readonly property var veri: Veri.V
    readonly property var m: donustur(ayar)

    // ── Renk paletleri ──
    // Ten: açıktan koyuya düzgün dağılmış 15 ton (sürüm 3). Sürüm 1–2 kayıtlarının eski 10'lu sırası tenEski ile eşlenir.
    readonly property var tenler: ["#FCE6D8", "#F8DCCB", "#F3CDB4", "#EEBF9C", "#E6AE84", "#DA9E70", "#CB8C5C", "#B97A4D",
                                   "#A56842", "#8F5838", "#7A482D", "#653A25", "#52301F", "#41261A", "#331E15"]
    readonly property var tenEski: [0, 2, 3, 5, 7, 9, 10, 12, 13, 1]
    readonly property var saclar: ["#1C1612", "#3B2A1E", "#5A3B24", "#7A4E2D", "#A0693A", "#C99A5B", "#E6C77E", "#B0472B", "#8C8C8C", "#E9E5DC", "#3F5DCC", "#D24E8A"]
    readonly property var gozRenkleri: ["#4B2E1B", "#6B4A2B", "#2F6A3A", "#3E7CB1", "#7C8C99", "#1B1B1B", "#8A6A2F", "#5B3F8C"]
    readonly property var dudaklar: ["#D9827A", "#C46A6A", "#B5524F", "#9E5A4A", "#E39AA0", "#B04A5A", "#C2264B", "#8E1F3A", "#E0607E", "#B5735F"]
    readonly property var gozlukRenkleri: ["#1D1D1F", "#7A4A2A", "#C9A24A", "#B8B8BE", "#C0392B", "#2C5FB0", "#E6E6EA"]
    readonly property var kiyafetRenkleri: ["#5C7FB8", "#2F6FDB", "#1D1D1F", "#F2F2F4", "#E0533D", "#3FA36B", "#F3C64B", "#8E5BD0", "#F08FB1", "#7F8C99", "#2E4057"]
    readonly property var baslikRenkleri: ["#C0392B", "#2C3E50", "#27AE60", "#F1C40F", "#8E44AD", "#ECF0F1", "#E67E22", "#1D1D1F", "#D98BA8", "#6D8B74"]

    // ── Seçenekler (Stüdyo da buradan okur) ──
    readonly property var gozSekilleri: [
        { kod: "yuvarlak", ad: "Yuvarlak", w: {}, kirpik: false },
        { kod: "badem", ad: "Badem", w: { kapakAltYukari: 0.45, kapakEgik: 0.4 }, kirpik: false },
        { kod: "kirpikli", ad: "Kirpikli", w: { kapakEgik: 0.15 }, kirpik: true },
        { kod: "iri", ad: "İri", w: { gozBuyuk: 0.9 }, kirpik: false },
        { kod: "dusuk", ad: "Düşük Kapaklı", w: { kapakUstAsagi: 0.5, kapakDusukEgik: 0.3 }, kirpik: false },
        { kod: "cekik", ad: "Çekik", w: { kapakEgik: 1.0, kapakAltYukari: 0.35, kapakUstAsagi: 0.2 }, kirpik: false }
    ]
    readonly property var yuzSekilleri: [
        { kod: "oval", ad: "Oval", w: {} },
        { kod: "yuvarlak", ad: "Yuvarlak", w: { yuzGenis: 0.8, yanakDolgun: 1.0, ceneGenis: 0.3 } },
        { kod: "koseli", ad: "Köşeli", w: { ceneGenis: 1.0, yuzGenis: 0.45 } },
        { kod: "ince", ad: "İnce", w: { yuzDar: 1.0, ceneSivri: 0.6 } },
        { kod: "kalp", ad: "Kalp", w: { ceneSivri: 1.0, yanakDolgun: 0.6, yuzGenis: 0.25 } }
    ]
    readonly property var burunlar: [
        { kod: "orta", ad: "Orta", w: {} },
        { kod: "kucuk", ad: "Küçük", w: { burunKucuk: 1.0 } },
        { kod: "buyuk", ad: "Büyük", w: { burunBuyuk: 1.0 } },
        { kod: "genis", ad: "Geniş", w: { burunGenis: 1.0 } },
        { kod: "kalkik", ad: "Kalkık", w: { burunKalkik: 1.0, burunKucuk: 0.3 } },
        { kod: "uzun", ad: "Uzun", w: { burunUzun: 1.0 } }
    ]
    readonly property var agizlar: [
        { kod: "orta", ad: "Orta", w: {} },
        { kod: "dolgun", ad: "Dolgun", w: { dudakDolgun: 1.0 } },
        { kod: "ince", ad: "İnce", w: { dudakInce: 1.0 } },
        { kod: "genis", ad: "Geniş", w: { agizGenis: 0.9 } },
        { kod: "kucuk", ad: "Küçük", w: { agizKucuk: 0.9, dudakDolgun: 0.4 } }
    ]
    readonly property var kulakSekilleri: ({ normal: {}, kucuk: { kulakKucuk: 1.0 }, buyuk: { kulakBuyuk: 1.0 }, sivri: { kulakSivri: 1.0 } })
    readonly property var yaslar: [
        { kod: "cocuk", ad: "Çocuk", w: { yasCocuk: 1.0 } },
        { kod: "genc", ad: "Genç", w: {} },
        { kod: "yetiskin", ad: "Yetişkin", w: { yasYetiskin: 1.0 } },
        { kod: "yasli", ad: "Yaşlı", w: { yasYasli: 1.0 } }
    ]
    // Yüz ince ayarı (Stüdyo → Kafa): her biri tek şekil anahtarı, -1..1 (eksi ağırlık ters yönü verir)
    readonly property var inceAyarlar: [
        { kod: "ceneGenis", ad: "Çene genişliği" }, { kod: "ceneSivri", ad: "Çene ucu" }, { kod: "elmacik", ad: "Elmacık" },
        { kod: "yuzUzun", ad: "Yüz uzunluğu" }, { kod: "kasKemeri", ad: "Kaş kemeri" }, { kod: "burunUzun", ad: "Burun boyu" },
        { kod: "burunGenis", ad: "Burun genişliği" }, { kod: "burunKalkik", ad: "Burun ucu" }, { kod: "dudakDolgun", ad: "Dudak dolgunluğu" },
        { kod: "gozBuyuk", ad: "Göz boyu" }, { kod: "kasKalin", ad: "Kaş kalınlığı" }
    ]
    readonly property var kupeler: [{ kod: "yok", ad: "Yok" }].concat(veri.kupeler || [])
    // Hazır başlangıç yüzleri (Stüdyo ilk açılış): hepsi serbestçe değiştirilebilir
    readonly property var hazirYuzler: [
        { kod: "h1", ad: "Can", a: { ten: 4, sac: "kisa", sacRenk: 1, kas: "kalin", yuz: "koseli", sakal: "kirli", gozRenk: 1,
                                     ince: { ceneGenis: 0.7, kasKemeri: 0.8, yuzUzun: 0.35, dudakDolgun: -0.4, elmacik: 0.3 }, yas: "yetiskin" } },
        { kod: "h2", ad: "Elif", a: { ten: 2, sac: "uzun", sacRenk: 3, kas: "kavisli", goz: "kirpikli", gozRenk: 2, dudakRenk: 6,
                                      ince: { dudakDolgun: 0.6, ceneSivri: 0.4, ceneGenis: -0.4, burunUzun: -0.3 } } },
        { kod: "h3", ad: "Kerem", a: { ten: 11, sac: "tiras", sacRenk: 0, kas: "gur", sakal: "tam", gozluk: "koseli",
                                       ince: { ceneGenis: 0.9, kasKemeri: 0.6, burunGenis: 0.5, yuzUzun: 0.3 }, yas: "yetiskin" } },
        { kod: "h4", ad: "Ayşe", a: { ten: 13, sac: "afro", sacRenk: 0, goz: "kirpikli", gozRenk: 0, dudakRenk: 7, kupe: "halka",
                                      ince: { dudakDolgun: 0.8, burunGenis: 0.4, elmacik: 0.5 } } },
        { kod: "h5", ad: "Mert", a: { ten: 0, sac: "yan_ayrik", sacRenk: 7, cil: true, gozRenk: 3, kas: "normal",
                                      ince: { ceneGenis: 0.4, burunKalkik: 0.4, dudakDolgun: -0.2 } } },
        { kod: "h6", ad: "Zeynep", a: { ten: 6, sac: "topuz", sacRenk: 2, goz: "badem", gozRenk: 6, kalem: true, kupe: "top",
                                        ince: { ceneGenis: -0.5, elmacik: 0.6, dudakDolgun: 0.4 } } },
        { kod: "h7", ad: "Hasan", a: { ten: 8, sac: "kisa", sacRenk: 9, sakal: "biyik", gozluk: "yuvarlak", yas: "yasli",
                                       ince: { ceneGenis: 0.5, burunUzun: 0.5, kasKemeri: 0.4 } } },
        { kod: "h8", ad: "Deniz", a: { ten: 9, sac: "orgu", sacRenk: 1, goz: "yuvarlak", gozRenk: 4, ince: { elmacik: 0.3 } } }
    ]
    readonly property var varsayilan: ({ surum: 3, ten: 4, sac: "kisa", sacRenk: 1, kas: "normal", kasRenk: -1, goz: "yuvarlak", gozRenk: 0,
                                       yuz: "oval", burun: "orta", agiz: "orta", dudakRenk: 0, kulak: "normal", sakal: "yok",
                                       gozluk: "yok", gozlukRenk: 0, baslik: "yok", baslikRenk: 0, cil: false, allik: true,
                                       kiyafet: "tisort", kiyafetRenk: 0, tenAyar: 0, yas: "genc",
                                       ince: {}, kupe: "yok", kalem: false })

    // ── Hazır ifadeler (çıkartmalar) ──
    readonly property var ifadeListesi: [
        ["gulumse", "Gülümseyen"], ["kahkaha", "Kahkaha atan"], ["gozkirp", "Göz kırpan"], ["kalp", "Aşık"],
        ["dil", "Dil çıkaran"], ["sasir", "Şaşkın"], ["dusun", "Düşünceli"], ["uzgun", "Üzgün"],
        ["kizgin", "Kızgın"], ["uykulu", "Uykulu"], ["opucuk", "Öpücük atan"], ["normal", "Sakin"],
        ["havali", "Havalı"], ["korku", "Korkmuş"]
    ]
    readonly property var hazirIfadeler: ({
        normal: { i: { mouthSmileLeft: 0.3, mouthSmileRight: 0.3, cheekSquintLeft: 0.1, cheekSquintRight: 0.1 }, b: {} },
        gulumse: { i: { mouthSmileLeft: 0.62, mouthSmileRight: 0.62, cheekSquintLeft: 0.18, cheekSquintRight: 0.18, eyeSquintLeft: 0.18, eyeSquintRight: 0.18 }, b: { roll: -3 } },   // gamze yok: Rain gamzesi yüzde çukur iz bırakıyordu
        kahkaha: { i: { jawOpen: 0.55, mouthSmileLeft: 1, mouthSmileRight: 1, cheekSquintLeft: 0.4, cheekSquintRight: 0.4, eyeBlinkLeft: 1, eyeBlinkRight: 1, mouthUpperUpLeft: 0.3, mouthUpperUpRight: 0.3, mouthLowerDownLeft: 0.35, mouthLowerDownRight: 0.35, browInnerUp: 0.25 }, b: { pitch: -9 } },
        gozkirp: { i: { mouthSmileLeft: 0.75, mouthSmileRight: 0.4, eyeBlinkLeft: 1, cheekSquintLeft: 0.55, browDownLeft: 0.35, mouthLeft: 0.15, browOuterUpRight: 0.3 }, b: { roll: 7, yaw: -6 } },
        kalp: { i: { mouthSmileLeft: 0.85, mouthSmileRight: 0.85, jawOpen: 0.12, cheekSquintLeft: 0.4, cheekSquintRight: 0.4, browInnerUp: 0.55 }, b: { roll: -9 }, allik: 1.6, kalpGoz: true },
        dil: { i: { jawOpen: 0.42, tongueOut: 1, mouthSmileLeft: 0.35, mouthSmileRight: 0.35, eyeBlinkRight: 0.9, eyeSquintLeft: 0.3, cheekSquintRight: 0.4, mouthLowerDownLeft: 0.3, mouthLowerDownRight: 0.3 }, b: { roll: -6 } },
        sasir: { i: { jawOpen: 0.45, mouthFunnel: 0.5, eyeWideLeft: 1, eyeWideRight: 1, browInnerUp: 0.85, browOuterUpLeft: 0.8, browOuterUpRight: 0.8 }, b: { pitch: -3 } },
        dusun: { i: { mouthPucker: 0.3, mouthLeft: 0.55, browDownRight: 0.4, browOuterUpLeft: 0.55, eyeLookUpLeft: 0.6, eyeLookUpRight: 0.6, eyeLookOutLeft: 0.4, eyeLookInRight: 0.4, mouthPressRight: 0.3 }, b: { roll: 6, yaw: 8, pitch: -4 } },
        uzgun: { i: { mouthFrownLeft: 0.85, mouthFrownRight: 0.85, browInnerUp: 0.95, mouthShrugLower: 0.45, eyeLookDownLeft: 0.45, eyeLookDownRight: 0.45, eyeSquintLeft: 0.15, eyeSquintRight: 0.15, mouthRollLower: 0.2 }, b: { pitch: 9 } },
        kizgin: { i: { browDownLeft: 1, browDownRight: 1, eyeSquintLeft: 0.55, eyeSquintRight: 0.55, mouthFrownLeft: 0.55, mouthFrownRight: 0.55, noseSneerLeft: 0.7, noseSneerRight: 0.7, mouthPressLeft: 0.4, mouthPressRight: 0.4, jawForward: 0.2, mouthUpperUpLeft: 0.25, mouthUpperUpRight: 0.25 }, b: { pitch: 5 } },
        uykulu: { i: { eyeBlinkLeft: 0.78, eyeBlinkRight: 0.78, jawOpen: 0.22, mouthFunnel: 0.3, browInnerUp: 0.35, mouthFrownLeft: 0.15, mouthFrownRight: 0.15 }, b: { roll: 11, pitch: 5 } },
        opucuk: { i: { mouthPucker: 1, mouthFunnel: 0.2, eyeBlinkLeft: 1, eyeBlinkRight: 0.25, cheekSquintLeft: 0.35, browInnerUp: 0.2 }, b: { roll: -6, yaw: 5 }, allik: 1.4 },
        havali: { i: { mouthSmileLeft: 0.65, mouthDimpleLeft: 0.3, eyeSquintLeft: 0.45, eyeSquintRight: 0.45, browDownRight: 0.3, browOuterUpLeft: 0.4, mouthPressRight: 0.3 }, b: { yaw: 9, roll: 4, pitch: 2 } },
        korku: { i: { jawOpen: 0.25, mouthStretchLeft: 0.8, mouthStretchRight: 0.8, eyeWideLeft: 1, eyeWideRight: 1, browInnerUp: 1, mouthLowerDownLeft: 0.5, mouthLowerDownRight: 0.5, mouthFrownLeft: 0.3, mouthFrownRight: 0.3 }, b: { pitch: 3 } }
    })
    // Hazır ifade adı verilince ifadeler + baş pozunu birlikte ayarla
    function ifadeUygula(ad) {
        var h = hazirIfadeler[ad] || hazirIfadeler.normal
        k.ifadeler = h.i; k.bas = h.b; k.allikEk = h.allik || 1.0; k.kalpGoz = h.kalpGoz === true
    }
    property real allikEk: 1.0
    property bool kalpGoz: false              // "Aşık" çıkartması: gözler kalp olur

    // ── Mark 1 (2D) kayıtlarını dönüştür ──
    function donustur(a) {
        var v = Object.assign({}, varsayilan)
        if (!a) return v
        if (a.surum >= 3) return Object.assign(v, a)
        if (a.surum === 2) {
            v = Object.assign(v, a); v.surum = 3
            if (typeof a.ten === "number") v.ten = tenEski[a.ten] !== undefined ? tenEski[a.ten] : v.ten
            return v
        }
        var sac = ["yok", "kisa", "dalgali", "yan_ayrik", "uzun", "kivircik", "topuz", "atkuyrugu", "kakul", "kisa"]
        var kas = ["ince", "kalin", "kavisli", "duz"], goz = ["yuvarlak", "badem", "kirpikli"], burun = ["kucuk", "orta", "genis"]
        var sakal = ["yok", "kirli", "biyik", "keci", "tam"], gozluk = ["yok", "yuvarlak", "koseli", "gunes"]
        var baslik = ["yok", "bere", "kep", "yok"], yuz = ["oval", "yuvarlak", "koseli"]
        function s(l, i, d) { return (i !== undefined && i >= 0 && i < l.length) ? l[i] : d }
        v.ten = (a.ten !== undefined && tenEski[a.ten] !== undefined) ? tenEski[a.ten] : v.ten
        v.sac = s(sac, a.sac, v.sac); v.sacRenk = a.sacRenk !== undefined ? a.sacRenk : v.sacRenk
        v.kas = s(kas, a.kas, v.kas); v.goz = s(goz, a.goz, v.goz)
        v.gozRenk = a.gozRenk !== undefined ? a.gozRenk : (a.goz_renk || 0)
        v.burun = s(burun, a.burun, v.burun); v.dudakRenk = a.dudak || 0
        v.sakal = s(sakal, a.sakal, v.sakal); v.gozluk = s(gozluk, a.gozluk, v.gozluk)
        v.baslik = s(baslik, a.sapka, v.baslik); v.baslikRenk = a.sapkaRenk || 0
        v.yuz = s(yuz, a.yuz, v.yuz); v.cil = a.cil === true; v.allik = a.allik !== false
        if (a.kimlik) v.kimlik = a.kimlik
        return v
    }
    function renk(palet, d) { return typeof d === "string" ? d : palet[Math.max(0, d || 0) % palet.length] }
    function bul(liste, kod) { for (var i = 0; i < liste.length; i++) if (liste[i].kod === kod) return liste[i]; return liste[0] }

    // Ten: palet rengi + sıcak/soğuk ince ayar (tenAyar -1 soğuk/pembe … +1 sıcak/sarı)
    readonly property color tenTaban: renk(tenler, m.ten)
    readonly property color tenRengi: {
        var t = Math.max(-1, Math.min(1, m.tenAyar || 0)), c = tenTaban
        return t >= 0 ? Qt.tint(c, Qt.rgba(1.0, 0.78, 0.35, 0.22 * t)) : Qt.tint(c, Qt.rgba(0.95, 0.6, 0.65, -0.22 * t))
    }
    readonly property var kiyafetP: bul(veri.kiyafetler || [{ kod: "tisort" }], m.kiyafet || "tisort")
    readonly property color sacRengi: renk(saclar, m.sacRenk)
    readonly property color kasRengi: (m.kasRenk === undefined || m.kasRenk < 0) ? Qt.darker(sacRengi, 1.15) : renk(saclar, m.kasRenk)
    readonly property color dudakRengi: renk(dudaklar, m.dudakRenk)
    readonly property var gozSekli: bul(gozSekilleri, m.goz)
    readonly property var sacP: bul(veri.saclar, m.sac)
    readonly property var baslikP: m.baslik === "yok" ? null : bul(veri.basliklar, m.baslik)
    readonly property bool sacGorunur: m.sac !== "yok" && !(baslikP && (baslikP.sacGizle.indexOf("*") >= 0 || baslikP.sacGizle.indexOf(m.sac) >= 0))
    readonly property bool kulakGorunur: !(sacGorunur && sacP.kulakGizle) && !(baslikP && baslikP.kulakGizle)

    // Saç: yüz şekli + başlık altında kafaya yatma (bere/kep: başlığın içinden saç taşmaz)
    readonly property var sacSekil: {
        if (!(baslikP && baslikP.sacBas)) return sekil
        var o = {}
        for (var n in sekil) o[n] = sekil[n]
        o[baslikP.sacBas] = 1.0
        return o
    }

    // Yüz şekli anahtarları (burun, ağız, yüz)
    readonly property var sekil: {
        var o = {}
        var l = [bul(yuzSekilleri, m.yuz).w, bul(burunlar, m.burun).w, bul(agizlar, m.agiz).w, gozSekli.w || {},
                 kulakSekilleri[m.kulak] || {}, bul(yaslar, m.yas || "genc").w, kulakGorunur ? {} : { kulakGizli: 1.0 }, m.ince || {}]
        var kp = bul(veri.kaslar, m.kas)
        if (m.kas === "yok") o.kasYok = 1
        else if (m.kas !== "kalin" && m.kas !== "gur") o.kasInce = 0.35      // Rain kaşı Memoji ölçeğinde kalın: varsayılan biraz incelir
        else if (kp && kp.anahtar) o[kp.anahtar] = 1
        if (m.kalem) o.gozKalemi = 1
        for (var i = 0; i < l.length; i++) for (var n in l[i]) o[n] = (o[n] || 0) + l[i][n]
        return o
    }
    // Göz küresi ölçeği (göz boyu ve yaş anahtarlarıyla birlikte)
    readonly property real gozOlcek: {
        var s = 1, t = veri.gozOlcek || {}
        for (var n in t) s += t[n] * (sekil[n] || 0)
        return s
    }
    // Boyun düzeltmesi: kafa ağının boyun köşeleri baş dönüşünün ~%70'ini geri alır (pivot çevresinde Rz·Rx·Ry)
    readonly property matrix4x4 boyunDuzelt: {
        var r = Math.PI / 180
        // yaw düzeltilmez: boyun dönme ekseni etrafında bir silindir, dönüş görünmez; düzeltmek çene altında katlanma yapar
        var a = -0.5 * pitch * r, b = 0, c = -0.5 * roll * r
        var ca = Math.cos(a), sa = Math.sin(a), cb = Math.cos(b), sb = Math.sin(b), cc = Math.cos(c), sc = Math.sin(c)
        var R = [[cc * cb - sc * sa * sb, -sc * ca, cc * sb + sc * sa * cb],
                 [sc * cb + cc * sa * sb, cc * ca, sc * sb - cc * sa * cb],
                 [-ca * sb, sa, ca * cb]]
        var o = [0, 0.55, 0.12], t = []
        for (var i = 0; i < 3; i++) t.push(R[i][0] * o[0] + R[i][1] * o[1] + R[i][2] * o[2] - o[i])
        return Qt.matrix4x4(R[0][0], R[0][1], R[0][2], t[0], R[1][0], R[1][1], R[1][2], t[1],
                            R[2][0], R[2][1], R[2][2], t[2], 0, 0, 0, 1)
    }
    // Başörtüsünün omuza dökülen kısmı (köşe ağırlığı UV0.y) başı değil gövdeyi izler: baş dönüşünü tümüyle geri alıp
    // gövdenin küçük dönüşünü uygular (Qt euler sırası R = Ry·Rx·Rz; boyun pivotu çevresinde). Kumaş boyunda yumuşakça burulur.
    readonly property matrix4x4 ortuDuzelt: {
        var m = Qt.matrix4x4()
        m.translate(Qt.vector3d(0, -0.55, -0.12))
        m.rotate(0.12 * yaw, Qt.vector3d(0, 1, 0)); m.rotate(0.08 * roll, Qt.vector3d(0, 0, 1))
        m.rotate(-roll, Qt.vector3d(0, 0, 1)); m.rotate(-pitch, Qt.vector3d(1, 0, 0)); m.rotate(-yaw, Qt.vector3d(0, 1, 0))
        m.translate(Qt.vector3d(0, 0.55, 0.12))
        return m
    }
    // Boştayken otomatik göz kırpma ve nefes — yalnız pencere görünür VE etkinken (GPU bütçesi: boşta 0 kare).
    // Qt Quick 3D sahne değişmedikçe yeniden çizmez; animasyon durunca çizim de durur.
    property real otoKirp: 0
    property real zaman: 0
    readonly property bool etkin: k.canli && k.visible && (Window.window ? (Window.window.active && Window.window.visibility !== Window.Minimized) : false)
    readonly property bool bosta: canli && Object.keys(ifadeler).length === 0
    function a(n) {
        var v = ifadeler[n]
        if (v === undefined) v = sekil[n]
        return v === undefined ? 0 : v
    }
    function kirp(n) { return Math.min(1, a(n) + otoKirp) }

    // Baş pozu (derece)
    property real elYaw: 0                    // fareyle döndürme (Stüdyo)
    readonly property real yaw: (bas.yaw || 0) + elYaw + (canli ? Math.sin(zaman * 0.45) * 4 : 0)
    readonly property real pitch: (bas.pitch || 0) + (canli ? Math.sin(zaman * 0.31 + 1) * 2 : 0)
    readonly property real roll: (bas.roll || 0) + (canli ? Math.sin(zaman * 0.23 + 2) * 1.5 : 0)

    // kareAraligi > 0 (ms): boşta animasyonu sabit hızda (ör. tablette 33 → 30 kare/sn); 0: ekran yenilemesiyle
    property int kareAraligi: 0
    FrameAnimation { running: k.etkin && k.kareAraligi <= 0; onTriggered: k.zaman += frameTime }
    Timer { running: k.etkin && k.kareAraligi > 0; interval: Math.max(16, k.kareAraligi); repeat: true
            onTriggered: k.zaman += interval / 1000 }
    SequentialAnimation {
        running: k.etkin; loops: Animation.Infinite
        PauseAnimation { duration: 2600 + Math.random() * 2400 }
        NumberAnimation { target: k; property: "otoKirp"; to: 1; duration: 80; easing.type: Easing.InQuad }
        NumberAnimation { target: k; property: "otoKirp"; to: 0; duration: 130; easing.type: Easing.OutQuad }
    }

    // Ayrıntı düzeyi (LOD): küçük çizimlerde (profil, kilit ekranı, çıkartma, stüdyo küçük resimleri) düşük saç ağı
    // kaliteli: tek seferlik çizimler (profil resmi, çıkartma, küçük resim) — 8x MSAA, tam LOD; çağıran 2x boyutta çizip küçültür
    property bool kaliteli: false
    // Kalite kademesi: gerçek GPU (dahili Intel/AMD dahil) her zaman tam ağ + 4x MSAA; yazılımsal çizicide (llvmpipe) hafif yol.
    // Boşta maliyet her iki kademede de sıfır: çizim yalnız görünür ve hareketliyken olur.
    MemojiKalite { id: kademe }
    readonly property bool yuksekKademe: kademe ? kademe.yuksek : true
    property bool dusuk: !kaliteli && !yuksekKademe && boyut * yakinlik < 300  // dışarıdan da zorlanabilir
    component Ag: MemojiAg { dosya: Qt.resolvedUrl("../../memoji3b/memoji3b.npz") }
    readonly property var agirliklar: {
        var o = Object.assign({}, sekil)
        for (var n in ifadeler) o[n] = ifadeler[n]
        o.eyeBlinkLeft = kirp("eyeBlinkLeft"); o.eyeBlinkRight = kirp("eyeBlinkRight")
        // göz kapanırken kısma (alt kapağın yükselmesi) söner: ikisi birlikte alt kapağı üst kapağın içine sokuyordu
        if (o.eyeSquintLeft) o.eyeSquintLeft *= 1 - 0.85 * o.eyeBlinkLeft
        if (o.eyeSquintRight) o.eyeSquintRight *= 1 - 0.85 * o.eyeBlinkRight
        // kapalı gözün kirpik çizgisi yükselen yanağı izler (rain_uret.py kirpik_seridi "kk_*" anahtarları)
        var yanlar = ["Left", "Right"], izle = ["cheekSquint", "mouthSmile", "eyeSquint"]
        for (var i = 0; i < 2; i++) {
            var kb = o["eyeBlink" + yanlar[i]]
            for (var j = 0; j < 3; j++) {
                var w = kb > 0.01 ? kb * (o[izle[j] + yanlar[i]] || 0) : 0
                if (w > 0.001) o["kk_" + izle[j] + yanlar[i]] = w
            }
            if (kb > 0.01 && kb < 0.99) o["kk_orta" + yanlar[i]] = 4 * kb * (1 - kb)
        }
        return o
    }
    // Yansıma noktası: kapak kapanınca (kırpma + kısma) küçülüp kaybolur
    readonly property var pariltiAg: ({
        eyeBlinkLeft: Math.min(1, agirliklar.eyeBlinkLeft + 0.8 * a("eyeSquintLeft")),
        eyeBlinkRight: Math.min(1, agirliklar.eyeBlinkRight + 0.8 * a("eyeSquintRight")),
        gozBuyuk: sekil.gozBuyuk || 0
    })

    // ── Malzemeler (hepsi tek ucuz gölgelendirici; gerçek zamanlı gölge yok, AO pişmiş) ──
    component Yumusak: CustomMaterial {
        shadingMode: CustomMaterial.Shaded
        vertexShader: "memoji3b-yumusak.vert"
        fragmentShader: "memoji3b-yumusak.frag"
        property color renk: "#EDB98A"
        property color ikinciRenk: "#3B2A1E"     // ten malzemesinde kaş rengi
        property color dudakRenk: "#D9827A"
        property real dudakGuc: 0
        property color allikRenk: "#F08A80"
        property real allikGuc: 0
        property color cilRenk: "#9A5A3A"
        property real cilGuc: 0
        property real aoGuc: 1.0
        property real puruz: 0.55
        property real parlaklik: 0.22
        property real sarma: 0.55
        property color sicak: "#FF6A4A"
        property color kenarRenk: "#FFE9DE"
        property real kenarGuc: 0.16
        property color gokRenk: "#C9D6EA"
        property color yerRenk: "#8A6A5A"
        property real ortamGuc: 0.42
        property real sacParlak: 0.0
        property real soluk: 0.0
        property real tur: 0                   // 0 ten(+kaş+kirpik), 1 göz, 2 kumaş, 3 saç, 4 köşe rengi (ağız içi)
        property real dokuGuc: 0
        property TextureInput doku: TextureInput { texture: tenDoku }
        property matrix4x4 boyunDuzelt: Qt.matrix4x4()
        property vector3d gozMerkez: Qt.vector3d(0.337, 0.007, 0.429)   // sol göz merkezi (sağ: x aynası)
        property real gozR: 0.264
        property vector3d gozIris: Qt.vector3d(0.45, 0.46, 0.115)       // iris merkezi (u, v) ve yarıçapı (doku koordinatı)
        property real sacBoya: 0                // ten: saç çizgisi boyası (kabuğun testere kenarını örter)
        property vector3d sacCizgi: Qt.vector3d(0, 0.5, 0)
        property color sacBoyaRenk: "#3B2A1E"
        property real sacGecis: 0.06            // saç çizgisi boyasının deride söndüğü mesafe (kazıtmada geniş)
        property vector3d kulakNokta: Qt.vector3d(0.9, 0.0, -0.1)
        property real kenarAlfa: 0              // 1: UV0.y kenar alfası (sakal)
        property real sss: 0                    // 1: tende kanal başına ışık sarması (gölge kenarı sıcak kırmızı)
        property vector2d kasX: Qt.vector2d(0.13, 0.64)        // kaş iç/dış ucu |x| (deriye boyanan kaş)
        property vector4d kasBicim: Qt.vector4d(0.8, 0.72, -0.08, 0)   // kalınlık iç/dış, kaydırma, kavis
        // kaşın doku koordinatındaki tanımı (rain_uret.kas_uv_uydur): merkez eğrisi, yarıkalınlık, boyuna koordinat
        property vector4d kasUA: Qt.vector4d(0.6, 0, 0, 0)
        property real kasUH: 0.01
        property vector4d kasUB: Qt.vector4d(0, 1, 0, 0)
        property real kasGuc: 0
        property real kalem: 0                  // 1: göz kalemi (kapak çizgisi biraz kalınlaşır)
        property real alfaGuc: 1.0              // sakal/kirli sakal saydamlık çarpanı
        property real benek: 0                  // 1: kirli sakal (noktalı kıl dipleri)
    }
    // Rain dokuları (CC BY 4.0, Blender Foundation): rain_uret.py doku/ altına küçültülmüş olarak koyar
    Texture { id: tenDoku; source: Qt.resolvedUrl("../../memoji3b/doku/ten.png"); generateMipmaps: true; mipFilter: Texture.Linear }
    Texture { id: gozDoku; source: Qt.resolvedUrl("../../memoji3b/doku/goz.png"); generateMipmaps: true; mipFilter: Texture.Linear }
    Texture { id: sacDoku; source: Qt.resolvedUrl("../../memoji3b/doku/sac.png"); generateMipmaps: true; mipFilter: Texture.Linear }
    Texture { id: kumasDoku; source: Qt.resolvedUrl("../../memoji3b/doku/kumas.png"); generateMipmaps: true; mipFilter: Texture.Linear }
    // Koyu tende kenar ışığı ve gökyüzü ortamı grileştirmesin: tenin kendi tonuyla
    // Kaş biçimi (deriye boyanan kaş): kalınlık iç/dış uç, dikey kaydırma, kavis (kaş yarıkalınlığı biriminde)
    readonly property var kasTablo: ({ normal: [0.8, 0.72, -0.08, 0], ince: [0.58, 0.42, -0.2, 0], kalin: [1.15, 1.05, 0.08, 0],
                                       kavisli: [0.8, 0.74, -0.45, 1.5], duz: [0.9, 0.84, 0.2, -0.9], gur: [1.45, 1.22, 0.18, 0], yok: [0.8, 0.72, 0, 0] })
    readonly property vector4d kasBicimi: {
        var b = kasTablo[m.kas] || kasTablo.normal
        var s = 1 + 0.4 * Math.max(-1, Math.min(1, (m.ince && m.ince.kasKalin) || 0))
        return Qt.vector4d(b[0] * s, b[1] * s, b[2], b[3])
    }
    readonly property real tenParlak: 0.299 * tenRengi.r + 0.587 * tenRengi.g + 0.114 * tenRengi.b
    Yumusak {
        id: tenMalz
        dokuGuc: 1.0; boyunDuzelt: k.boyunDuzelt
        renk: k.tenRengi; ikinciRenk: k.kasRengi; dudakRenk: k.dudakRengi; dudakGuc: 0.5
        allikRenk: Qt.tint(k.tenRengi, k.tenParlak > 0.45 ? "#80F0607A" : "#80B8404A"); allikGuc: (k.m.allik ? 0.5 : 0.1) * k.allikEk
        cilRenk: Qt.darker(k.tenRengi, 1.32); cilGuc: k.m.cil ? 0.7 : 0
        kasX: k.veri.kasX ? Qt.vector2d(k.veri.kasX[0], k.veri.kasX[1]) : Qt.vector2d(0.13, 0.64)
        kasBicim: k.kasBicimi; kasGuc: (k.m.kas === "yok" || !k.veri.kasUV) ? 0 : 1;
        kasUA: k.veri.kasUV ? Qt.vector4d(k.veri.kasUV[0], k.veri.kasUV[1], k.veri.kasUV[2], k.veri.kasUV[3]) : Qt.vector4d(0.6, 0, 0, 0)
        kasUH: k.veri.kasUV ? k.veri.kasUV[4] : 0.01
        kasUB: k.veri.kasUV ? Qt.vector4d(k.veri.kasUV[5], k.veri.kasUV[6], k.veri.kasUV[7], k.veri.kasUV[8]) : Qt.vector4d(0, 1, 0, 0); kalem: k.m.kalem ? 1 : 0
        sicak: Qt.tint("#FF5A3C", Qt.rgba(k.tenRengi.r, k.tenRengi.g, k.tenRengi.b, 0.3))
        kenarRenk: Qt.lighter(k.tenRengi, 1.35); kenarGuc: 0.14
        gokRenk: Qt.tint("#C9D6EA", Qt.rgba(k.tenRengi.r, k.tenRengi.g, k.tenRengi.b, 0.55))
        parlaklik: 0.18 + 0.08 * (1 - k.tenParlak)
        sss: 1.0
        sacBoya: (k.sacGorunur && k.sacP && k.sacP.cizgi) ? 1.0 : 0.0
        sacCizgi: (k.sacP && k.sacP.cizgi) ? Qt.vector3d(k.sacP.cizgi[0], k.sacP.cizgi[1], k.sacP.cizgi[2]) : Qt.vector3d(0, 0.5, 0)
        sacBoyaRenk: k.m.sac === "tiras" ? tirasMalz.renk : k.sacRengi
        sacGecis: (k.sacP && k.sacP.gecis) ? k.sacP.gecis : 0.06
        kulakNokta: k.veri.kulak ? Qt.vector3d(k.veri.kulak[0], k.veri.kulak[1], k.veri.kulak[2]) : Qt.vector3d(0.9, 0.0, -0.1)
    }
    Yumusak { id: sacMalz; renk: k.sacRengi; puruz: 0.42; sarma: 0.4; sicak: "#402010"; kenarGuc: 0.03 + 0.18 * sacParlak; kenarRenk: Qt.lighter(k.sacRengi, 1.6)
              sacParlak: 0.5 * ((k.sacP && k.sacP.parlak !== undefined) ? k.sacP.parlak : 0.62); parlaklik: 0.0; aoGuc: 1.15   // yarı yarıya: plastik parlama yok
              tur: 3; dokuGuc: (k.sacP && k.sacP.doku) ? 1.0 : 0.0; doku: TextureInput { texture: sacDoku } }
    Yumusak { id: gozMalz; tur: 1; gozIris: k.veri.gozIris ? Qt.vector3d(k.veri.gozIris[0], k.veri.gozIris[1], k.veri.gozIris[2]) : Qt.vector3d(0.45, 0.46, 0.115); gozMerkez: Qt.vector3d(k.veri.gozler.L[0], k.veri.gozler.L[1], k.veri.gozler.L[2]); gozR: k.veri.RE; renk: Qt.lighter(k.renk(k.gozRenkleri, k.m.gozRenk), 1.2); doku: TextureInput { texture: gozDoku }
              dudakGuc: 0; allikGuc: 0; puruz: 0.22; parlaklik: 0.5; sarma: 0.35; kenarGuc: 0.0; aoGuc: 0 }
    Yumusak { id: agizMalz; tur: 4; renk: "#FFFFFF"; puruz: 0.4; parlaklik: 0.25; sarma: 0.45; kenarGuc: 0.0; sicak: "#401010" }
    Yumusak { id: govdeTenMalz; renk: k.tenRengi; sicak: tenMalz.sicak; dudakGuc: 0; allikGuc: 0; soluk: 1.0
              sourceBlend: CustomMaterial.SrcAlpha; destinationBlend: CustomMaterial.OneMinusSrcAlpha
              sourceAlphaBlend: CustomMaterial.One; destinationAlphaBlend: CustomMaterial.OneMinusSrcAlpha }
    Yumusak { id: sakalMalz; renk: Qt.lighter(k.sacRengi, 1.08); puruz: 0.85; sarma: 0.5; sicak: "#402010"; kenarGuc: 0.0; kenarRenk: Qt.lighter(k.sacRengi, 1.5); sacParlak: 0.06; parlaklik: 0.0
              tur: 3; dokuGuc: 0.7; kenarAlfa: 1.0; doku: TextureInput { texture: sacDoku }
              sourceBlend: CustomMaterial.SrcAlpha; destinationBlend: CustomMaterial.OneMinusSrcAlpha
              sourceAlphaBlend: CustomMaterial.One; destinationAlphaBlend: CustomMaterial.OneMinusSrcAlpha }
    Yumusak { id: kiyafetMalz; renk: k.renk(k.kiyafetRenkleri, k.m.kiyafetRenk); puruz: 0.85; parlaklik: 0.06; sarma: 0.5; sicak: "#302020"; kenarGuc: 0.18
              kenarRenk: Qt.lighter(k.renk(k.kiyafetRenkleri, k.m.kiyafetRenk), 1.4); soluk: 1.0
              dudakRenk: k.kiyafetP.ikinci || "#F3F1EC"; dudakGuc: 1.0
              tur: 2; dokuGuc: k.kiyafetP.kod === "rain" ? 1.0 : 0.0; doku: TextureInput { texture: kumasDoku }
              sourceBlend: CustomMaterial.SrcAlpha; destinationBlend: CustomMaterial.OneMinusSrcAlpha
              sourceAlphaBlend: CustomMaterial.One; destinationAlphaBlend: CustomMaterial.OneMinusSrcAlpha }
    Yumusak { id: tirasMalz; renk: Qt.tint(k.tenRengi, Qt.rgba(k.sacRengi.r, k.sacRengi.g, k.sacRengi.b, 0.72)); puruz: 0.8; parlaklik: 0.05; sarma: 0.45; kenarGuc: 0.06; sacParlak: 0.15; tur: 3 }
    // kirli sakal: saç renginde, yarı saydam, kenarları deriye eriyen ince gölge (opak açık yama değil)
    Yumusak { id: kirliMalz; renk: Qt.darker(k.sacRengi, 1.2); puruz: 0.85; parlaklik: 0.0; sarma: 0.55; kenarGuc: 0.0; sacParlak: 0.02; aoGuc: 0.3
              tur: 3; dokuGuc: 0.2; kenarAlfa: 1.0; alfaGuc: 0.66; benek: 1; doku: TextureInput { texture: sacDoku }
              sourceBlend: CustomMaterial.SrcAlpha; destinationBlend: CustomMaterial.OneMinusSrcAlpha
              sourceAlphaBlend: CustomMaterial.One; destinationAlphaBlend: CustomMaterial.OneMinusSrcAlpha }
    Yumusak { id: baslikMalz; renk: k.renk(k.baslikRenkleri, k.m.baslikRenk); puruz: 0.75; parlaklik: 0.12; sarma: 0.4; sicak: "#202020"; kenarGuc: 0.12
              boyunDuzelt: k.ortuDuzelt }
    // Filmik ton eşleme beyazı griye çeker: yansıma ışımayla gerçekten beyaz görünür
    PrincipledMaterial { id: parlakMalz; baseColor: "#FFFFFF"; emissiveFactor: Qt.vector3d(2.4, 2.4, 2.4); specularAmount: 0; lighting: PrincipledMaterial.NoLighting }
    PrincipledMaterial { id: kalpMalz; baseColor: "#F2243F"; vertexColorsEnabled: true; roughness: 0.25; specularAmount: 0.7 }
    PrincipledMaterial { id: cerceveMalz; baseColor: k.renk(k.gozlukRenkleri, k.m.gozlukRenk); roughness: 0.28; specularAmount: 0.6 }
    PrincipledMaterial { id: kupeMalz; baseColor: k.m.kupe === "top" ? "#F4EFE6" : "#D9B25A"; metalness: k.m.kupe === "top" ? 0.0 : 1.0; roughness: 0.25 }
    PrincipledMaterial { id: camMalz
        baseColor: (k.gozlukP && k.gozlukP.koyuluk > 0.5) ? "#2A2A30" : "#DDEBFF"
        opacity: k.gozlukP ? k.gozlukP.koyuluk : 0.1; alphaMode: PrincipledMaterial.Blend
        roughness: 0.05; specularAmount: 1.0; depthDrawMode: Material.NeverDepthDraw }
    readonly property var gozlukP: m.gozluk === "yok" ? null : bul(veri.gozlukler, m.gozluk)

    // ── Sahne ──
    // Çizim çağrısı (tipik): bas(+kaş+kirpik) · ağız içi · gözler · yansıma · saç · kıyafet = 6; sakal/gözlük/başlık/küpe seçilince +1'er
    View3D {
        id: v
        anchors.fill: parent
        environment: SceneEnvironment {
            backgroundMode: SceneEnvironment.Transparent
            antialiasingMode: k.kenarYumusat ? SceneEnvironment.MSAA : SceneEnvironment.NoAA
            antialiasingQuality: k.kaliteli ? SceneEnvironment.VeryHigh : (k.dusuk ? SceneEnvironment.Medium : SceneEnvironment.High)   // canlı: 4x (dahili GPU 60 fps bütçesi); tek seferlik: 8x
            tonemapMode: SceneEnvironment.TonemapModeFilmic
        }
        camera: kamera
        PerspectiveCamera {
            id: kamera
            position: Qt.vector3d(0, k.odakY, 9.9 / k.yakinlik)
            fieldOfView: 20; clipNear: 1; clipFar: 30
        }
        // Rain stüdyo ışığına benzer üç ışık: sıcak ana, serin dolgu, arkadan kenar
        DirectionalLight { eulerRotation: Qt.vector3d(-32, -28, 0); brightness: 1.3; color: "#FFF3E6"; ambientColor: "#1E1C1C" }
        DirectionalLight { eulerRotation: Qt.vector3d(-6, 42, 0); brightness: 0.45; color: "#E4EEFF" }
        DirectionalLight { eulerRotation: Qt.vector3d(-20, 160, 0); brightness: 1.2; color: "#FFF6EE" }

        Node {
            id: kok
            y: k.bosta ? Math.sin(k.zaman * 1.6) * 0.012 : 0
            // Gövde ve kıyafet: başın dönüşünü çok az izler (boyun kafa ağının parçası; boyunDuzelt ile gövdeyi izler)
            Node {
                position: Qt.vector3d(0, -1.2, -0.12)
                eulerRotation: Qt.vector3d(0, k.yaw * 0.12, k.roll * 0.08)
                Model { position: Qt.vector3d(0, 1.2, 0.12); geometry: Ag { ad: "govde_" + (k.kiyafetP.kod || "tisort") }
                        materials: [kiyafetMalz] }
                Model { position: Qt.vector3d(0, 1.2, 0.12); geometry: Ag { ad: k.kiyafetP.ten || "govde_rain_ten" }
                        materials: [govdeTenMalz]; visible: !!k.kiyafetP.ten }
            }
            Node {
                id: basPivot
                position: Qt.vector3d(0, -0.55, -0.12)
                eulerRotation: Qt.vector3d(k.pitch, k.yaw, k.roll)
                Node {
                    position: Qt.vector3d(0, 0.55, 0.12)
                    Model { geometry: Ag { ad: "bas"; agirlik: k.agirliklar }
                            materials: [tenMalz] }
                    Model { geometry: Ag { ad: "agiz"; agirlik: k.agirliklar }
                            materials: [agizMalz] }
                    // kirpik şeridi yalnız "Kirpikli" gözde (ayrı ağ: kapalı gözde kapağın altından taşan parça kalmaz)
                    Model { geometry: Ag { ad: "kirpik"; agirlik: k.gozSekli.kirpik === true ? k.agirliklar : ({}) }
                            materials: [tenMalz]; visible: k.gozSekli.kirpik === true }
                    Model { geometry: Ag { ad: "gozler"; agirlik: k.agirliklar }
                            materials: [gozMalz]; visible: !k.kalpGoz }
                    Model { geometry: Ag { ad: "parilti"; agirlik: k.pariltiAg }
                            materials: [parlakMalz]; visible: !k.kalpGoz }
                    Model { geometry: Ag { ad: "kalp" }
                            materials: [kalpMalz]; visible: k.kalpGoz
                            scale: Qt.vector3d(1, 1, 1).times(1.0 + (k.etkin ? 0.04 * Math.sin(k.zaman * 7) : 0)) }
                    Model { geometry: Ag { ad: "sac_" + (k.m.sac === "yok" ? "kisa" : k.m.sac) + (k.dusuk ? "_d" : ""); agirlik: k.sacSekil }
                            materials: [k.m.sac === "tiras" ? tirasMalz : sacMalz]; visible: k.sacGorunur }
                    Model { geometry: Ag { ad: "sakal_" + (k.m.sakal === "yok" ? "biyik" : k.m.sakal); agirlik: k.agirliklar }
                            materials: [k.m.sakal === "kirli" ? kirliMalz : sakalMalz]
                            visible: k.m.sakal !== "yok" }
                    Model { geometry: Ag { ad: "baslik_" + (k.baslikP ? k.baslikP.kod : "bere"); agirlik: (k.baslikP && k.baslikP.ifade) ? k.agirliklar : ({}) }
                            materials: [baslikMalz]; visible: !!k.baslikP }
                    Model { geometry: Ag { ad: "gozluk_" + (k.gozlukP ? k.gozlukP.kod : "yuvarlak") }
                            materials: [cerceveMalz]; visible: !!k.gozlukP }
                    Model { geometry: Ag { ad: "gozluk_" + (k.gozlukP ? k.gozlukP.kod : "yuvarlak") + "_cam" }
                            materials: [camMalz]; visible: !!k.gozlukP }
                    Model { geometry: Ag { ad: "kupe_" + (k.m.kupe && k.m.kupe !== "yok" ? k.m.kupe : "halka") }
                            materials: [kupeMalz]; visible: !!k.m.kupe && k.m.kupe !== "yok" && k.kulakGorunur }
                }
            }
        }
    }
}
