pragma Singleton
import QtQuick

// Hareket sistemi (iOS gibi tek elden): yay ön ayarları, süreler, eğriler. Kabuk ve uygulamalar elle
// NumberAnimation süresi/eğrisi yazmak yerine bunları kullanır: her geçiş aynı "his"te olsun.
//  - Yay { tur: "varsayilan" }  : fiziksel yay (parmaktan kalan hızla sürer, yarıda kesilince hızını korur)
//  - Gecis { tur: "orta" }      : süreli geçiş (Behavior'lar, saydamlık), iOS ease-out eğrisi
// Ayarlar > Erişilebilirlik > "Hareketi Azalt" açıkken yaylar taşmasız ve kısa olur, yakınlaşmalar yerini
// solmaya bırakır (yüzeyler Hareket.azalt'a bakar).
QtObject {
    readonly property bool azalt: Tema.azHareket

    // Yaylar: [tepki (sn, sönümsüz salınım süresi), sönüm oranı (1 = taşmasız)] — SwiftUI .spring(response:dampingFraction:)
    readonly property var yaylar: ({
        varsayilan: [0.42, 0.86],    // açılış/kapanış, paneller
        hizli: [0.30, 1.0],          // küçük öğeler, geri dönüşler
        yayli: [0.50, 0.74],         // hafif taşan (klasör, simgenin yerine oturması)
        yumusak: [0.55, 1.0],        // büyük yüzeylerin sakin hareketi (duvar kâğıdı)
        sert: [0.24, 0.92]           // basma geri bildirimi
    })
    function yay(tur) { return azalt ? [0.22, 1.0] : (yaylar[tur] || yaylar.varsayilan) }

    // Süreler (ms): kisa (basma, renk), orta (saydamlık, küçük kaymalar), uzun (büyük geçişler)
    readonly property var sureler: ({ kisa: 140, orta: 260, uzun: 400 })
    function sure(tur) { var s = sureler[tur] || (typeof tur === "number" ? tur : 260); return azalt ? Math.min(s, 120) : s }
    // iOS ease-out (UIViewAnimationCurveEaseOut'tan biraz daha "yaylı" kuyruk)
    readonly property var egri: [0.25, 0.1, 0.25, 1.0, 1.0, 1.0]
    readonly property var cikis: [0.2, 0.9, 0.3, 1.0, 1.0, 1.0]

    // Simgeye basınca küçülme oranı ve dokunsal titreşim (ms)
    readonly property real basma: 0.92
    readonly property int titresim: 6

    // Lastik bant (UIScrollView): sınırın ötesine çekilen x, boyut ölçeğinde giderek azalan bir kaymaya dönüşür
    function lastik(x, boyut, c) {
        if (x <= 0) return 0
        c = c || 0.55
        return (1 - 1 / (x * c / boyut + 1)) * boyut
    }
}
