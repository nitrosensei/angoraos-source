import QtQuick
import Angora

Kaydirma {
    id: k
    property var ogeler: Ayar.baslangicOgeleri()
    function yenile() { ogeler = Ayar.baslangicOgeleri() }
    Column {
        width: parent.width; spacing: 18
        Grup {
            baslik: "Oturum açınca başlat"
            altyazi: "Çok sayıda başlangıç uygulaması açılışı yavaşlatır."
            Repeater { model: k.ogeler
                Satir { required property var modelData; uygSimge: modelData.simge; baslik: modelData.ad
                        Anahtar { acik: modelData.acik; onDegisti: (x) => Ayar.baslangicAyarla(modelData.yol, x) }
                        SimgeDugme { kod: Tema.i.eksi; onTiklandi: { Ayar.baslangictanKaldir(modelData.yol); k.yenile() } } } }
            Satir { visible: k.ogeler.length === 0; baslik: "Başlangıç öğesi yok"; cizgi: false }
        }
        Row { spacing: 8
            Secici { id: sec; width: 260; secenekler: Sistem.uygulamalar.map(function (u) { return { ad: u.ad, deger: u.id } }) }
            Dugme { yazi: "Ekle"; simge: Tema.i.arti; onTiklandi: { Ayar.baslangicaEkle(sec.currentValue); k.yenile() } } }
    }
}
