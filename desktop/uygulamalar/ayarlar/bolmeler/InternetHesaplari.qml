import QtQuick
import Angora
import AngoraHesap

// İnternet Hesapları: Google, Microsoft, Dropbox, iCloud, Nextcloud, NAS… hesapları bir kez eklenir;
// Dosyalar (bulutu klasör olarak açma) ve Yedekleme aynı hesapları kullanır. Arka uç: Hesaplar (hesaplar_arka.py).
Kaydirma {
    id: k
    property string secili: ""                   // ayrıntısı gösterilen hesap
    property var baglaniyor: ({})
    readonly property var hesap: { var l = Hesaplar.hesaplar; for (var i = 0; i < l.length; i++) if (l[i].ad === secili) return l[i]; return null }
    readonly property var hizlilar: Hesaplar.saglayicilar.filter(function (s) { return s.grup === "Popüler" })

    function boyut(b) { return Tema.boyutYazi(Math.max(0, b || 0)) }
    function altYazi(h) { return h.eposta || h.tipAd }
    function kotaYazi(q) {
        if (!q) return ""
        return q.durum === "var" ? boyut(q.kullanilan) + " / " + boyut(q.toplam) + " kullanılıyor"
             : q.durum === "sinirsiz" ? boyut(q.kullanilan) + " kullanılıyor"
             : q.durum === "yok" ? "" : q.durum === "hata" ? "Bağlanılamadı" : "Alan bilgisi alınıyor…"
    }
    function ozellik(h, ad, acik) {
        if (ad === "dosyalar") { var b = Object.assign({}, baglaniyor); b[h.ad] = true; baglaniyor = b }
        Hesaplar.ozellikAyarla(h.ad, ad, acik)
    }
    onHesapChanged: if (secili && !hesap) secili = ""

    Connections {
        target: Hesaplar
        function onIslemBitti(tur, basari, ileti) {
            if (tur === "bagla" || tur === "baglantiyiKes") k.baglaniyor = ({})
            if (tur === "bagla" && !basari) iletisim.bilgi("Bulut klasörü açılamadı", ileti)
            if (tur === "hesapSil") { if (basari) k.secili = ""; else iletisim.bilgi("Hesap kaldırılamadı", ileti) }
        }
    }
    HesapEkleme { id: ekleme; onEklendi: (ad) => { k.secili = ad } }

    // ── Liste ─────────────────────────────────────────────────
    Column {
        visible: !k.hesap
        width: parent.width; spacing: 18

        Rectangle {
            visible: !Hesaplar.rcloneVar
            width: parent.width; height: rk.height + 24; radius: 10; color: Tema.saydam(Tema.turuncu, 0.14); border.color: Tema.saydam(Tema.turuncu, 0.4)
            Column { id: rk; x: 14; y: 12; width: parent.width - 28; spacing: 8
                Text { width: parent.width; wrapMode: Text.WordWrap; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 13
                       text: "İnternet hesapları için rclone gerekli. Terminalde “sudo apt install rclone fuse3” komutuyla kurabilirsiniz." }
                Row { spacing: 8
                    Dugme { yazi: "Komutu Kopyala"; simge: Tema.i.kopyala; onTiklandi: Sistem.panoyaYaz("sudo apt install rclone fuse3") }
                    Dugme { yazi: "Yeniden Dene"; onTiklandi: Hesaplar.yenile() } } }
        }
        Rectangle {
            visible: Hesaplar.konfigSifreli
            width: parent.width; height: sk.height + 20; radius: 10; color: Tema.saydam(Tema.turuncu, 0.14); border.color: Tema.saydam(Tema.turuncu, 0.4)
            Text { id: sk; x: 14; y: 10; width: parent.width - 28; wrapMode: Text.WordWrap; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 12
                   text: "rclone yapılandırma dosyanız parolayla şifrelenmiş. Hesaplarınız listelenebilir ama buradan yeni hesap eklenemez." }
        }

        Grup {
            visible: Hesaplar.hesaplar.length > 0
            baslik: "Hesaplar"
            Repeater {
                model: Hesaplar.hesaplar
                Item {
                    id: hs
                    required property var modelData
                    required property int index
                    width: parent.width; height: 52
                    Rectangle { anchors.fill: parent; anchors.margins: 1; radius: 9; color: hm.containsMouse ? Tema.uzerinde : "transparent" }
                    HizmetSimgesi { id: hi; logo: hs.modelData.logo; x: 12; anchors.verticalCenter: parent.verticalCenter; renk: hs.modelData.renk; kod: hs.modelData.simge; harf: hs.modelData.harf; boyut: 30 }
                    Column { anchors.left: hi.right; anchors.leftMargin: 10; anchors.right: hd.left; anchors.rightMargin: 10; anchors.verticalCenter: parent.verticalCenter; spacing: 1
                        Text { width: parent.width; elide: Text.ElideRight; text: hs.modelData.tipAd + (hs.modelData.ad !== hs.modelData.tipAd ? "  ·  " + hs.modelData.ad : "")
                               color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 13 }
                        Text { width: parent.width; elide: Text.ElideRight; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 11
                               text: { var l = []; if (hs.modelData.eposta) l.push(hs.modelData.eposta)
                                       var oz = []; if (hs.modelData.dosyalar) oz.push("Dosyalar"); if (hs.modelData.yedekleme) oz.push("Yedekleme")
                                       l.push(oz.length ? oz.join(", ") : "Etkin özellik yok"); return l.join("  ·  ") } } }
                    Row { id: hd; anchors.right: parent.right; anchors.rightMargin: 10; anchors.verticalCenter: parent.verticalCenter; spacing: 6
                        Donen { visible: !!k.baglaniyor[hs.modelData.ad]; boyut: 14; color: Tema.metin3; anchors.verticalCenter: parent.verticalCenter }
                        Simge { kod: Tema.i.ileri; boyut: 18; color: Tema.metin3; anchors.verticalCenter: parent.verticalCenter } }
                    MouseArea { id: hm; anchors.fill: parent; hoverEnabled: true; onClicked: k.secili = hs.modelData.ad }
                    Rectangle { visible: hs.index < Hesaplar.hesaplar.length - 1; height: 1; color: Tema.cizgi
                                anchors.bottom: parent.bottom; anchors.left: parent.left; anchors.leftMargin: 52; anchors.right: parent.right; anchors.rightMargin: 12 }
                }
            }
        }

        // Hızlı ekleme: "Google ile giriş" gibi
        Column {
            width: parent.width; spacing: 8
            Text { text: Hesaplar.hesaplar.length ? "Hesap Ekle" : "İnternet hesabınızı ekleyin"; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 13; font.weight: Font.DemiBold; leftPadding: 4 }
            Text { visible: Hesaplar.hesaplar.length === 0; width: parent.width; wrapMode: Text.WordWrap; leftPadding: 4; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 12
                   text: "Bulut depolamanızı Dosyalar'da bir klasör olarak açın ve isterseniz Yedekleme ile dosyalarınızı oraya yedekleyin. Oturum tarayıcınızda açılır; parolanız Angora'ya ulaşmaz." }
            Grup {
                Repeater {
                    model: k.hizlilar
                    Satir {
                        required property var modelData
                        required property int index
                        baslik: modelData.kimlik === "drive" ? "Google ile giriş yap" : modelData.kimlik === "onedrive" ? "Microsoft ile giriş yap"
                              : modelData.kimlik === "icloud" ? "Apple ile giriş yap" : modelData.ad
                        aciklama: modelData.kimlik === "drive" ? "Google Drive" : modelData.kimlik === "onedrive" ? "OneDrive" : modelData.kimlik === "icloud" ? "iCloud Drive" : modelData.aciklama
                        uygSimge: modelData.logo
                        ok: true; cizgi: true
                        onTiklandi: ekleme.ac(modelData.kimlik)
                    }
                }
                Satir { baslik: "Diğer hesap…"; aciklama: "Yandex, pCloud, Box, MEGA, Nextcloud, NAS, SFTP, S3…"; simge: Tema.i.arti; simgeRenk: Tema.gri
                        ok: true; cizgi: false; onTiklandi: ekleme.ac("") }
            }
        }

        // ── Kişiler, Takvim, Hatırlatıcılar ve Mesajlar (CardDAV / CalDAV / Matrix; angora/pim_hesap.py) ──
        Column {
            visible: typeof PimHesaplar !== "undefined"
            width: parent.width; spacing: 12
            Text { text: "Kişiler, Takvim ve Mesajlar"; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 13; font.weight: Font.DemiBold; leftPadding: 4 }
            Repeater {
                model: typeof PimHesaplar !== "undefined" ? PimHesaplar.hesaplar : []
                Grup {
                    id: ph
                    required property var modelData
                    Item {
                        width: parent.width; height: 54
                        HizmetSimgesi { id: phs; logo: ph.modelData.logo; x: 12; anchors.verticalCenter: parent.verticalCenter; boyut: 30 }
                        Column { anchors.left: phs.right; anchors.leftMargin: 10; anchors.right: phk.left; anchors.rightMargin: 10; anchors.verticalCenter: parent.verticalCenter; spacing: 1
                            Text { width: parent.width; elide: Text.ElideRight; text: ph.modelData.ad; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 13 }
                            Text { width: parent.width; elide: Text.ElideRight; text: ph.modelData.kullanici; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 11 } }
                        Dugme { id: phk; yazi: "Kaldır…"; tehlike: true; anchors.right: parent.right; anchors.rightMargin: 12; anchors.verticalCenter: parent.verticalCenter
                                onTiklandi: iletisim.soru("“" + ph.modelData.ad + "” hesabı kaldırılsın mı?",
                                    "Bu bilgisayardaki kopyalar silinir ve eşitleme durur. Hesaptaki kişileriniz, takvimleriniz ve mesajlarınız silinmez.",
                                    "Kaldır", function () { PimHesaplar.sil(ph.modelData.kimlik) }, { tehlike: true }) }
                        Rectangle { height: 1; color: Tema.cizgi; anchors.bottom: parent.bottom; anchors.left: parent.left; anchors.leftMargin: 52; anchors.right: parent.right; anchors.rightMargin: 12 }
                    }
                    Repeater {
                        model: ph.modelData.sunulan
                        Satir {
                            required property var modelData
                            required property int index
                            simge: ({ kisiler: 0xF0004, takvim: Tema.i.takvim, hatirlatici: 0xF0279, notlar: 0xF082E, mesajlar: 0xF0369 })[modelData.kimlik]
                            simgeRenk: ({ kisiler: "#A2845E", takvim: "#FF453A", hatirlatici: "#FF9F0A", notlar: "#F5C211", mesajlar: "#30D158" })[modelData.kimlik]
                            baslik: modelData.ad
                            cizgi: index < ph.modelData.sunulan.length - 1
                            Anahtar { acik: modelData.acik; onDegisti: (a) => PimHesaplar.hizmetAyarla(ph.modelData.kimlik, modelData.kimlik, a) }
                        }
                    }
                }
            }
            Grup {
                Satir { baslik: typeof PimHesaplar !== "undefined" && PimHesaplar.hesaplar.length ? "Hesap Ekle…" : "Kişiler, takvim ya da mesajlar için hesap ekleyin"
                        aciklama: "iCloud, Nextcloud, Fastmail, Matrix ve diğer CardDAV / CalDAV sunucuları"
                        simge: Tema.i.arti; simgeRenk: "#30D158"; ok: true; cizgi: false; onTiklandi: pimEkleme.ac("") }
            }
        }
    }
    PimHesapEkleme { id: pimEkleme }

    // ── Hesap ayrıntısı ───────────────────────────────────────
    Column {
        visible: !!k.hesap
        width: parent.width; spacing: 18
        Row { spacing: 4
            SimgeDugme { kod: Tema.i.geri; onTiklandi: k.secili = "" }
            Text { text: "İnternet Hesapları"; color: Tema.vurgu; font.family: Tema.yazi; font.pixelSize: 13; anchors.verticalCenter: parent.verticalCenter
                   MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: k.secili = "" } } }
        Row {
            spacing: 14
            HizmetSimgesi { logo: k.hesap ? k.hesap.logo : ""; renk: k.hesap ? k.hesap.renk : Tema.gri; kod: k.hesap ? k.hesap.simge : 0; harf: k.hesap ? k.hesap.harf : ""; boyut: 56 }
            Column { anchors.verticalCenter: parent.verticalCenter; spacing: 3
                Text { text: k.hesap ? k.hesap.tipAd : ""; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 20; font.weight: Font.Bold }
                Text { text: k.hesap ? (k.hesap.eposta ? k.hesap.eposta + "  ·  " : "") + k.hesap.ad : ""; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 12 }
                Text { visible: text !== ""; text: k.hesap ? k.kotaYazi(k.hesap.kota) : ""; color: k.hesap && k.hesap.kota.durum === "hata" ? Tema.kirmizi : Tema.metin3
                       font.family: Tema.yazi; font.pixelSize: 12 } }
        }
        Grup {
            baslik: "Bu hesabı şunlar için kullan"
            Satir {
                simge: Tema.i.klasor; simgeRenk: "#1E90FF"
                baslik: "Dosyalar"
                aciklama: !k.hesap ? "" : k.baglaniyor[k.hesap.ad] ? "Bağlanıyor…" : k.hesap.bagli ? "~/Bulut/" + k.hesap.ad + " klasöründe açık" : "Bulutu Dosyalar'da bir klasör olarak göster"
                Dugme { visible: !!k.hesap && k.hesap.bagli; yazi: "Aç"; onTiklandi: Sistem.calistir(["angora-dosyalar", k.hesap.yol]) }
                Anahtar { acik: !!k.hesap && k.hesap.dosyalar; etkin: !!k.hesap && !k.baglaniyor[k.hesap.ad]
                          onDegisti: (a) => k.ozellik(k.hesap, "dosyalar", a) }
            }
            Satir {
                simge: 0xF006F; simgeRenk: "#0A84FF"; cizgi: false
                baslik: "Yedekleme"
                aciklama: !k.hesap ? "" : !k.hesap.yedeklemeUygun ? "Bu hizmet yedekleme hedefi olarak kullanılamaz"
                          : k.hesap.kullananlar.length ? k.hesap.kullananlar.length + " yedekleme işi bu hesabı kullanıyor" : "Yedekleme'de hedef olarak sun"
                Dugme { visible: !!k.hesap && k.hesap.yedekleme; yazi: "Yedekleme'yi Aç"; onTiklandi: Sistem.calistir(["angora-yedek"]) }
                Anahtar { acik: !!k.hesap && k.hesap.yedekleme; etkin: !!k.hesap && k.hesap.yedeklemeUygun && k.hesap.kullananlar.length === 0
                          onDegisti: (a) => k.ozellik(k.hesap, "yedekleme", a) }
            }
        }
        Row {
            spacing: 8
            Dugme { yazi: "Alan Bilgisini Yenile"; onTiklandi: Hesaplar.kotaAl(k.hesap.ad) }
            Dugme { yazi: "Hesabı Kaldır…"; tehlike: true
                    onTiklandi: { var h = k.hesap
                        if (h.kullananlar.length) { iletisim.bilgi("Bu hesap kullanılıyor", "“" + h.kullananlar.join("”, “") + "” bu hesaba yedekliyor. Önce o işleri Yedekleme'den silin."); return }
                        iletisim.soru("“" + h.tipAd + "” hesabı kaldırılsın mı?", "Bu bilgisayarın hesaba erişimi kaldırılır ve bulut klasörü kapanır. Buluttaki dosyalarınız silinmez.",
                                      "Kaldır", function () { var e = Hesaplar.hesapSil(h.ad); if (e) iletisim.bilgi("Kaldırılamadı", e) }, { tehlike: true }) } }
        }
    }
}
