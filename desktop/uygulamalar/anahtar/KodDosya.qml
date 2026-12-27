import QtQuick
import QtQuick.Dialogs
import QtCore
import Angora

// Doğrulama kodlarını başka uygulamanın dışa aktarım dosyasından ekleme (Proton Authenticator, Aegis, 2FAS, Bitwarden,
// Google Authenticator, otpauth:// satırları). Önce önizleme, onaylanınca ekleme, en son "dosyayı silelim mi?".
// Gizli anahtarlar buraya hiç gelmez: arka uç yalnız ad, tür ve durum verir.
Tabaka {
    id: t
    property string dosya: ""
    property var r: ({})
    property bool bitti: false
    property int eklenen: 0
    property bool kendiliginden: false      // dosyayı uygulama buldu (İndirilenler / masaüstü)
    readonly property bool parolaIste: !bitti && !!r.parolaGerek
    readonly property bool hazir: !bitti && !r.hata && !r.parolaGerek && !!r.liste
    readonly property string dosyaAdi: { var s = dosya; try { s = decodeURIComponent(s) } catch (e) {} return s.substring(s.lastIndexOf("/") + 1) }
    baslik: bitti ? (eklenen ? eklenen + " doğrulama kodu eklendi" : "Yeni kod yok") : "Doğrulama Kodlarını İçe Aktar"
    altBaslik: bitti ? (r.acik ? "“" + dosyaAdi + "” dosyasında kodlarınızın gizli anahtarları açık duruyor; dosyayı açabilen herkes kodlarınızı üretebilir. Dosyayı silmek ister misiniz?"
                               : "Dosya parolayla korunuyor; isterseniz yedek olarak saklayabilirsiniz.")
                     : kendiliginden ? "Bilgisayarınızda bulundu: " + dosyaAdi : dosyaAdi
    width: Math.min(parent ? parent.width - 60 : 520, 520)
    onClosed: { if (kendiliginden && !bitti && AnahtarZinciri.durum === "acik") AnahtarZinciri.kodDosyasiAtla(dosya); kendiliginden = false; AnahtarZinciri.kodDosyaBirak(); r = ({}); parolaAlan.text = "" }

    function sec() { dosyaSec.open() }
    function ac(url, otomatik) {
        kendiliginden = otomatik === true
        dosya = String(url); bitti = false; eklenen = 0; parolaAlan.text = ""
        r = AnahtarZinciri.kodDosyaOnizle(dosya, "")
        open()
        if (parolaIste) parolaAlan.forceActiveFocus()
    }
    function parolaDene() { if (!parolaAlan.text) return; r = AnahtarZinciri.kodDosyaOnizle(dosya, parolaAlan.text); parolaAlan.text = "" }
    function ekle() {
        var s = AnahtarZinciri.kodDosyaEkle()
        if (s.hata) { r = { hata: s.hata }; return }
        eklenen = s.sayi
        bitti = true
        if (eklenen && p.sayfa !== "kod") p.git("kod")
    }
    function sil() {
        var h = AnahtarZinciri.kodDosyaSil()
        close()
        if (h) iletisim.bilgi("Dosya silinemedi", h); else p.toast("Dosya silindi", "")
    }

    FileDialog {
        id: dosyaSec
        title: "Doğrulama kodu dosyasını seçin"
        currentFolder: StandardPaths.writableLocation(StandardPaths.DesktopLocation)
        nameFilters: ["Doğrulama kodu dosyaları (*.json *.2fas *.txt)", "Tüm dosyalar (*)"]
        onAccepted: t.ac(selectedFile)
    }

    component Yazi: Text { color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 12; wrapMode: Text.WordWrap; textFormat: Text.PlainText }

    Yazi { width: parent.width; visible: !!t.r.hata && !t.parolaIste; text: t.r.hata || ""; color: Tema.turuncu; font.pixelSize: 13 }

    // Parola korumalı dosya
    Yazi { width: parent.width; visible: t.parolaIste; text: "Bu dosya parolayla korunuyor. Proton Authenticator'dan dışa aktarırken belirlediğiniz parolayı girin." }
    Alan { id: parolaAlan; width: parent.width; visible: t.parolaIste; echoMode: TextInput.Password; placeholderText: "Dosyanın parolası"; onAccepted: t.parolaDene() }
    Yazi { width: parent.width; visible: t.parolaIste && !!t.r.hata; text: t.r.hata || ""; color: Tema.turuncu }

    // Önizleme
    Yazi {
        width: parent.width; visible: t.hazir; color: Tema.metin; font.pixelSize: 13
        text: !t.hazir ? "" : t.r.bicim + "  ·  " + [t.r.yeni ? t.r.yeni + " yeni kod" : "yeni kod yok", t.r["var"] ? t.r["var"] + " tanesi zaten var" : "",
                              t.r.olmayan ? t.r.olmayan + " tanesi eklenemiyor" : ""].filter(function (x) { return x }).join(", ")
    }
    Rectangle {
        width: parent.width; visible: t.hazir; height: Math.min(liste.contentHeight, 264); radius: 10; clip: true
        color: Tema.koyu ? "#1C1C1E" : "#F5F5F7"; border.color: Tema.cizgi
        ListView {
            id: liste
            anchors.fill: parent; clip: true; boundsBehavior: Flickable.StopAtBounds
            model: t.hazir ? t.r.liste : []
            delegate: Item {
                id: sat
                required property var modelData
                required property int index
                width: ListView.view.width; height: 44
                opacity: modelData.durum === "yeni" ? 1 : 0.65
                Column {
                    x: 12; width: parent.width - 24 - durum.width - 10; anchors.verticalCenter: parent.verticalCenter; spacing: 1
                    Yazi { width: parent.width; text: sat.modelData.baslik; color: Tema.metin; font.pixelSize: 13; wrapMode: Text.NoWrap; elide: Text.ElideRight }
                    Yazi { width: parent.width; text: sat.modelData.aciklama; font.pixelSize: 11; wrapMode: Text.NoWrap; elide: Text.ElideRight }
                }
                Yazi { id: durum; anchors.right: parent.right; anchors.rightMargin: 12; anchors.verticalCenter: parent.verticalCenter; font.pixelSize: 11
                       text: ({ yeni: "Yeni", "var": "Zaten var", olmaz: "Eklenemiyor" })[sat.modelData.durum] || ""
                       color: sat.modelData.durum === "yeni" ? Tema.vurgu : sat.modelData.durum === "olmaz" ? Tema.turuncu : Tema.metin3 }
                Rectangle { visible: sat.index < liste.count - 1; height: 1; color: Tema.cizgi; anchors.bottom: parent.bottom; x: 12; width: parent.width - 24 }
            }
        }
    }
    Yazi { width: parent.width; visible: t.hazir; color: Tema.metin3; font.pixelSize: 11; text: "Kayıtlı öğeleriniz değişmez; zaten var olan kodlar yeniden eklenmez." }

    dugmeler: [
        Dugme { visible: !t.bitti; yazi: t.hazir && t.r.yeni > 0 || t.parolaIste ? "Vazgeç" : "Kapat"; onTiklandi: t.close() },
        Dugme { visible: !t.bitti && !!t.r.hata && !t.parolaIste; yazi: "Başka Dosya Seç…"; onTiklandi: { t.close(); t.sec() } },
        Dugme { visible: t.parolaIste; yazi: "Aç"; birincil: true; onTiklandi: t.parolaDene() },
        // Hepsi zaten kasadaysa eklenecek bir şey yok ama dosya yine açıkta duruyor: silme sorusuna geçilir
        Dugme { visible: t.hazir && !t.r.yeni && !!t.r["var"] && !!t.r.acik; yazi: "Devam"; birincil: true; onTiklandi: t.ekle() },
        Dugme { visible: t.hazir && t.r.yeni > 0; yazi: t.r.yeni + " Kodu Ekle"; birincil: true; onTiklandi: t.ekle() },
        Dugme { visible: t.bitti; yazi: t.r.acik ? "Dosya Kalsın" : "Tamam"; birincil: !t.r.acik; onTiklandi: t.close() },
        Dugme { visible: t.bitti && !!t.r.acik; yazi: "Dosyayı Sil"; tehlike: true; onTiklandi: t.sil() }
    ]
}
