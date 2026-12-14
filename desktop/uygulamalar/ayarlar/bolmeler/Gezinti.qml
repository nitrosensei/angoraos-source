import QtQuick
import Angora

// Tablet: ekranın altındaki gezinti biçimi (kabuk EvCubugu.qml). Seçim anında uygulanır.
Kaydirma {
    readonly property var a: Sistem.ayarlar
    readonly property string kip: ["uc", "iki"].indexOf(a.gezinti) >= 0 ? a.gezinti : "hareket"
    // Önizleme kartı: küçük tablet ekranı, altında seçilen gezinti
    component Onizleme: Column {
        id: on
        property string deger
        property string ad
        readonly property bool sec: kip === deger
        spacing: 8
        Rectangle {
            width: 132; height: 88; radius: 12; clip: true
            color: Tema.koyu ? "#1C1C1E" : "#E5E5EA"
            border.width: on.sec ? 3 : 1; border.color: on.sec ? Tema.vurgu : Tema.cizgi
            Grid {                                     // uygulama simgeleri
                x: 16; y: 12; columns: 5; spacing: 8
                Repeater { model: 10; Rectangle { width: 13; height: 13; radius: 4; color: Tema.koyu ? "#48484A" : "#FFFFFF" } }
            }
            Rectangle {                                // hareket: ev çizgisi
                visible: on.deger === "hareket"
                anchors.horizontalCenter: parent.horizontalCenter; y: parent.height - 10
                width: 44; height: 3; radius: 1.5; color: Tema.metin
            }
            Row {                                      // düğmeler
                visible: on.deger !== "hareket"
                anchors.horizontalCenter: parent.horizontalCenter; y: parent.height - 18
                spacing: 18
                layoutDirection: a.gezinti_ters === true ? Qt.RightToLeft : Qt.LeftToRight
                Text { text: "◁"; color: Tema.metin; font.pixelSize: 11 }
                Rectangle { anchors.verticalCenter: parent.verticalCenter; width: on.deger === "iki" ? 22 : 9; height: 9; radius: 4.5
                            color: "transparent"; border.width: 1.5; border.color: Tema.metin }
                Text { visible: on.deger === "uc"; text: "▢"; color: Tema.metin; font.pixelSize: 11 }
            }
            MouseArea { anchors.fill: parent; onClicked: Sistem.ayarla("gezinti", on.deger) }
        }
        Text { anchors.horizontalCenter: parent.horizontalCenter; text: on.ad; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 12
               font.weight: on.sec ? Font.DemiBold : Font.Normal }
    }
    Column {
        width: parent.width; spacing: 18
        Grup {
            altyazi: kip === "hareket" ? "Alttan yukarı kaydırın: ana ekran. Kaydırıp bekleyin: açık uygulamalar. Alt çizgi boyunca sağa ya da sola kaydırın: önceki uygulama."
                   : kip === "uc" ? "Geri bir önceki sayfaya döner, açık klavyeyi ya da paneli kapatır. Ana Ekran ve Son Uygulamalar düğmeleri her zaman altta durur."
                   : "Hapa dokunun: ana ekran. Hapı yukarı kaydırın: açık uygulamalar. Yana kaydırın: önceki uygulama. Geri bir önceki sayfaya döner."
            Item {
                width: parent.width; height: 140
                Row {
                    anchors.centerIn: parent; spacing: 22
                    Onizleme { deger: "hareket"; ad: "Hareketler" }
                    Onizleme { deger: "uc"; ad: "Üç düğme" }
                    Onizleme { deger: "iki"; ad: "İki düğme" }
                }
            }
        }
        Grup {
            visible: kip === "hareket"
            baslik: "Hareketler"
            Satir { baslik: "Uygulamalarda ev çizgisini göster"; aciklama: "Kapalıyken çizgi gizlenir, alttan kaydırma yine çalışır"
                    Anahtar { acik: a.ev_cizgisi !== false; onDegisti: (x) => Sistem.ayarla("ev_cizgisi", x) } }
            Satir { baslik: "Hareket hassasiyeti"; aciklama: "Yüksek: kısa bir kaydırma yeter. Düşük: yanlışlıkla çıkmayı önler"; cizgi: false
                    Secici { width: 150; secenekler: ["Düşük", "Normal", "Yüksek"]
                             currentIndex: Math.max(0, ["dusuk", "normal", "yuksek"].indexOf(a.hareket_hassasiyet || "normal"))
                             onActivated: (i) => Sistem.ayarla("hareket_hassasiyet", ["dusuk", "normal", "yuksek"][i]) } }
        }
        Grup {
            visible: kip !== "hareket"
            baslik: "Düğmeler"
            Satir { baslik: kip === "uc" ? "Düğme sırasını ters çevir" : "Geri düğmesi sağda"
                    aciklama: kip === "uc" ? "Son Uygulamalar solda, Geri sağda" : "Geri düğmesi ev hapının sağında durur"; cizgi: kip === "iki"
                    Anahtar { acik: a.gezinti_ters === true; onDegisti: (x) => Sistem.ayarla("gezinti_ters", x) } }
            Satir { visible: kip === "iki"; baslik: "Kaydırma hassasiyeti"; cizgi: false
                    Secici { width: 150; secenekler: ["Düşük", "Normal", "Yüksek"]
                             currentIndex: Math.max(0, ["dusuk", "normal", "yuksek"].indexOf(a.hareket_hassasiyet || "normal"))
                             onActivated: (i) => Sistem.ayarla("hareket_hassasiyet", ["dusuk", "normal", "yuksek"][i]) } }
        }
    }
}
