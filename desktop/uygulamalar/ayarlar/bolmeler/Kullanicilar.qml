import QtQuick
import Angora

Kaydirma {
    id: k
    property var kullanicilar: []
    Component.onCompleted: Ayar.kullanicilariOku()
    Connections { target: Ayar
        function onKullanicilarHazir(l) { k.kullanicilar = l }
        function onSonuc(t, b, m) {
            if (!b && (t === "kullanici" || t === "kullanicisil")) iletisim.bilgi("İşlem yapılamadı", m)
            if (t === "otomatik") { k.otomatik = Ayar.otomatikGiris(); oto.acik = k.otomatik; if (!b) iletisim.bilgi("Otomatik giriş değiştirilemedi", m) } } }
    property bool otomatik: Ayar.otomatikGiris()
    Column {
        width: parent.width; spacing: 18
        Grup {
            Repeater {
                model: k.kullanicilar
                Satir {
                    required property var modelData
                    required property int index
                    baslik: modelData.tamAd + (modelData.ben ? " (siz)" : "")
                    aciklama: modelData.ad + " · " + (modelData.yonetici ? "Yönetici" : "Standart")
                    cizgi: index < k.kullanicilar.length - 1
                    Dugme { visible: !modelData.ben; yazi: "Sil"; tehlike: true
                            onTiklandi: { var ad = modelData.ad; iletisim.soru("“" + modelData.tamAd + "” silinsin mi?", "Ev klasörü ve tüm dosyaları da silinir.", "Sil",
                                                                            function () { Ayar.kullaniciSil(ad) }, { tehlike: true }) } }
                }
            }
        }
        Grup {
            baslik: "Giriş"
            Satir { simge: Tema.i.kullanici; baslik: "Otomatik giriş"; cizgi: false
                    aciklama: k.otomatik ? "Bilgisayar açılınca parola sorulmadan hesabınıza girilir" : "Açılışta giriş ekranında parolanız sorulur"
                    Anahtar { id: oto; acik: k.otomatik; onDegisti: (a) => Ayar.otomatikGirisAyarla(a) } }
        }
        Grup {
            baslik: "Yeni kullanıcı"
            Satir { baslik: "Ad Soyad"; Alan { id: tam; width: 240; placeholderText: "Adınız ve soyadınız"
                    onTextChanged: hesap.text = text.toLocaleLowerCase("tr").replace(/ı/g, "i").replace(/ğ/g, "g").replace(/ü/g, "u").replace(/ş/g, "s").replace(/ö/g, "o").replace(/ç/g, "c").replace(/[^a-z0-9]/g, "") } }
            Satir { baslik: "Hesap adı"; Alan { id: hesap; width: 240 } }
            Satir { baslik: "Parola"; Alan { id: parola; width: 240; echoMode: TextInput.Password } }
            Satir { baslik: "Yönetici"; aciklama: "Yazılım yükleyebilir ve sistem ayarlarını değiştirebilir"; Anahtar { id: yon } }
            Satir { cizgi: false
                    Dugme { yazi: "Kullanıcı Oluştur"; birincil: true; etkin: tam.text && hesap.text && parola.text.length >= 4
                            onTiklandi: { Ayar.kullaniciEkle(hesap.text, tam.text, parola.text, yon.acik); tam.text = ""; parola.text = "" } } }
        }
    }
}
