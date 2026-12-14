import QtQuick
import QtQuick.Dialogs
import Angora

// Doğrulama kodu ekleme: kurulum anahtarı, otpauth:// bağlantısı, QR kodlu resim (dosyadan ya da panodan).
// Google Authenticator'ın "Hesapları aktar" QR'ı birden çok kodu tek seferde getirir.
Tabaka {
    id: k
    property string kimlik: ""              // doluysa kod bu parolaya eklenir
    property var bulunan: []
    property string ileti: ""
    readonly property var hedef: kimlik ? AnahtarZinciri.oge(kimlik) : ({})
    baslik: kimlik ? "Doğrulama Kodu Ekle" : "Yeni Doğrulama Kodu"
    altBaslik: kimlik ? "“" + (hedef.baslik || "") + "” için iki aşamalı doğrulama kodu. Sitenin güvenlik ayarlarında “kimlik doğrulayıcı uygulama” seçeneğini açın; gösterilen QR kodunu ya da kurulum anahtarını buraya ekleyin."
                      : "Sitenin güvenlik ayarlarında “kimlik doğrulayıcı uygulama” seçeneğini açın; gösterilen QR kodunu ya da kurulum anahtarını buraya ekleyin."

    function ac(id) { kimlik = id || ""; alan.text = ""; bulunan = []; ileti = ""; open(); alan.forceActiveFocus() }
    function coz() { bulunan = alan.text.trim() ? AnahtarZinciri.kodCoz(alan.text) : []; ileti = alan.text.trim() && !bulunan.length ? "Bu bir kurulum anahtarı ya da doğrulama bağlantısı değil." : "" }
    function resimden(kaynak) {
        var l = AnahtarZinciri.qrOku(kaynak)
        bulunan = l
        ileti = l.length ? "" : (kaynak === "pano" ? "Panodaki resimde doğrulama QR kodu bulunamadı." : "Resimde doğrulama QR kodu bulunamadı.")
        if (l.length) alan.text = ""
    }
    function ekle() {
        if (!bulunan.length) return
        var son = ""
        if (kimlik) son = AnahtarZinciri.kodEkle(kimlik, bulunan[0].uri)
        else for (var i = 0; i < bulunan.length; i++) son = AnahtarZinciri.kodEkle("", bulunan[i].uri)
        close()
        if (son) { if (!kimlik && p.sayfa !== "kod" && p.sayfa !== "tum") p.sayfa = "kod"; p.secili = son }
        p.toast(bulunan.length > 1 && !kimlik ? bulunan.length + " doğrulama kodu eklendi" : "Doğrulama kodu eklendi", "")
    }

    FileDialog {
        id: resimSec
        title: "QR kodlu resmi seçin"
        nameFilters: ["Resimler (*.png *.jpg *.jpeg *.webp *.bmp *.gif)", "Tüm dosyalar (*)"]
        onAccepted: k.resimden(selectedFile.toString())
    }

    Alan {
        id: alan; width: parent.width
        placeholderText: "Kurulum anahtarı ya da otpauth:// bağlantısı"
        font.family: text ? Tema.mono : Tema.yazi
        onTextChanged: k.coz()
        onAccepted: k.ekle()
    }
    Row {
        spacing: 8
        Dugme { yazi: "Resimden QR Oku…"; simge: 0xF0433; onTiklandi: resimSec.open() }
        Dugme { yazi: "Panodaki Resmi Oku"; simge: 0xF02E9; onTiklandi: k.resimden("pano") }
    }
    Text { width: parent.width; visible: k.ileti !== ""; text: k.ileti; wrapMode: Text.WordWrap; color: Tema.turuncu; font.family: Tema.yazi; font.pixelSize: 12 }
    Grup {
        visible: k.bulunan.length > 0
        baslik: k.bulunan.length > 1 ? k.bulunan.length + " kod bulundu" : ""
        Repeater {
            model: k.kimlik ? k.bulunan.slice(0, 1) : k.bulunan
            Satir {
                required property var modelData
                required property int index
                simge: 0xF09AF; simgeRenk: "#30B0C7"
                baslik: modelData.veren || modelData.ad || "Doğrulama kodu"
                aciklama: (modelData.veren && modelData.ad ? modelData.ad.replace(modelData.veren + ":", "") + "  ·  " : "") + modelData.hane + " haneli, " + modelData.periyot + " saniyede bir"
                cizgi: index < k.bulunan.length - 1 && !k.kimlik
            }
        }
    }
    Text { width: parent.width; wrapMode: Text.WordWrap; color: Tema.metin3; font.family: Tema.yazi; font.pixelSize: 11
           text: "Kodlar bu bilgisayarda üretilir; internet bağlantısı gerekmez. Kurtarma kodlarını güvenli bir notta saklamayı unutmayın." }

    dugmeler: [
        Dugme { yazi: "Vazgeç"; onTiklandi: k.close() },
        Dugme { yazi: "Ekle"; birincil: true; etkin: k.bulunan.length > 0; onTiklandi: k.ekle() }
    ]
}
