import QtQuick
import Angora

Kaydirma {
    id: k
    property var veri: ({})
    readonly property var disk: Ayar.kokDisk()      // { bilinen, ad (model/etiket), sifreli }
    Component.onCompleted: Ayar.depolamaHesapla()
    Connections { target: Ayar; function onDepolamaHazir(d) { k.veri = d } }
    Column {
        width: parent.width; spacing: 18
        Grup {
            Item { width: parent.width; height: 110
                Column { x: 16; y: 14; width: parent.width - 32; spacing: 10
                    Item { width: parent.width; height: 20
                        Text { text: k.disk.ad || "Dahili disk"; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 14; font.weight: Font.Bold }
                        Text { anchors.right: parent.right; text: k.veri.toplam ? Tema.boyutYazi(k.veri.bos) + " boş / " + Tema.boyutYazi(k.veri.toplam) : "Hesaplanıyor…"
                               color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 12 } }
                    Rectangle { width: parent.width; height: 22; radius: 6; color: Tema.yuzey2; clip: true
                        Row { height: parent.height
                            Repeater { model: k.veri.bolumler || []
                                Rectangle { required property var modelData; height: parent.height; color: modelData.renk
                                            width: k.veri.toplam ? parent.parent.width * modelData.boyut / k.veri.toplam : 0 } } } }
                    Flow { width: parent.width; spacing: 14
                        Repeater { model: k.veri.bolumler || []
                            Row { required property var modelData; spacing: 5
                                Rectangle { width: 9; height: 9; radius: 5; color: modelData.renk; anchors.verticalCenter: parent.verticalCenter }
                                Text { text: modelData.ad; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 11 } } } }
                } }
        }
        Grup {
            baslik: "Öneriler"
            Satir { simge: Tema.i.cop; simgeRenk: Tema.gri; baslik: "Çöp Sepetini Boşalt"; aciklama: k.veri.cop ? Tema.boyutYazi(k.veri.cop) + " yer açılır" : "Çöp Sepeti boş"
                    Dugme { yazi: "Boşalt"; etkin: k.veri.cop > 0; onTiklandi: { Dosya.copuBosalt(); Qt.callLater(Ayar.depolamaHesapla) } } }
            Repeater { model: (k.veri.bolumler || []).filter(function (b) { return b.boyut > 0 && ["Belgeler", "İndirilenler", "Resimler", "Müzik", "Videolar", "Masaüstü"].indexOf(b.ad) >= 0 })
                Satir { required property var modelData; baslik: modelData.ad; aciklama: Tema.boyutYazi(modelData.boyut); ok: true
                        onTiklandi: Sistem.calistir(["angora-dosyalar", Dosya.ev(modelData.ad)]) } }
        }
    }
}
