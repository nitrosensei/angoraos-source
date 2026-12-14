import QtQuick
import Angora

Kaydirma {
    readonly property var a: Sistem.ayarlar
    Column {
        width: parent.width; spacing: 18
        Grup {
            baslik: "Dock"
            Satir { baslik: "Boyut"
                    Kaydirici { width: 240; deger: ((a.dock_boyut || 54) - 32) / 48; onBirakildi: (d) => Sistem.ayarla("dock_boyut", Math.round(32 + d * 48)) } }
            Satir { baslik: "Büyütme"
                    Anahtar { acik: a.buyutme !== false; onDegisti: (x) => Sistem.ayarla("buyutme", x) }
                    Kaydirici { width: 160; deger: ((a.buyutme_orani || 1.6) - 1.2) / 1.0; onBirakildi: (d) => Sistem.ayarla("buyutme_orani", Math.round((1.2 + d) * 10) / 10) } }
            Satir { visible: Qt.application.screens.length > 1; baslik: "Dock'u göster"
                    Secici { width: 200; secenekler: ["Yalnız ana ekranda", "Tüm ekranlarda"]; currentIndex: a.dock_ekran === "tum" ? 1 : 0
                             onActivated: (i) => Sistem.ayarla("dock_ekran", i === 1 ? "tum" : "ana") } }
            Satir { baslik: "Dock'u otomatik gizle ve göster"; aciklama: "Kapalıyken uygulamalar Dock'un üstüne taşmaz"
                    Anahtar { acik: a.dock_gizle === true; onDegisti: (x) => Sistem.ayarla("dock_gizle", x) } }
            Satir { baslik: "Uygulamaları açarken zıplat"
                    Anahtar { acik: a.zipla !== false; onDegisti: (x) => Sistem.ayarla("zipla", x) } }
            Satir { baslik: "Açık uygulamaların göstergelerini göster"
                    Anahtar { acik: a.gosterge !== false; onDegisti: (x) => Sistem.ayarla("gosterge", x) } }
            Satir { baslik: "Son kullanılan uygulamaları Dock'ta göster"; aciklama: "Kapattığınız son üç uygulama ayrı bir bölümde durur"; cizgi: false
                    Anahtar { acik: a.dock_son === true; onDegisti: (x) => Sistem.ayarla("dock_son", x) } }
        }
        Grup {
            baslik: "Pencereler"
            Satir { baslik: "Küçültme efekti"
                    Secici { width: 160; secenekler: ["Cin", "Ölçek"]; currentIndex: a.kucultme_efekti || 0; onActivated: (i) => Sistem.ayarla("kucultme_efekti", i) } }
            Satir { baslik: "Pencereleri uygulama simgesine küçült"; aciklama: "Kapalıyken küçültülen pencereler Dock'un sağında görünür"; cizgi: false
                    Anahtar { acik: a.kucult_simgeye === true; onDegisti: (x) => Sistem.ayarla("kucult_simgeye", x) } }
        }
        Grup {
            baslik: "Menü Çubuğu"
            Satir { baslik: "Saniyeleri göster"
                    Anahtar { acik: a.saat_saniye === true; onDegisti: (x) => Sistem.ayarla("saat_saniye", x) } }
            Satir { baslik: "Pil yüzdesini göster"; cizgi: false
                    Anahtar { acik: a.pil_yuzde !== false; onDegisti: (x) => Sistem.ayarla("pil_yuzde", x) } }
        }
        Grup {
            baslik: "Masaüstü"
            Satir { baslik: "Uygulama öndeyken widget'ları soluklaştır"; aciklama: "Masaüstüne tıklayınca widget'lar yeniden renklenir"
                    Anahtar { acik: a.widget_soluk !== false; onDegisti: (x) => Sistem.ayarla("widget_soluk", x) } }
            Satir { baslik: "Masaüstünde dosyaları göster"
                    Anahtar { acik: a.masaustu_dosyalar !== false; onDegisti: (x) => Sistem.ayarla("masaustu_dosyalar", x) } }
            Satir { baslik: "Simgeleri sırala"; cizgi: false
                    Secici { width: 180; secenekler: [{ ad: "Ada göre", deger: "ad" }, { ad: "Tarihe göre", deger: "tarih" }, { ad: "Türe göre", deger: "tur" }, { ad: "Boyuta göre", deger: "boyut" }]
                             currentIndex: ["ad", "tarih", "tur", "boyut"].indexOf(a.masaustu_sirala || "ad"); onActivated: (i) => Sistem.ayarla("masaustu_sirala", ["ad", "tarih", "tur", "boyut"][i]) } }
        }
    }
}
