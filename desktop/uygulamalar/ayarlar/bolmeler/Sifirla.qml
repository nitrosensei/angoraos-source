import QtQuick
import Angora

Kaydirma {
    Column {
        width: parent.width; spacing: 18
        Grup {
            baslik: "Sıfırla"
            Satir { baslik: "Görünüm ve Dock ayarlarını sıfırla"; aciklama: "Dosyalarınız etkilenmez"; cizgi: false
                    Dugme { yazi: "Sıfırla…"; onTiklandi: iletisim.soru("Ayarlar sıfırlansın mı?", "Duvar kâğıdı, tema, Dock ve menü çubuğu ilk hâline döner.", "Sıfırla",
                                                                        function () { Ayar.gorunumuSifirla() }, { tehlike: true }) } }
        }
        Grup {
            baslik: "Aktar"
            Satir { baslik: "Ev klasörünü yedekle"; aciklama: "Belgelerinizi harici diske kopyalayın"; cizgi: false
                    Dugme { yazi: "Dosyalar'da Aç"; onTiklandi: Sistem.calistir(["angora-dosyalar", Dosya.ev("")]) } }
        }
    }
}
