import QtQuick
import Angora

Kaydirma {
    readonly property var a: Sistem.ayarlar
    // Dokunmatik yüzey takılı mı (canlı: USB/Bluetooth dokunmatik yüzey takılıp çıkarılınca bölüm gelir-gider)
    readonly property bool dokunmatik: Sistem.durum.dokunmatikVar === true
    Column {
        width: parent.width; spacing: 18
        Grup {
            baslik: "Fare"
            Satir { baslik: "İzleme hızı"
                    Kaydirici { width: 240; deger: ((a.girdi_pointerAcceleration || 0) + 1) / 2; onBirakildi: (d) => Ayar.girdiAyarla("pointerAcceleration", d * 2 - 1) } }
            Satir { baslik: "Doğal kaydırma"; aciklama: "İçerik parmak hareketini izler (macOS)"
                    Anahtar { acik: a.girdi_naturalScroll === true; onDegisti: (x) => Ayar.girdiAyarla("naturalScroll", x) } }
            Satir { baslik: "Birincil düğme"; cizgi: false
                    Sekmeler { secenekler: ["Sol", "Sağ"]; secili: a.girdi_leftHanded === true ? 1 : 0; onSecildi: (i) => Ayar.girdiAyarla("leftHanded", i === 1) } }
        }
        Grup {
            visible: dokunmatik
            baslik: "Dokunmatik yüzey"
            Satir { baslik: "Dokunarak tıkla"
                    Anahtar { acik: a.girdi_tapToClick !== false; onDegisti: (x) => Ayar.girdiAyarla("tapToClick", x) } }
            Satir { baslik: "Yazarken devre dışı bırak"; cizgi: false
                    Anahtar { acik: a.girdi_disableWhileTyping !== false; onDegisti: (x) => Ayar.girdiAyarla("disableWhileTyping", x) } }
        }
    }
}
