import QtQuick
import Angora

Kaydirma {
    Column {
        width: parent.width; spacing: 18
        Grup {
            baslik: "AngoraOS'u tanıyın"
            Repeater {
                model: [["Uygulamalar", "Meta tuşuna basın ya da Dock'taki ızgara simgesine tıklayın."],
                        ["Spotlight", "Meta+Space ile uygulama, ayar, dosya arayın; hesap yapın."],
                        ["Masaüstü", "Dosyaları sürükleyip bırakın; sağ tıkla yeni klasör ve belge oluşturun."],
                        ["Pencereler", "Başlığa çift tıklayınca pencere büyür; kenara sürükleyince ekranı paylaşır."],
                        ["Dock", "Uygulamayı Dock'ta tutmak için sağ tıklayıp “Dock'ta Tut”u seçin. Dosyayı bir uygulamanın simgesine bırakırsanız onunla açılır."],
                        ["Denetim Merkezi", "Menü çubuğunun sağındaki ayar simgesi: Wi‑Fi, Bluetooth, ses, parlaklık, karanlık mod."],
                        ["Mağaza", "Binlerce uygulamayı tek tıkla yükleyin."]]
                Satir { required property var modelData; required property int index; baslik: modelData[0]; aciklama: modelData[1]; cizgi: index < 6 }
            }
        }
    }
}
