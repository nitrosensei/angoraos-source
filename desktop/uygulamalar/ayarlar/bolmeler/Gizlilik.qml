import QtQuick
import Angora

Kaydirma {
    readonly property var a: Sistem.ayarlar
    readonly property var disk: Ayar.kokDisk()      // { bilinen, ad, sifreli } — lsblk: kök diskin atalarında crypt var mı
    property int duvar: Ayar.guvenlikDuvari()        // -1 kurulu değil, 0 kapalı, 1 açık (/etc/ufw/ufw.conf)
    Connections { target: Ayar
        function onSonuc(t, b, m) { if (t !== "duvar") return; duvarA.acik = (duvar = Ayar.guvenlikDuvari()) === 1; if (!b) iletisim.bilgi("Güvenlik duvarı değiştirilemedi", m) } }
    Column {
        width: parent.width; spacing: 18
        Grup {
            baslik: "Gizlilik"
            Satir { visible: Sistem.durum.mikrofonVar === true; simge: Tema.i.mikrofon; simgeRenk: Tema.turuncu; baslik: "Mikrofon"; aciklama: "Kapalıyken mikrofon tüm uygulamalar için susturulur"
                    Anahtar { acik: a.mikrofon !== false; onDegisti: (x) => Sistem.ayarla("mikrofon", x) } }
            Satir { simge: Tema.i.yansit; simgeRenk: "#5E5CE6"; baslik: "Ekran paylaşımı"; aciklama: "Ekranınızı paylaşmak isteyen uygulamalar her seferinde hangi ekranın paylaşılacağını size sorar" }
            Satir { simge: Tema.i.ekranGoruntusu; simgeRenk: "#5E5CE6"; baslik: "Ekran görüntüsü"; aciklama: "Uygulamalar ekran görüntüsü alırken izin sorulmaz"; cizgi: false }
        }
        Grup {
            baslik: "Güvenlik"
            Satir { simge: Tema.i.kilit; baslik: "Disk şifreleme"
                    aciklama: Sistem.durum.canli ? "Kurulumda “Diski şifrele” seçilerek açılır"
                            : !disk.bilinen ? "Durum okunamadı"
                            : disk.sifreli ? "Disk şifreli: açılışta parola sorulur" : "Disk şifreli değil. Şifreleme yalnızca kurulum sırasında açılabilir."
                    Text { visible: !Sistem.durum.canli; text: !disk.bilinen ? "—" : disk.sifreli ? "Açık" : "Kapalı"; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 13 } }
            Satir { visible: duvar >= 0; simge: Tema.i.kalkan; simgeRenk: "#30D158"; baslik: "Güvenlik duvarı"
                    aciklama: duvar === 1 ? "Açık: dışarıdan gelen izinsiz bağlantılar engellenir" : "Kapalı: bu bilgisayara ağdan gelen bağlantılar engellenmiyor"
                    Anahtar { id: duvarA; acik: duvar === 1; onDegisti: (x) => Ayar.guvenlikDuvariAyarla(x) } }
            Satir { simge: Tema.i.kalkan; baslik: "Uygulama kaynakları"; aciklama: "Mağaza (Flathub) ve AngoraOS depoları"; cizgi: false }
        }
        Grup {
            // Konum Servisleri ve Analiz: ikisi de varsayılan kapalı; alt sayfalarda ayrıntı ve uygulama izinleri
            Satir { simge: 0xF0390; simgeRenk: "#0A84FF"; baslik: "Konum Servisleri"; ok: true; onTiklandi: p.git("konum")
                    aciklama: KonumArka.durum.acik ? "Açık: yalnız izin verdiğiniz uygulamalar konumunuzu alabilir" : "Kapalı: hiçbir uygulama konumunuzu alamaz" }
            Satir { simge: 0xF0128; simgeRenk: "#5E5CE6"; baslik: "Analiz ve İyileştirmeler"; ok: true; cizgi: false; onTiklandi: p.git("analiz")
                    aciklama: Tani.durum.acik ? "Çökme ve uyumsuzluk raporları anonim olarak paylaşılıyor" : "Paylaşılmıyor: hiçbir rapor toplanmaz ya da gönderilmez" }
        }
    }
}
