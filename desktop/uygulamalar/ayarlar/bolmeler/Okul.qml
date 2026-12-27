import QtQuick
import Angora

// Okul ve Eğitim: MEB sertifikası, etkileşimli tahta (dokunmatik eşleme, ETA sürücüsü), Sınıf kipi (her girişte
// sıfırlanan Öğrenci hesabı) ve hızlı bağlantılar (Angora Kalem, EBA). Arka uç: angora/okul_arka.py ('Okul').
Kaydirma {
    id: k
    Component.onCompleted: OkulArka.yenile()
    Connections { target: OkulArka
        function onDegisti() { sertA.acik = OkulArka.sertifika; sinifA.acik = OkulArka.sinif }
        function onSonuc(ne, ok, m) {
            if (ok) return
            var b = { sertifika: "MEB sertifikası değiştirilemedi", sinif: "Sınıf kipi değiştirilemedi", esle: "Dokunmatik ekran eşlenemedi" }
            iletisim.bilgi(b[ne] || "İşlem tamamlanamadı", m)
        }
    }

    Column {
        width: parent.width; spacing: 18

        // Başlık
        Column {
            width: parent.width; spacing: 6
            Rectangle {
                anchors.horizontalCenter: parent.horizontalCenter
                width: 64; height: 64; radius: 16; color: "#FF9F0A"
                Simge { anchors.centerIn: parent; kod: 0xF0474; boyut: 38; color: "white" }
            }
            Text { anchors.horizontalCenter: parent.horizontalCenter; text: "Okul ve Eğitim"
                   color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 20; font.weight: Font.Bold }
            Text { width: parent.width; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.WordWrap
                   text: "Okul ağı, etkileşimli tahta ve sınıf bilgisayarları için ayarlar."
                   color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 12 }
        }

        Grup {
            baslik: "MEB sertifikası"
            altyazi: "Okul ağları internet trafiğini süzmek için güvenli (HTTPS) bağlantıları kendi sertifikalarıyla açıp yeniden "
                     + "imzalar. Bu sertifika kurulu değilse okulda birçok site “bağlantı güvenli değil” uyarısı verir. Açtığınızda "
                     + "okul ağı, bu bilgisayarın HTTPS trafiğini (parolalar, mesajlar dahil) görebilir: yalnız okul ağında kullanılan "
                     + "bilgisayarlarda açın, kişisel bilgisayarda ve okul dışında kapalı tutun. Sistem, Firefox ve Chromium'a kurulur; "
                     + "kapatınca hepsinden kaldırılır. Diğer hesaplarda değişiklik o hesaba ilk girişte uygulanır."
            Satir { simge: 0xF0124; simgeRenk: "#0A84FF"; baslik: "MEB sertifikasını kur"
                    aciklama: OkulArka.mesgul === "sertifika" ? "Uygulanıyor…" : OkulArka.sertifika ? "Kurulu: okul ağında HTTPS siteleri açılır" : "Kapalı"
                    Anahtar { id: sertA; acik: OkulArka.sertifika; etkin: OkulArka.mesgul === ""
                              onDegisti: (x) => OkulArka.sertifikaAyarla(x) } }
            Satir { simge: Tema.i.kalkan; simgeRenk: Tema.gri; cizgi: false; baslik: "Sertifika"
                    aciklama: "fatihca (MEB) · " + OkulArka.sertifikaBitis + " tarihine kadar geçerli\nSHA-256: " + OkulArka.parmakIzi }
        }

        Grup {
            baslik: "Etkileşimli tahta"
            altyazi: "Dokunmatik ekran birden çok ekranlı bilgisayarlarda tahtanın ekranına eşlenmelidir; yoksa dokunduğunuz yer "
                     + "başka ekranda belirir. FATİH projesi tahtalarının kameralı dokunmatik algılayıcıları ayrı sürücü ister "
                     + "(eta-touchdrv); yalnız bu donanım takılıyken çalışır."
            Satir { simge: 0xF0890; simgeRenk: "#30D158"; baslik: "Tahta"
                    aciklama: OkulArka.tahtalar.length === 0 ? "ETA dokunmatik algılayıcısı bulunamadı (HID dokunmatikli tahtalar sürücüsüz çalışır)"
                              : OkulArka.tahtalar[0].ad + " · USB " + OkulArka.tahtalar[0].kimlik + (OkulArka.surucu ? " · sürücü kurulu" : " · sürücü kurulu değil: eta-touchdrv paketini kurun")
                    cizgi: OkulArka.dokunmatikler.length > 0 }
            Repeater {
                model: OkulArka.dokunmatikler
                Satir {
                    required property var modelData
                    required property int index
                    simge: 0xF0741; simgeRenk: "#5E5CE6"; baslik: modelData.ad
                    aciklama: "Dokunuşlar bu ekrana gider"
                    cizgi: index < OkulArka.dokunmatikler.length - 1
                    Secici {
                        width: 200
                        readonly property var liste: [{ ad: "Kendiliğinden", deger: "" }].concat(OkulArka.ekranlar.map(function (e) { return { ad: e.ad, deger: e.ad } }))
                        secenekler: liste
                        currentIndex: Math.max(0, liste.map(function (e) { return e.deger }).indexOf(modelData.cikis))
                        onActivated: (i) => OkulArka.dokunmatikEsle(modelData.sys, liste[i].deger)
                    }
                }
            }
        }

        Grup {
            baslik: "Sınıf kipi"
            altyazi: "Giriş ekranına parolasız “Öğrenci” hesabı eklenir. Öğrencinin dosyaları ve ayarları bellekte tutulur, oturum "
                     + "kapanınca silinir; her giriş temiz bir masaüstüyle başlar. Öğrenci hesabı yönetici değildir. Bilgisayardaki "
                     + "diğer hesaplara dokunulmaz. Kapatınca Öğrenci hesabı ve verileri silinir."
            Satir { simge: 0xF1A20; simgeRenk: "#FF9F0A"; baslik: "Sınıf kipi"; cizgi: false
                    aciklama: OkulArka.mesgul === "sinif" ? "Uygulanıyor…" : OkulArka.sinif ? "Açık: giriş ekranında “Öğrenci” hesabı var" : "Kapalı"
                    Anahtar { id: sinifA; acik: OkulArka.sinif; etkin: OkulArka.mesgul === ""
                              onDegisti: (x) => OkulArka.sinifAyarla(x) } }
        }

        Grup {
            baslik: "Hızlı bağlantılar"
            Satir { simge: 0xF0F49; simgeRenk: "#FF375F"; baslik: "Angora Kalem"
                    aciklama: "Ekranın üstüne çizin, beyaz/kara tahta açın (Meta+Shift+P)"
                    Dugme { yazi: "Aç"; onTiklandi: OkulArka.kalemAc() } }
            Satir { simge: 0xF059F; simgeRenk: "#0A84FF"; baslik: "EBA"; cizgi: false
                    aciklama: "Eğitim Bilişim Ağı (www.eba.gov.tr) tarayıcıda açılır"
                    Dugme { yazi: "Aç"; onTiklandi: OkulArka.ebaAc() } }
        }
    }
}
