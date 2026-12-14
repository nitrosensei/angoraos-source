import QtQuick
import Angora
import AngoraHesap

// Eşitleme (iCloud Anahtar Zinciri gibi): kasa, İnternet Hesapları'ndaki bir bulut hesabına uçtan uca şifreli dosya
// olarak yazılır. Diğer aygıt aynı hesabı ve eşitleme parolasını kullanınca aynı parolaları görür.
Tabaka {
    id: e
    property string secilen: ""
    property var yokla: ({})                // {hesap, var, hata}
    property bool yoklaniyor: false
    property string hata: ""
    readonly property var es: AnahtarZinciri.esitleme
    readonly property var hesaplar: Hesaplar.hesaplar
    readonly property bool kurulu: AnahtarZinciri.esitlemeHesabi !== ""
    baslik: "Anahtar Zinciri Eşitlemesi"
    altBaslik: "Parolalarınız bu bilgisayardan çıkmadan eşitleme parolasıyla şifrelenir; bulut hizmeti yalnız şifreli bir dosya görür."
    width: Math.min(parent ? parent.width - 60 : 540, 540)

    function ac() { secilen = ""; yokla = ({}); hata = ""; p1.text = ""; p2.text = ""; open() }
    function sec(ad) { secilen = ad; yokla = ({}); hata = ""; yoklaniyor = true; p1.text = ""; p2.text = ""; AnahtarZinciri.esitlemeYokla(ad) }
    function kur() {
        hata = ""
        if (!yokla.var) {
            if (p1.text.length < 8) { hata = "Eşitleme parolası en az 8 karakter olmalı."; return }
            if (p1.text !== p2.text) { hata = "Parolalar aynı değil."; return }
        } else if (!p1.text) { hata = "Eşitleme parolasını girin."; return }
        AnahtarZinciri.esitlemeKur(secilen, p1.text)
    }
    function hesapAdi(ad) { for (var i = 0; i < hesaplar.length; i++) if (hesaplar[i].ad === ad) return hesaplar[i].tipAd + (hesaplar[i].eposta ? " · " + hesaplar[i].eposta : ""); return ad }
    function hesapBul(ad) { for (var i = 0; i < hesaplar.length; i++) if (hesaplar[i].ad === ad) return hesaplar[i]; return null }

    Connections {
        target: AnahtarZinciri
        function onEsitlemeSorgu(r) { if (r.hesap === e.secilen) { e.yoklaniyor = false; e.yokla = r; if (!r.hata) p1.forceActiveFocus() } }
        function onEsitlemeDegisti() {
            if (e.secilen && AnahtarZinciri.esitleme.durum === "hata") e.hata = AnahtarZinciri.esitleme.hata
            if (e.secilen && AnahtarZinciri.esitlemeHesabi === e.secilen) { e.secilen = ""; p1.text = ""; p2.text = "" }
        }
    }

    // ── Hesap yok ─────────────────────────────────────────────
    Column {
        visible: !e.kurulu && e.hesaplar.length === 0
        width: parent.width; spacing: 12
        Text { width: parent.width; wrapMode: Text.WordWrap; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 13; lineHeight: 1.15
               text: Hesaplar.rcloneVar ? "Eşitlemek için önce bir bulut hesabı ekleyin: Google Drive, OneDrive, Dropbox, iCloud Drive, Nextcloud ya da kendi sunucunuz."
                                        : "Bulut hesapları için gereken rclone bu sistemde kurulu değil." }
        Dugme { visible: Hesaplar.rcloneVar; yazi: "Hesap Ekle…"; birincil: true; onTiklandi: { Sistem.calistir(["angora-ayarlar", "hesaplar"]); e.close() } }
    }

    // ── Eşitleme açık ─────────────────────────────────────────
    Column {
        visible: e.kurulu && !e.secilen
        width: parent.width; spacing: 12
        Grup {
            Item {
                width: parent.width; height: 62
                readonly property var h: e.hesapBul(AnahtarZinciri.esitlemeHesabi)
                HizmetSimgesi { id: hl; x: 12; anchors.verticalCenter: parent.verticalCenter; boyut: 36
                                logo: parent.h ? parent.h.logo : ""; renk: parent.h ? parent.h.renk : Tema.gri; kod: parent.h ? parent.h.simge : 0; harf: parent.h ? parent.h.harf : "" }
                Column {
                    anchors.left: hl.right; anchors.leftMargin: 12; anchors.right: parent.right; anchors.rightMargin: 12; anchors.verticalCenter: parent.verticalCenter; spacing: 2
                    Text { width: parent.width; elide: Text.ElideRight; text: e.hesapAdi(AnahtarZinciri.esitlemeHesabi); color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 13; font.weight: Font.DemiBold }
                    Text { width: parent.width; elide: Text.ElideRight; font.family: Tema.yazi; font.pixelSize: 12
                           color: e.es.durum === "hata" || e.es.durum === "parola" ? Tema.turuncu : Tema.metin2
                           text: e.es.esitleniyor ? "Eşitleniyor…" : e.es.durum === "hata" || e.es.durum === "parola" ? e.es.hata
                               : e.es.son ? "Son eşitleme " + p.oncesi(e.es.son) : "Bekliyor" }
                }
            }
        }
        Column {
            visible: e.es.durum === "parola"
            width: parent.width; spacing: 8
            Text { width: parent.width; wrapMode: Text.WordWrap; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 12
                   text: "Eşitleme parolası başka bir aygıtta değiştirilmiş. Yeni parolayı girin." }
            Row { spacing: 8
                Alan { id: yeniParola; width: 260; echoMode: TextInput.Password; placeholderText: "Eşitleme parolası"; onAccepted: AnahtarZinciri.esitlemeParolasi(text) }
                Dugme { yazi: "Bağlan"; birincil: true; onTiklandi: AnahtarZinciri.esitlemeParolasi(yeniParola.text) } }
        }
        Text { width: parent.width; wrapMode: Text.WordWrap; color: Tema.metin3; font.family: Tema.yazi; font.pixelSize: 11
               text: "Dosya: “Angora/Anahtar Zinciri.akz”. Diğer aygıtınızda aynı hesabı ekleyip Anahtar Zinciri'nde eşitlemeyi açın ve aynı eşitleme parolasını girin." }
    }

    // ── Kurulum: hesap seç ────────────────────────────────────
    Column {
        visible: !e.kurulu && e.hesaplar.length > 0 && !e.secilen
        width: parent.width; spacing: 8
        Grup {
            baslik: "Hangi hesapla eşitlensin?"
            Repeater {
                model: e.hesaplar
                Item {
                    id: hs
                    required property var modelData
                    required property int index
                    width: parent.width; height: 50
                    Rectangle { anchors.fill: parent; anchors.margins: 1; radius: 9; color: hm.containsMouse ? Tema.uzerinde : "transparent" }
                    HizmetSimgesi { id: hi; x: 12; anchors.verticalCenter: parent.verticalCenter; boyut: 30; logo: hs.modelData.logo
                                    renk: hs.modelData.renk; kod: hs.modelData.simge; harf: hs.modelData.harf }
                    Column { anchors.left: hi.right; anchors.leftMargin: 10; anchors.right: parent.right; anchors.rightMargin: 34; anchors.verticalCenter: parent.verticalCenter
                        Text { width: parent.width; elide: Text.ElideRight; text: hs.modelData.tipAd; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 13 }
                        Text { width: parent.width; elide: Text.ElideRight; text: hs.modelData.eposta || hs.modelData.ad; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 11 } }
                    Simge { anchors.right: parent.right; anchors.rightMargin: 10; anchors.verticalCenter: parent.verticalCenter; kod: Tema.i.ileri; boyut: 18; color: Tema.metin3 }
                    MouseArea { id: hm; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: e.sec(hs.modelData.ad) }
                    Rectangle { visible: hs.index < e.hesaplar.length - 1; height: 1; color: Tema.cizgi; anchors.bottom: parent.bottom; x: 52; width: parent.width - 64 }
                }
            }
        }
        Text { width: parent.width; wrapMode: Text.WordWrap; color: Tema.metin3; font.family: Tema.yazi; font.pixelSize: 11
               text: "Başka bir hesap eklemek için Sistem Ayarları → İnternet Hesapları." }
    }

    // ── Kurulum: parola ───────────────────────────────────────
    Column {
        visible: !!e.secilen
        width: parent.width; spacing: 10
        Row {
            spacing: 6
            SimgeDugme { kod: Tema.i.geri; onTiklandi: e.secilen = "" }
            Text { text: e.hesapAdi(e.secilen); color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 13; font.weight: Font.DemiBold; anchors.verticalCenter: parent.verticalCenter }
        }
        Text { visible: e.yoklaniyor; text: "Hesap denetleniyor…"; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 12 }
        Text { visible: !!e.yokla.hata; width: parent.width; wrapMode: Text.WordWrap; text: e.yokla.hata || ""; color: Tema.kirmizi; font.family: Tema.yazi; font.pixelSize: 12 }
        Column {
            visible: !e.yoklaniyor && !e.yokla.hata && e.yokla.hesap === e.secilen
            width: parent.width; spacing: 8
            Text { width: parent.width; wrapMode: Text.WordWrap; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 12; lineHeight: 1.1
                   text: e.yokla.var ? "Bu hesapta başka bir aygıttan kurulmuş Anahtar Zinciri var. O aygıtta belirlediğiniz eşitleme parolasını girin; iki taraftaki parolalar birleştirilir."
                                     : "Bir eşitleme parolası belirleyin. Diğer aygıtlarınızda bu parolayı bir kez gireceksiniz. Unutursanız buluttaki kopya açılamaz (bu bilgisayardaki parolalarınız etkilenmez)." }
            Alan { id: p1; width: parent.width; echoMode: TextInput.Password; placeholderText: "Eşitleme parolası"; onAccepted: e.yokla.var ? e.kur() : p2.forceActiveFocus() }
            Alan { id: p2; visible: !e.yokla.var; width: parent.width; echoMode: TextInput.Password; placeholderText: "Eşitleme parolası (yeniden)"; onAccepted: e.kur() }
        }
        Text { visible: e.hata !== ""; width: parent.width; wrapMode: Text.WordWrap; text: e.hata; color: Tema.kirmizi; font.family: Tema.yazi; font.pixelSize: 12 }
    }

    solDugmeler: [
        Dugme { visible: e.kurulu && !e.secilen; yazi: "Eşitlemeyi Kapat…"; tehlike: true
                onTiklandi: iletisim.soru("Eşitleme kapatılsın mı?", "Bu bilgisayar artık eşitlenmez. Buluttaki şifreli dosya ve diğer aygıtlarınızdaki parolalar silinmez.",
                                          "Kapat", function () { AnahtarZinciri.esitlemeKapat() }, { tehlike: true }) }
    ]
    dugmeler: [
        Dugme { yazi: e.secilen ? "Vazgeç" : "Kapat"; onTiklandi: e.close() },
        Dugme { visible: e.kurulu && !e.secilen; yazi: "Şimdi Eşitle"; birincil: true; etkin: !e.es.esitleniyor; onTiklandi: AnahtarZinciri.esitle() },
        Dugme { visible: !!e.secilen && !e.yoklaniyor && !e.yokla.hata && e.yokla.hesap === e.secilen
                yazi: e.es.durum === "kuruluyor" ? "Bağlanıyor…" : "Eşitlemeyi Aç"; birincil: true; etkin: e.es.durum !== "kuruluyor"; onTiklandi: e.kur() }
    ]
}
