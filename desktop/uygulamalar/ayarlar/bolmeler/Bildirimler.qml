import QtQuick
import Angora

Kaydirma {
    readonly property var a: Sistem.ayarlar
    Column {
        width: parent.width; spacing: 18
        Grup {
            baslik: "Odak"
            Satir { simge: Tema.i.ay; simgeRenk: "#5E5CE6"; baslik: "Rahatsız Etme"; aciklama: "Bildirimler sessizce Bildirim Merkezi'ne düşer"; cizgi: false
                    Anahtar { acik: a.rahatsiz_etme === true; onDegisti: (x) => Sistem.ayarla("rahatsiz_etme", x) } }
        }
        // Uygulama simgesi rozeti (Dock ve Launchpad'de kırmızı sayı): uygulama bazında açılıp kapatılır
        Grup {
            id: rozetGrup
            baslik: "Uygulama Rozetleri"
            visible: liste.length > 0
            property var liste: (Sistem.uygulamalar, Sistem.rozetUygulamalari())     // uygulama listesi yüklenince tazelenir
            Repeater {
                model: rozetGrup.liste
                delegate: Satir {
                    required property var modelData
                    required property int index
                    uygSimge: modelData.simge || ""
                    baslik: modelData.ad
                    aciklama: "Okunmamış ve bekleyen öğelerin sayısı simgede görünür"
                    cizgi: index < rozetGrup.liste.length - 1
                    Anahtar {
                        acik: (a.rozet_kapali || []).indexOf(modelData.id) < 0
                        onDegisti: (x) => {
                            var l = (a.rozet_kapali || []).filter(function (k) { return k !== modelData.id })
                            if (!x) l.push(modelData.id)
                            Sistem.ayarla("rozet_kapali", l)
                        }
                    }
                }
            }
        }
    }
}
