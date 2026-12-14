import QtQuick
import Angora

// Tablet: ekran klavyesi (squeekboard) ayarları. Kabuktaki klavye_arka.py ayarlar.json'daki klavye_* anahtarlarını
// anında uygular (düzenler, boyut canlı; tema/tuş biçimi/bölünmüş klavye için klavye yarım saniyede yenilenir).
Column {
    id: ek
    width: parent ? parent.width : 400
    spacing: 18
    readonly property var a: Sistem.ayarlar
    readonly property var duzenler: [{ ad: "Türkçe Q", deger: "tr" }, { ad: "Türkçe F", deger: "tr+f" }, { ad: "English (US)", deger: "us" }]
    readonly property var secili: (a.klavye_duzenler && a.klavye_duzenler.length) ? a.klavye_duzenler : ["tr"]
    function duzenAc(d, acik) {
        var l = secili.filter(function (x) { return x !== d })
        if (acik) l.push(d)
        if (l.length) Sistem.ayarla("klavye_duzenler", l)
    }
    function varsayilan(d) { Sistem.ayarla("klavye_duzenler", [d].concat(secili.filter(function (x) { return x !== d }))) }
    function ad(d) { for (var i = 0; i < duzenler.length; i++) if (duzenler[i].deger === d) return duzenler[i].ad; return d }

    Grup {
        baslik: "Klavyeler"
        altyazi: secili.length > 1 ? "Klavyedeki ⌨ tuşuna dokunup dil seçin; Emoji de aynı menüdedir. Fiziksel klavye varsayılan düzeni kullanır."
                                   : "Emoji için klavyedeki ⌨ tuşuna dokunun. Fiziksel klavye de bu düzeni kullanır."
        Repeater {
            model: ek.duzenler
            Satir {
                required property var modelData
                baslik: modelData.ad
                aciklama: ek.secili[0] === modelData.deger ? "Varsayılan" : ""
                Anahtar { acik: ek.secili.indexOf(modelData.deger) >= 0
                          etkin: !(ek.secili.length === 1 && ek.secili[0] === modelData.deger)   // en az bir klavye kalır
                          onDegisti: (x) => ek.duzenAc(modelData.deger, x) }
            }
        }
        Satir { visible: ek.secili.length > 1; baslik: "Varsayılan klavye"; cizgi: false
                Secici { width: 170; secenekler: ek.secili.map(function (d) { return ek.ad(d) }); currentIndex: 0
                         onActivated: (i) => ek.varsayilan(ek.secili[i]) } }
    }
    Grup {
        baslik: "Görünüm"
        Satir { baslik: "Renk"
                Secici { width: 170; secenekler: ["Sistemi izle", "Açık", "Koyu"]
                         currentIndex: Math.max(0, ["sistem", "acik", "koyu"].indexOf(a.klavye_tema || "sistem"))
                         onActivated: (i) => Sistem.ayarla("klavye_tema", ["sistem", "acik", "koyu"][i]) } }
        Satir { baslik: "Tuş biçimi"
                Secici { width: 170; secenekler: ["Klasik", "Düz", "Çerçeveli"]
                         currentIndex: Math.max(0, ["klasik", "duz", "cerceve"].indexOf(a.klavye_tus || "klasik"))
                         onActivated: (i) => Sistem.ayarla("klavye_tus", ["klasik", "duz", "cerceve"][i]) } }
        Satir { baslik: "Boyut"
                Secici { width: 170; secenekler: ["Küçük", "Normal", "Büyük"]
                         currentIndex: Math.max(0, ["kucuk", "normal", "buyuk"].indexOf(a.klavye_boyut || "normal"))
                         onActivated: (i) => Sistem.ayarla("klavye_boyut", ["kucuk", "normal", "buyuk"][i]) } }
        Satir { baslik: "Bölünmüş klavye"; aciklama: "Yatay tutarken tuşlar iki yana ayrılır, başparmaklarla yazmak kolaylaşır"; cizgi: false
                Anahtar { acik: a.klavye_bolunmus === true; onDegisti: (x) => Sistem.ayarla("klavye_bolunmus", x) } }
    }
    Grup {
        baslik: "Geri bildirim"
        Satir { baslik: "Tuş sesi"; aciklama: "Her tuşta hafif bir tık"
                Anahtar { acik: a.klavye_ses !== false; onDegisti: (x) => Sistem.ayarla("klavye_ses", x) } }
        Satir { baslik: "Titreşim"; aciklama: "Her tuşta kısa bir titreşim"; cizgi: false
                Anahtar { acik: a.klavye_titresim === true; onDegisti: (x) => Sistem.ayarla("klavye_titresim", x) } }
    }
    Grup {
        baslik: "Fiziksel klavye"
        altyazi: "USB ya da Bluetooth klavye bağlıyken yazı alanına dokununca ekran klavyesi açılmaz. Gerekirse sağ alttaki ⌨ düğmesiyle açabilirsiniz."
        Satir { baslik: "Fiziksel klavye bağlıyken ekran klavyesini gizle"; cizgi: false
                Anahtar { acik: a.klavye_fiziksel !== false; onDegisti: (x) => Sistem.ayarla("klavye_fiziksel", x) } }
    }
}
