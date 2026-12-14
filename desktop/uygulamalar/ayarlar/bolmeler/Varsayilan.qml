import QtQuick
import Angora

Kaydirma {
    id: k
    property var liste: Ayar.varsayilanlar()
    Column {
        width: parent.width; spacing: 18
        Grup {
            baslik: "Dosyaları ve bağlantıları açan uygulamalar"
            Repeater { model: k.liste
                Satir {
                    required property var modelData
                    required property int index
                    baslik: modelData.ad; cizgi: index < k.liste.length - 1
                    uygSimge: { for (var i = 0; i < modelData.adaylar.length; i++) if (modelData.adaylar[i].id === modelData.secili) return modelData.adaylar[i].simge; return "application-x-executable" }
                    Secici { width: 230; secenekler: modelData.adaylar.map(function (u) { return { ad: u.ad, deger: u.id } })
                             currentIndex: modelData.adaylar.map(function (u) { return u.id }).indexOf(modelData.secili)
                             property string tur: modelData.tur
                             onActivated: (i) => { Ayar.varsayilanYap(tur, currentValue); k.liste = Ayar.varsayilanlar() } }
                }
            }
        }
    }
}
