import QtQuick
import Angora

// Yüklü uygulamalar (Windows'taki "Yüklü uygulamalar" gibi): aç, ayrıntılar (Mağaza: sürüm, kaldır), Dock'a ekle
Kaydirma {
    id: k
    property string q: ""
    Column {
        width: parent.width; spacing: 14
        Alan { width: 260; simge: Tema.i.ara; placeholderText: "Uygulama ara"; onTextChanged: k.q = text.toLocaleLowerCase("tr") }
        Grup {
            Repeater {
                model: Sistem.uygulamalar.filter(function (u) { return !k.q || u.ad.toLocaleLowerCase("tr").indexOf(k.q) >= 0 })
                Satir {
                    required property var modelData
                    uygSimge: modelData.simge; baslik: modelData.ad; aciklama: modelData.aciklama || ""
                    Dugme { yazi: "Aç"; onTiklandi: Sistem.baslat(modelData.id) }
                    Dugme { yazi: "Ayrıntılar"; onTiklandi: Sistem.uygulamaAyrintisi(modelData.id) }
                    Dugme { yazi: (Sistem.ayarlar.dock || []).indexOf(modelData.id) >= 0 ? "Dock'tan Çıkar" : "Dock'a Ekle"
                            onTiklandi: { var d = (Sistem.ayarlar.dock || []).slice(), i = d.indexOf(modelData.id); if (i >= 0) d.splice(i, 1); else d.push(modelData.id); Sistem.ayarla("dock", d) } }
                }
            }
        }
        Dugme { yazi: "Mağaza'da Yönet…"; simge: Tema.i.magaza; onTiklandi: Sistem.magazaSayfasi("yuklu") }
    }
}
