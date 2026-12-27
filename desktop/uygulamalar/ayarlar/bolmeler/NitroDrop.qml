import QtQuick
import Angora

// Ayarlar → NitroDrop: angora-drop hizmetinin gerçek durumu (Ayar.drop). Ayar anahtarları ayarlar.json'a yazılır,
// hizmet dosyayı izleyip hemen uygular; aygıt listesi, eşleştirme ve aktarımlar hizmetten gelir.
Kaydirma {
    id: k
    readonly property var a: Sistem.ayarlar
    readonly property var d: Ayar.drop
    readonly property var dr: d ? d.durum : ({})
    readonly property bool hazir: !!d && d.hazir
    readonly property var t: d ? d.telefon : ({})     // telefon bağlantısı (org.angoraos.NitroDrop.Telefon1)
    readonly property var tOzellik: ({ bildirim: "bildirimler", muzik: "müzik denetimi", mesaj: "mesajlar", kisi: "kişiler", arama: "aramalar" })
    function ozellikYazi() {
        var l = (k.t.ozellikler || []).map(function (o) { return k.tOzellik[o] || o })
        var s = l.length ? "Çalışıyor: " + l.join(", ") + "." : ""
        if (k.t.arama_ses === "bilgisayarda") s += " Arama sesi bu bilgisayarın hoparlör ve mikrofonundan."
        else if (k.t.arama_ses === "telefonda") s += " Aramalar buradan yanıtlanır; ses telefonda kalır."
        return s.trim()
    }
    property var kod: null           // {kimlik, ad, kod, baslatan}: süren eşleştirme
    property string eslesen: ""      // Eşleştir'e basılan aygıt (kod gelene kadar)
    property double simdi: Date.now()
    Timer { interval: 15000; running: k.dr.herkes_bitis > 0; repeat: true; onTriggered: k.simdi = Date.now() }

    Connections { target: k.d
        function onEslesmeKodu(kimlik, ad, kod, baslatan) { k.kod = { kimlik: kimlik, ad: ad, kod: kod, baslatan: baslatan }; k.eslesen = "" }
        function onEslesmeBitti(kimlik, ok, ileti) {
            k.kod = null; k.eslesen = ""
            if (!ok) iletisim.bilgi("Eşleştirilemedi", ileti) }
        function onSonuc(islem, ok, ileti) {
            if (ok) {
                if (ileti && ["telefonEslestir", "bildirimleriBagla", "kisileriEsitle"].indexOf(islem) >= 0) iletisim.bilgi("Telefon", ileti)
                return }
            if (islem === "eslestir") k.eslesen = ""
            iletisim.bilgi("NitroDrop", ileti) } }

    function kalan() {
        var s = Math.max(0, Math.round((k.dr.herkes_bitis * 1000 - k.simdi) / 60000))
        return s <= 1 ? "1 dakikadan az kaldı" : s + " dakika kaldı"
    }
    function boyut(b) {
        if (b < 1000) return b + " bayt"
        var l = ["KB", "MB", "GB"], i = -1
        do { b /= 1000; i++ } while (b >= 1000 && i < 2)
        return b.toFixed(1).replace(".", ",") + " " + l[i]
    }

    Column {
        width: parent.width; spacing: 18
        Rectangle {
            width: parent.width; height: 150; radius: 14
            gradient: Gradient { GradientStop { position: 0; color: "#5E5CE6" } GradientStop { position: 1; color: "#0A84FF" } }
            Row {
                anchors.centerIn: parent; spacing: 18
                Image { source: Tema.simgeAdresi("angora-nitrodrop"); width: 72; height: 72; sourceSize.width: 144; sourceSize.height: 144 }
                Column { anchors.verticalCenter: parent.verticalCenter; spacing: 4
                    Text { text: "NitroDrop"; color: "white"; font.family: Tema.yazi; font.pixelSize: 24; font.weight: Font.Bold }
                    Text { text: "Yakındaki AngoraOS, Windows ve Apple aygıtlarıyla dosya ve bağlantı paylaşın."; color: "#E0FFFFFF"
                           font.family: Tema.yazi; font.pixelSize: 13; width: 380; wrapMode: Text.WordWrap } }
            }
        }

        Grup {
            visible: !k.hazir
            Satir { simge: Tema.i.yansit; baslik: "NitroDrop hizmeti çalışmıyor"; cizgi: false
                    aciklama: "Aygıtlar görünmüyor ve dosya alınamıyor."
                    Dugme { yazi: "Başlat"; birincil: true; etkin: !!k.d; onTiklandi: k.d.baslat() } }
        }

        Grup {
            Satir { baslik: "NitroDrop"
                    aciklama: k.a.nitrodrop === false ? "Kapalı: bu bilgisayar görünmüyor ve dosya almıyor"
                            : k.hazir ? "“" + k.dr.ad + "” olarak görünüyor" : ""
                    Anahtar { acik: k.a.nitrodrop !== false; onDegisti: (x) => Sistem.ayarla("nitrodrop", x) } }
            Satir { baslik: "Görünen ad"
                    aciklama: "Öteki aygıtlarda bu bilgisayar bu adla görünür."
                    Alan { id: adAlani; width: 210; enabled: k.hazir; placeholderText: k.dr.ad || ""
                           text: k.a.nitrodrop_ad || ""
                           onEditingFinished: if (text.trim() !== (k.a.nitrodrop_ad || "")) Sistem.ayarla("nitrodrop_ad", text.trim()) } }
            Satir { baslik: "Kimler gönderebilir"
                    aciklama: k.dr.gorunurluk === "herkes10" && k.dr.herkes_bitis > 0 ? "Herkes · " + k.kalan() + ", sonra yalnız eşleşmiş aygıtlar"
                            : (k.a.nitrodrop_kim === 0 ? "Yalnız aşağıda eşleştirdiğiniz aygıtlar" : "")
                    Secici { width: 210; enabled: k.a.nitrodrop !== false
                             secenekler: ["Yalnız Eşleşmiş Aygıtlar", "Herkes (10 dakika)", "Herkes"]
                             currentIndex: k.a.nitrodrop_kim === undefined ? 2 : k.a.nitrodrop_kim
                             onActivated: (i) => Sistem.ayarla("nitrodrop_kim", i) } }
            Satir { baslik: "Gelen dosyalar"; cizgi: false
                    aciklama: k.hazir ? k.dr.alici_klasor || "" : ""
                    Dugme { yazi: "Göster"; visible: k.hazir; onTiklandi: Qt.openUrlExternally("file://" + k.dr.alici_klasor) } }
        }

        // Süren ve son aktarımlar (gelen istekler bildirimden de yanıtlanabilir)
        Grup {
            visible: k.hazir && k.d.aktarimlar.length > 0
            baslik: "Aktarımlar"
            Repeater {
                model: k.hazir ? k.d.aktarimlar.slice(0, 6) : []
                Satir { required property var modelData
                    readonly property var t: modelData
                    simge: t.yon === "gelen" ? Tema.i.indir : Tema.i.paylas
                    baslik: (t.yon === "gelen" ? t.cihaz + " → bu bilgisayar" : "Bu bilgisayar → " + t.cihaz)
                    aciklama: (t.ogeler.length === 1 ? t.ogeler[0] : t.ogeler.length + " öge") + " · " + (
                        t.durum === "onay" ? (t.yon === "gelen" ? "Yanıtınızı bekliyor" : "Karşı tarafın onayı bekleniyor")
                      : t.durum === "suruyor" ? (t.toplam > 0 ? Math.floor(100 * t.biten / t.toplam) + "% · " + k.boyut(t.biten) + " / " + k.boyut(t.toplam) : "Gönderiliyor")
                      : t.durum === "bitti" ? (t.toplam > 0 ? k.boyut(t.toplam) + " · tamamlandı" : "Tamamlandı")
                      : t.ileti || (t.durum === "reddedildi" ? "Reddedildi" : t.durum === "durduruldu" ? "Durduruldu" : "Olmadı"))
                    Dugme { yazi: "Reddet"; visible: t.durum === "onay" && t.yon === "gelen"; onTiklandi: k.d.yanitla(t.kimlik, false) }
                    Dugme { yazi: "Kabul Et"; birincil: true; visible: t.durum === "onay" && t.yon === "gelen"; onTiklandi: k.d.yanitla(t.kimlik, true) }
                    Dugme { yazi: "Durdur"; visible: t.durum === "suruyor" || (t.durum === "onay" && t.yon === "giden"); onTiklandi: k.d.iptal(t.kimlik) }
                    Dugme { yazi: "Göster"; visible: t.durum === "bitti" && t.yon === "gelen" && t.yollar.length > 0
                            onTiklandi: Qt.openUrlExternally("file://" + t.yollar[0].substring(0, t.yollar[0].lastIndexOf("/"))) } }
            }
        }

        Grup {
            visible: k.hazir
            baslik: "Yakındaki Aygıtlar"
            altyazi: "Dosya göndermek için Dosyalar'da bir öğeye sağ tıklayıp Paylaş → NitroDrop'u seçin."
            Repeater {
                model: k.hazir ? k.d.cihazlar : []
                Satir { required property var modelData
                    simge: modelData.logo || 0; simgeRenk: modelData.renk || Tema.gri; uygSimge: modelData.logo ? "" : (modelData.logoYol || "")
                    baslik: modelData.ad
                    aciklama: (modelData.model || modelData.turAdi) + (modelData.baglanti === "apple" ? " · Wi-Fi ile doğrudan" : "")
                              + (modelData.eslesmis ? " · Eşleşmiş" : "")
                    Dugme { yazi: "Panoyu Gönder"; visible: k.dr.pano_var === true; onTiklandi: k.d.panoGonder(modelData.kimlik) } }
            }
            Satir { visible: k.hazir && k.d.cihazlar.length === 0; cizgi: false
                    baslik: "Yakınlarda aygıt bulunamadı"
                    aciklama: "Öteki aygıtta NitroDrop ya da AirDrop açık olmalı ve aynı ağda bulunmalı." }
        }

        Grup {
            visible: k.hazir && k.d.senkronCihazlari.length > 0
            baslik: "Eşleştirme"
            altyazi: "Eşleşmiş aygıtlar “Yalnız Eşleşmiş Aygıtlar” seçiliyken de gönderebilir; Müzik eşitlemesi de bu eşleşmeyi kullanır."
            Repeater {
                model: k.hazir ? k.d.senkronCihazlari : []
                Satir { required property var modelData
                    simge: modelData.logo || 0; simgeRenk: modelData.renk || Tema.gri; uygSimge: modelData.logo ? "" : (modelData.logoYol || "")
                    baslik: modelData.ad
                    aciklama: modelData.eslesmis ? (modelData.cevrimici ? "Eşleşmiş · yakınlarda" : "Eşleşmiş · şu an görünmüyor")
                                                 : (modelData.model || modelData.turAdi)
                    Dugme { visible: !modelData.eslesmis; etkin: modelData.cevrimici && k.eslesen === "" && !k.kod
                            yazi: k.eslesen === modelData.kimlik ? "Bekleniyor…" : "Eşleştir"
                            onTiklandi: { k.eslesen = modelData.kimlik; k.d.eslestir(modelData.kimlik) } }
                    Dugme { visible: modelData.eslesmis; yazi: "Eşleşmeyi Kaldır"; tehlike: true
                            onTiklandi: iletisim.soru("“" + modelData.ad + "” ile eşleşme kaldırılsın mı?",
                                                      "Bu aygıt artık “Yalnız Eşleşmiş Aygıtlar” kipinde gönderemez.", "Kaldır",
                                                      function () { k.d.eslesmeyiKaldir(modelData.kimlik) }) } }
            }
            // Süren eşleştirme: iki aygıtta aynı 6 haneli kod görünür, ikisinde de onaylanır
            Rectangle {
                visible: !!k.kod
                width: parent.width; height: kodSutun.height + 28; color: "transparent"
                Column { id: kodSutun; anchors.centerIn: parent; spacing: 10; width: parent.width - 32
                    Text { width: parent.width; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.WordWrap
                           text: k.kod ? "“" + k.kod.ad + "” ile eşleştirme" : ""; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 15; font.weight: Font.DemiBold }
                    Text { width: parent.width; horizontalAlignment: Text.AlignHCenter
                           text: k.kod ? k.kod.kod.substring(0, 3) + " " + k.kod.kod.substring(3) : ""
                           color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 34; font.weight: Font.Bold; font.letterSpacing: 4 }
                    Text { width: parent.width; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.WordWrap
                           text: "Öteki aygıtta da aynı kod görünüyorsa onaylayın."; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 12 }
                    Row { anchors.horizontalCenter: parent.horizontalCenter; spacing: 10
                        Dugme { yazi: "Reddet"; onTiklandi: { k.d.eslesmeYanitla(k.kod.kimlik, false); k.kod = null } }
                        Dugme { yazi: "Onayla"; birincil: true; onTiklandi: k.d.eslesmeYanitla(k.kod.kimlik, true) } }
                }
            }
        }

        Grup {
            visible: k.hazir
            baslik: "iPhone, iPad ve Mac"
            altyazi: k.dr.kart_uygun === false
                     ? "Bu bilgisayarın Wi-Fi kartı iPhone'larla doğrudan bağlantı kuramıyor. NitroDrop aynı ağdaki aygıtlarla (Windows'taki NitroDrop, AngoraOS) paylaşmaya devam eder."
                     : k.dr.apple_istege_bagli === true && k.a.nitrodrop_apple === true && k.dr.apple_ileti ? ""
                     : k.dr.apple_istege_bagli === true
                       ? "Wi-Fi internetiniz kesilmesin diye bağlantı yalnız gerektiğinde açılır (“Herkes (10 dakika)” seçiliyken ya da Paylaş menüsünde iPhone ararken); o sırada Wi-Fi internet kısa süre kesilir, sonra kendiliğinden döner."
                       : "Açıkken Wi-Fi kartı bu bağlantıya ayrılır, Wi-Fi ile internet kesilir (kablolu bağlantı sürer). Kapatınca kart eski hâline döner."
            Satir { simge: 0xF0035; simgeRenk: Tema.gri; baslik: "Apple aygıtlarıyla doğrudan paylaşım"; cizgi: false
                    aciklama: k.a.nitrodrop_apple === true && k.dr.apple_ileti ? k.dr.apple_ileti : k.dr.kart_ileti || ""
                    Anahtar { etkin: k.dr.kart_uygun === true || k.a.nitrodrop_apple === true; acik: k.a.nitrodrop_apple === true
                              onDegisti: (x) => Sistem.ayarla("nitrodrop_apple", x) } }
        }

        // Telefon: iPhone (ya da Android) Bluetooth ile — bildirimler, mesajlar, aramalar, kişiler, çalan müzik
        Grup {
            visible: k.hazir
            baslik: "Telefon"
            altyazi: "Telefonunuzun bildirimleri, mesajları, aramaları ve kişileri bu bilgisayarda. Telefon Bluetooth ile bağlanır; aynı ağda olması gerekmez."
            Satir { simge: 0xF011C; simgeRenk: Tema.gri
                    baslik: k.t.ad || (k.t.durum === "eslesmemis" ? "Telefon bağlı değil" : "Telefon")
                    aciklama: (k.t.ileti || "") + (k.t.durum === "bagli" && k.ozellikYazi() ? "\n" + k.ozellikYazi() : "")
                    Dugme { yazi: "Bildirimleri Bağla"; visible: k.t.durum === "bildirim_baglantisi_yok"
                            onTiklandi: { iletisim.bilgi("Bildirimleri bağla", "Telefonda Ayarlar → Bluetooth'u açın; listede bu bilgisayar görününce ona dokunun ve eşleştirmeyi onaylayın. (1,5 dakika beklenir.)"); k.d.bildirimleriBagla() } }
                    Dugme { yazi: "Kişileri Al"; visible: k.t.durum === "bagli"; onTiklandi: k.d.kisileriEsitle() }
                    Dugme { yazi: "Bırak"; visible: !!k.t.adres
                            onTiklandi: iletisim.soru("“" + (k.t.ad || "Telefon") + "” bırakılsın mı?", "Bildirimler, mesajlar ve aramalar bu bilgisayara gelmez. Bluetooth eşleşmesi kalır; istediğinizde yeniden seçebilirsiniz.", "Bırak",
                                                      function () { k.d.telefonuBirak() }) } }
            Repeater {
                model: k.hazir ? k.d.telefonlar.filter(function (p) { return !p.secili }) : []
                Satir { required property var modelData
                    simge: 0xF011C; simgeRenk: Tema.gri; baslik: modelData.ad
                    aciklama: "Eşleşmiş" + (modelData.bagli ? " · yakında" : "")
                    Dugme { yazi: "Bu Telefonu Kullan"; onTiklandi: k.d.telefonSec(modelData.adres) } }
            }
            Repeater {
                model: k.hazir ? k.d.bulunanTelefonlar.filter(function (p) { return !p.eslesmis }) : []
                Satir { required property var modelData
                    simge: 0xF011C; simgeRenk: Tema.vurgu; baslik: modelData.ad
                    aciklama: "Yakında bulundu"
                    Dugme { yazi: "Eşleştir"; birincil: true; onTiklandi: k.d.telefonEslestir(modelData.adres) } }
            }
            Satir { cizgi: false; baslik: "Telefon ekle"
                    aciklama: k.d && k.d.telefonAraniyor ? "Aranıyor… Telefonda Ayarlar → Bluetooth ekranı açık kalsın."
                              : "Telefonda Ayarlar → Bluetooth ekranını açın, sonra Ara'ya basın."
                    Dugme { yazi: k.d && k.d.telefonAraniyor ? "Aranıyor…" : "Ara"; etkin: !!k.d && !k.d.telefonAraniyor && k.t.durum !== "bluetooth_kapali"
                            onTiklandi: k.d.telefonAra() } }
        }

        Grup {
            visible: k.hazir
            baslik: "Pano"
            Satir { baslik: "Gelen metni ve görüntüyü panoya kopyala"; cizgi: false
                    aciklama: k.dr.pano_var === false ? "Pano aracı (wl-clipboard) kurulu değil"
                            : "Tek bir metin, bağlantı ya da görüntü geldiğinde panoya da konur; yapıştırmanız yeter."
                    Anahtar { etkin: k.dr.pano_var === true; acik: k.a.ortak_pano === true; onDegisti: (x) => Sistem.ayarla("ortak_pano", x) } }
        }

        Text { width: parent.width; wrapMode: Text.WordWrap; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 12
               text: "Bluetooth ile bağlanan kulaklık, fare ve telefonların pil düzeyleri Bildirim Merkezi'ne eklenebilen Piller bileşeninde görünür." }
    }
}
