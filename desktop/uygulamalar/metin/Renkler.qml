import QtQuick
import Angora

// Metin Düzenleyici renkleri: hepsi Tema'dan türer (koyu/açık, vurgu rengi, yüksek karşıtlık). Tema değişince
// (Ayarlar ya da gün batımında otomatik koyu mod) bağlar kendiliğinden güncellenir; sözdizimi paleti de arka uca
// (Metin.paletAyarla) gider ve açık belgeler aynı karede yeniden boyanır — uygulama yeniden açılmadan, titremeden.
// Sözdizimi paletleri WCAG AA (≥ 4.5:1; yüksek karşıtlıkta ≥ 7:1) kağıt ve geçerli satır zemini üstünde ölçüldü.
QtObject {
    id: r
    readonly property bool koyu: Tema.koyu
    readonly property bool yk: Tema.yuksekKarsitlik

    function _l(c) {
        function k(v) { return v <= 0.03928 ? v / 12.92 : Math.pow((v + 0.055) / 1.055, 2.4) }
        return 0.2126 * k(c.r) + 0.7152 * k(c.g) + 0.0722 * k(c.b)
    }
    function karsitlik(a, b) { var x = _l(a), y = _l(b); return (Math.max(x, y) + 0.05) / (Math.min(x, y) + 0.05) }
    function karistir(on, arka, a) { return Qt.rgba(on.r * a + arka.r * (1 - a), on.g * a + arka.g * (1 - a), on.b * a + arka.b * (1 - a), 1) }

    // Kağıt: açıkta beyaz yüzey, koyuda pencere zemini (göz yormayan koyu gri)
    readonly property color kagit: koyu ? Tema.zemin : Tema.yuzey
    readonly property color oluk: kagit                                   // satır numarası sütunu
    readonly property color olukCizgi: Tema.cizgi
    readonly property color satirNo: yk ? Tema.metin2 : koyu ? Tema.gri : Tema.metin2
    readonly property color satirNoEtkin: Tema.metin
    readonly property color gecerliSatir: Tema.uzerinde
    readonly property color metin: Tema.metin
    // Seçim: vurgu renginin kağıda karışmış tonu (opak) + normal yazı rengi: sözdizimi renkleri seçimde de okunur.
    // Pencere etkin değilken macOS gibi gri.
    readonly property color secim: karistir(Tema.vurgu, kagit, yk ? (koyu ? 0.55 : 0.4) : (koyu ? 0.42 : 0.28))
    readonly property color secimPasif: karistir(Tema.gri, kagit, koyu ? 0.35 : 0.25)
    readonly property color secimMetin: Tema.metin
    readonly property color imlec: yk ? Tema.metin : karsitlik(Tema.vurgu, kagit) >= 3 ? Tema.vurgu : Tema.metin
    readonly property color eslesme: koyu ? Tema.saydam(Tema.sari, 0.30) : Tema.saydam(Qt.color("#FFCC00"), 0.40)
    readonly property color eslesmeEtkin: Tema.sari
    readonly property color eslesmeEtkinMetin: "#1D1D1F"                 // sarı üstünde her iki modda da koyu yazı
    readonly property color yazimHata: Tema.kirmizi
    readonly property color serit: koyu ? Tema.yuzey2 : Tema.zemin        // bilgi şeritleri ve bul çubuğu zemini
    readonly property color uyariSerit: Tema.saydam(Tema.turuncu, koyu ? 0.22 : 0.16)
    readonly property color cubuk: Tema.saydam(Tema.metin, yk ? 0.6 : 0.32)   // kaydırma çubuğu
    readonly property color cubukUzerinde: Tema.saydam(Tema.metin, yk ? 0.8 : 0.5)
    readonly property color golge: koyu ? "#66000000" : "#26000000"

    readonly property var sozdizimi: yk ? (koyu ? _koyuYK : _acikYK) : (koyu ? _koyu : _acik)
    readonly property var _koyu: ({
        metin: "#F5F5F7", anahtar: "#FF7AB2", tur: "#6BDFFF", dize: "#FF8170", sayi: "#D9C97C", yorum: "#8C99A6",
        fonksiyon: "#67D1B5", onislemci: "#FFA14F", ozellik: "#A6E3D7", etiket: "#FF7AB2", sabit: "#D0A8FF",
        baslik: "#6BDFFF", kalin: "#F5F5F7", italik: "#F5F5F7", kod: "#FF8170", baglanti: "#6CB4FF", liste: "#FF7AB2",
        alinti: "#8C99A6", degisken: "#D0A8FF", yorumItalik: true })
    readonly property var _acik: ({
        metin: "#1D1D1F", anahtar: "#9B2393", tur: "#0B4F79", dize: "#C41A16", sayi: "#1C00CF", yorum: "#5D6C79",
        fonksiyon: "#2F6970", onislemci: "#643820", ozellik: "#2F6970", etiket: "#9B2393", sabit: "#6C36A9",
        baslik: "#0B4F79", kalin: "#1D1D1F", italik: "#1D1D1F", kod: "#C41A16", baglanti: "#0B57D0", liste: "#9B2393",
        alinti: "#5D6C79", degisken: "#6C36A9", yorumItalik: true })
    readonly property var _koyuYK: ({
        metin: "#FFFFFF", anahtar: "#FFB8D6", tur: "#9BE9FF", dize: "#FFA898", sayi: "#EEE09A", yorum: "#C4CCD4",
        fonksiyon: "#8EE8CF", onislemci: "#FFC285", ozellik: "#C4F0E7", etiket: "#FFB8D6", sabit: "#E2C9FF",
        baslik: "#9BE9FF", kalin: "#FFFFFF", italik: "#FFFFFF", kod: "#FFA898", baglanti: "#9FCDFF", liste: "#FFB8D6",
        alinti: "#C4CCD4", degisken: "#E2C9FF", yorumItalik: false })
    readonly property var _acikYK: ({
        metin: "#000000", anahtar: "#7A1B74", tur: "#083A5A", dize: "#9A1411", sayi: "#1600A3", yorum: "#3F4A55",
        fonksiyon: "#1F4D52", onislemci: "#4A2918", ozellik: "#1F4D52", etiket: "#7A1B74", sabit: "#4F2680",
        baslik: "#083A5A", kalin: "#000000", italik: "#000000", kod: "#9A1411", baglanti: "#0842A0", liste: "#7A1B74",
        alinti: "#3F4A55", degisken: "#4F2680", yorumItalik: false })
    // Arka uca giden tam palet (sözdizimi + yazım + arama renkleri)
    readonly property var arkaPalet: {
        var p = Object.assign({}, sozdizimi)
        p.yazimHata = String(yazimHata)
        p.eslesme = String(eslesme)
        p.eslesmeEtkin = String(eslesmeEtkin)
        p.eslesmeEtkinMetin = String(eslesmeEtkinMetin)
        return p
    }
}
