import QtQuick
import QtQuick.Controls.Basic as C
import Angora

// Gizlilik ve Güvenlik → Analiz ve İyileştirmeler (macOS "Analiz ve İyileştirmeler" gibi).
// Varsayılan kapalı. Açıkken çökme, uyumsuzluk ve donanım raporları anonim olarak angora.org.tr'ye gider;
// her rapor gönderilmeden önce burada görülebilir. Arka uç: Tani (tani_arka.py), hizmet: angora-tani (tani.py).
Kaydirma {
    id: s
    readonly property var d: Tani.durum
    readonly property int bekleyen: Tani.raporlar.filter(function (r) { return r.bekliyor }).length
    function zaman(z) {
        if (!z) return ""
        var t = new Date(z)
        return isNaN(t.getTime()) ? "" : t.toLocaleString(Qt.locale("tr_TR"), "d MMMM yyyy HH:mm")
    }
    Connections { target: Tani
        function onDegisti() { anahtar.acik = Tani.durum.acik === true }
        function onSonuc(tur, ok, ileti) {
            if (tur === "kayit") iletisim.bilgi(ok ? "Sorun kaydı hazır" : "Sorun kaydı oluşturulamadı",
                                                ok ? ileti + "\nDosyayı geliştiriciye gönderebilirsiniz." : ileti)
            else if (!ok) iletisim.bilgi(tur === "sil" ? "Veriler silinemedi" : "Ayar değiştirilemedi", ileti)
            else if (ileti) iletisim.bilgi(tur === "sil" ? "İstek tamamlandı" : "Tamam", ileti)
        } }

    Column {
        width: parent.width; spacing: 18

        Grup {
            Satir { simge: 0xF0128; simgeRenk: "#5E5CE6"; baslik: "Analiz ve İyileştirmeleri paylaş"; cizgi: false
                    aciklama: "Çökme ve uyumsuzluk raporlarını anonim olarak AngoraOS geliştiricilerine gönderir"
                    Anahtar { id: anahtar; acik: s.d.acik === true; etkin: !Tani.mesgul; onDegisti: (x) => Tani.ayarla(x) } }
        }
        Text {
            width: parent.width; wrapMode: Text.WordWrap; leftPadding: 4; rightPadding: 4
            color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 12; lineHeight: 1.15
            text: "Bu raporlar, sık çöken uygulamaları ve AngoraOS'ta çalışmayan donanımları bulup düzeltmemize yardım eder. "
                  + "Raporlarda adınız, dosyalarınız ya da bu bilgisayarı tanıtan bir bilgi yoktur. Bilgisayarınız yalnız rastgele "
                  + "üretilmiş, istediğiniz an sıfırlayabileceğiniz bir kimlikle sayılır. Raporlar NitroByte'ın angora.org.tr "
                  + "sunucusunda en çok bir yıl saklanır."
        }

        // Elle sorun kaydı: hiçbir yere gönderilmez, masaüstüne dosya olarak yazılır (paylaşım açık olmasa da çalışır)
        Grup {
            Satir { simge: Tema.i.belge; simgeRenk: "#0A84FF"; baslik: "Sorun kaydı oluştur"; cizgi: false
                    aciklama: "Bir şey düzgün çalışmıyorsa sistem kayıtlarını masaüstüne bir dosya olarak kaydeder. Hiçbir yere gönderilmez; dosyayı geliştiriciye siz iletirsiniz."
                    Dugme { yazi: "Oluştur"; etkin: !Tani.mesgul; onTiklandi: Tani.sorunKaydi() } }
        }

        Grup {
            baslik: "Paylaşılanlar"
            Satir { simge: 0xF00E4; simgeRenk: "#FF453A"; baslik: "Çökme raporları"
                    aciklama: "AngoraOS uygulamaları, masaüstü ve sistem hizmetleri kapanınca: hatanın yeri (yığın izi), sürüm" }
            Satir { simge: Tema.i.uygulama; simgeRenk: "#FF9F0A"; baslik: "Uygulama uyumsuzlukları"
                    aciklama: "Açılamayan ya da çöken bir uygulamanın adı, paketi, sürümü ve kısa hata nedeni" }
            Satir { simge: Tema.i.disk; simgeRenk: "#30D158"; baslik: "Donanım uyumluluğu"
                    aciklama: "Ekran kartı, Wi‑Fi, ses ve Bluetooth yongasının modeli, sürücüsü ve çalışıp çalışmadığı" }
            Satir { simge: Tema.i.bilgi; simgeRenk: "#8E8E93"; baslik: "Sürüm ve dil"; cizgi: false
                    aciklama: "AngoraOS sürümü (Mark) ve sistem dili" }
        }
        Grup {
            baslik: "Asla paylaşılmayanlar"
            Satir { simge: Tema.i.kullanici; simgeRenk: "#8E8E93"; baslik: "Adınız, hesap adınız, bilgisayarınızın adı"
                    aciklama: "Dosya yollarındaki kullanıcı adı çıkarılır; ev klasöründeki dosyaların adı gönderilmez" }
            Satir { simge: Tema.i.belge; simgeRenk: "#8E8E93"; baslik: "Dosyalarınız ve belleğin içeriği"
                    aciklama: "Çekirdek dökümü gönderilmez; yalnız işlev adlarından oluşan yığın izi" }
            Satir { simge: Tema.i.ag; simgeRenk: "#8E8E93"; baslik: "IP adresiniz ve konumunuz"
                    aciklama: "Sunucu IP adresini kaydetmez; e-posta, IP ve donanım (MAC) adresleri metinlerden silinir" }
            Satir { simge: Tema.i.terminal; simgeRenk: "#8E8E93"; baslik: "Komutlar ve ortam bilgileri"; cizgi: false
                    aciklama: "Uygulamaların komut satırı ve ortam değişkenleri gönderilmez" }
        }

        Grup {
            baslik: "Kimlik ve verileriniz"
            altyazi: "Kimliği sıfırlarsanız sonraki raporlar yeni bir bilgisayarmış gibi sayılır. Eski kimlikle gönderilenleri silmek "
                     + "istiyorsanız önce “Sunucudaki verilerimi sil”i kullanın."
            Satir { simge: Tema.i.yenidenBaslat; simgeRenk: "#0A84FF"; baslik: "Anonim kimlik"
                    aciklama: s.d.kimlik ? s.d.kimlik.substring(0, 8) + "…  (rastgele, bu bilgisayarda üretildi)" : "Henüz oluşturulmadı"
                    Dugme { yazi: "Sıfırla"; etkin: !Tani.mesgul && !!s.d.kimlik
                            onTiklandi: iletisim.soru("Anonim kimlik sıfırlansın mı?",
                                                      "Bundan sonraki raporlar yeni, rastgele bir kimlikle gönderilir.", "Sıfırla",
                                                      function () { Tani.kimlikSifirla() }) } }
            Satir { simge: Tema.i.cop; simgeRenk: "#FF453A"; baslik: "Sunucudaki verilerimi sil"; cizgi: false
                    aciklama: "Bu kimlikle gönderilmiş bütün raporlar angora.org.tr'den kalıcı olarak silinir"
                    Dugme { yazi: "Sil…"; etkin: !Tani.mesgul && !!s.d.kimlik
                            onTiklandi: iletisim.soru("Sunucudaki veriler silinsin mi?",
                                                      "Bu bilgisayarın gönderdiği bütün raporlar kalıcı olarak silinecek. Bu işlem geri alınamaz.",
                                                      "Sil", function () { Tani.sunucudanSil() }, { tehlike: true }) } }
        }

        Grup {
            id: raporGrubu
            baslik: "Raporlar"
            altyazi: s.d.acik ? "Yeni bir rapor gönderilmeden önce en az 10 dakika burada bekler. İçeriğini görmek için tıklayın."
                              : "Paylaşım kapalıyken hiçbir rapor toplanmaz ya da gönderilmez."
            // Raporlar yalnız yönetici hesaplarına okunur (dosyalar 0640 + sudo grubuna ACL)
            Satir { visible: s.d.okunamaz === true; simge: Tema.i.kilit; simgeRenk: "#8E8E93"; cizgi: false
                    baslik: "Raporları yalnız yönetici hesapları görebilir"
                    aciklama: "Bu bilgisayardaki raporlar diğer kullanıcılardan gizlidir" }
            Satir { visible: Tani.raporlar.length === 0 && s.d.okunamaz !== true; simge: Tema.i.tik; simgeRenk: "#30D158"; cizgi: false
                    baslik: s.d.acik ? "Henüz rapor yok" : "Gönderilmiş rapor yok"
                    aciklama: s.d.acik ? "Bir uygulama çöktüğünde ya da açılamadığında burada görünür" : "" }
            Repeater {
                model: Tani.raporlar
                delegate: Satir {
                    required property var modelData
                    required property int index
                    simge: modelData.tur === "cokme" ? 0xF00E4 : modelData.tur === "donanim" ? Tema.i.disk : Tema.i.uygulama
                    simgeRenk: modelData.tur === "cokme" ? "#FF453A" : modelData.tur === "donanim" ? "#30D158" : "#FF9F0A"
                    baslik: modelData.baslik
                    aciklama: [modelData.alt, s.zaman(modelData.zaman)].filter(function (x) { return !!x }).join(" · ")
                    ok: true; cizgi: index < Tani.raporlar.length - 1
                    onTiklandi: { ayrinti.r = modelData; ayrinti.open() }
                    Text { text: modelData.bekliyor ? "Gönderilecek" : "Gönderildi"; color: modelData.bekliyor ? Tema.turuncu : Tema.metin3
                           font.family: Tema.yazi; font.pixelSize: 12; anchors.verticalCenter: parent.verticalCenter }
                }
            }
        }
        Row {
            spacing: 10; visible: Tani.raporlar.some(function (r) { return !r.bekliyor })
            Dugme { yazi: "Gönderilen raporların listesini temizle"; etkin: !Tani.mesgul; onTiklandi: Tani.gonderilenleriSil() }
        }
    }

    // Raporun tam içeriği: sunucuya giden JSON (her gönderimde başa eklenen ortak bilgilerle)
    C.Popup {
        id: ayrinti
        property var r: null
        parent: C.Overlay.overlay
        modal: true; focus: true
        width: Math.min(620, parent ? parent.width - 60 : 620); height: Math.min(520, parent ? parent.height - 80 : 520)
        x: parent ? (parent.width - width) / 2 : 0; y: 40; padding: 18
        C.Overlay.modal: Rectangle { color: "#40000000" }
        background: Rectangle { radius: 12; color: Tema.koyu ? "#2C2C2E" : "#FFFFFF"; border.color: Tema.cizgi }
        readonly property var ortak: ayrinti.visible ? Tani.gonderimOrnegi() : ({})
        Column {
            anchors.fill: parent; spacing: 10
            Text { text: ayrinti.r ? ayrinti.r.baslik : ""; width: parent.width; wrapMode: Text.WordWrap
                   color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 15; font.weight: Font.DemiBold }
            Text { width: parent.width; wrapMode: Text.WordWrap; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 12
                   text: (ayrinti.r && ayrinti.r.bekliyor ? "Bu rapor henüz gönderilmedi. " : "Bu rapor gönderildi. ")
                         + "Sunucuya tam olarak aşağıdaki bilgiler gider; yanına yalnız anonim kimlik ("
                         + (ayrinti.ortak.kimlik ? ayrinti.ortak.kimlik.substring(0, 8) + "…" : "—") + "), sürüm ("
                         + (ayrinti.ortak.mark || "—") + ") ve dil (" + (ayrinti.ortak.dil || "—") + ") eklenir." }
            Rectangle {
                width: parent.width; height: parent.height - y - 46; radius: 8
                color: Tema.koyu ? "#1C1C1E" : "#F5F5F7"; border.color: Tema.cizgi; clip: true
                Flickable {
                    id: akis; anchors.fill: parent; anchors.margins: 10
                    contentWidth: icerik.implicitWidth; contentHeight: icerik.implicitHeight
                    boundsBehavior: Flickable.StopAtBounds
                    C.ScrollBar.vertical: C.ScrollBar { }
                    TextEdit { id: icerik; readOnly: true; selectByMouse: true; text: ayrinti.r ? ayrinti.r.icerik : ""
                               color: Tema.metin; font.family: "JetBrains Mono"; font.pixelSize: 12 }
                }
            }
            Item { width: parent.width; height: 34
                Dugme { anchors.right: parent.right; birincil: true; yazi: "Kapat"; onTiklandi: ayrinti.close() } }
        }
    }
}
