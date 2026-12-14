import QtQuick
import Angora

// Yeni parola / güvenli not ya da var olanı düzenleme.
Tabaka {
    id: d
    property string tur: "parola"
    property string kimlik: ""
    property string hata: ""
    readonly property var guc: tur === "parola" && parolaAlan.text ? AnahtarZinciri.guc(parolaAlan.text) : ({})
    baslik: kimlik ? (tur === "not" ? "Notu Düzenle" : "Parolayı Düzenle") : (tur === "not" ? "Yeni Güvenli Not" : "Yeni Parola")
    altBaslik: tur === "not" ? "Not, parolalarınızla aynı şifreli kasada saklanır." : ""

    function ac(t, o) {
        tur = t === "kod" ? "parola" : (t || "parola"); kimlik = o ? o.id : ""; hata = ""
        baslikAlan.text = o ? o.baslik : ""
        siteAlan.text = o ? o.site : ""
        kullaniciAlan.text = o ? o.kullanici : ""
        parolaAlan.text = o && o.parolaVar ? AnahtarZinciri.parola(o.id) : ""
        notAlan.text = o ? o.not : ""
        parolaAlan.echoMode = o ? TextInput.Password : TextInput.Normal
        if (o && o.tur === "kod") tur = "kod"
        open()
        ;(tur === "not" ? baslikAlan : (kimlik ? siteAlan : siteAlan)).forceActiveFocus()
    }
    function kaydet() {
        var r = AnahtarZinciri.kaydet({ id: kimlik, tur: tur, baslik: baslikAlan.text, site: siteAlan.text, kullanici: kullaniciAlan.text,
                                 parola: tur === "kod" ? "" : parolaAlan.text, not: notAlan.text })
        if (r.charAt(0) === "!") { hata = r.substring(1); return }
        close(); p.secili = r
        if (p.sayfa === "silinen" || p.sayfa === "guvenlik" || (p.sayfa === "not" && tur !== "not") || (p.sayfa === "parola" && tur === "not")) p.sayfa = "tum"
    }

    component Etiket: Text { color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 12 }

    Column {
        width: parent.width; spacing: 4
        visible: d.tur !== "not"
        Etiket { text: "Web sitesi" }
        Alan { id: siteAlan; width: parent.width; placeholderText: "ornek.com"; inputMethodHints: Qt.ImhUrlCharactersOnly
               onAccepted: kullaniciAlan.forceActiveFocus() }
    }
    Column {
        width: parent.width; spacing: 4
        Etiket { text: d.tur === "not" ? "Başlık" : "Başlık (isteğe bağlı)" }
        Alan { id: baslikAlan; width: parent.width; placeholderText: d.tur === "not" ? "Not başlığı" : "Boş bırakılırsa site adı kullanılır" }
    }
    Column {
        width: parent.width; spacing: 4
        visible: d.tur !== "not"
        Etiket { text: "Kullanıcı adı" }
        Alan { id: kullaniciAlan; width: parent.width; placeholderText: "E-posta ya da kullanıcı adı"; onAccepted: parolaAlan.forceActiveFocus() }
    }
    Column {
        width: parent.width; spacing: 4
        visible: d.tur === "parola"
        Etiket { text: "Parola" }
        Row {
            width: parent.width; spacing: 6
            Alan { id: parolaAlan; width: parent.width - 72; font.family: echoMode === TextInput.Normal ? Tema.mono : Tema.yazi; onAccepted: d.kaydet() }
            SimgeDugme { kod: parolaAlan.echoMode === TextInput.Password ? Tema.i.gozat : Tema.i.gizle; ipucu: parolaAlan.echoMode === TextInput.Password ? "Göster" : "Gizle"; anchors.verticalCenter: parent.verticalCenter
                         onTiklandi: parolaAlan.echoMode = parolaAlan.echoMode === TextInput.Password ? TextInput.Normal : TextInput.Password }
            SimgeDugme { kod: 0xF076E; ipucu: "Güçlü Parola Üret"; anchors.verticalCenter: parent.verticalCenter
                         onTiklandi: uretici.ac(function (s) { parolaAlan.text = s; parolaAlan.echoMode = TextInput.Normal }) }
        }
        // Güç göstergesi
        Row {
            visible: parolaAlan.text !== ""
            spacing: 8; topPadding: 4
            Repeater {
                model: 4
                Rectangle {
                    required property int index
                    width: 34; height: 4; radius: 2; anchors.verticalCenter: parent.verticalCenter
                    readonly property int dolu: d.guc.zayif ? 1 : (d.guc.bit || 0) < 60 ? 2 : (d.guc.bit || 0) < 80 ? 3 : 4
                    color: index < dolu ? (dolu === 1 ? Tema.kirmizi : dolu === 2 ? Tema.turuncu : Tema.yesil) : Tema.cizgi
                }
            }
            Text { text: d.guc.zayif ? "Zayıf · " + d.guc.neden : (d.guc.bit || 0) < 60 ? "Orta" : (d.guc.bit || 0) < 80 ? "Güçlü" : "Çok güçlü"
                   color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 11 }
        }
    }
    Column {
        width: parent.width; spacing: 4
        Etiket { text: d.tur === "not" ? "Not" : "Not (isteğe bağlı)" }
        Rectangle {
            width: parent.width; height: d.tur === "not" ? 180 : 70; radius: 7
            color: Tema.koyu ? "#1C1C1E" : "#FFFFFF"
            border.width: notAlan.activeFocus ? 3 : 1
            border.color: notAlan.activeFocus ? Tema.saydam(Tema.vurgu, 0.55) : (Tema.koyu ? "#48484A" : "#D1D1D6")
            Flickable {
                anchors.fill: parent; anchors.margins: 8; clip: true
                contentHeight: notAlan.height; boundsBehavior: Flickable.StopAtBounds
                TextEdit {
                    id: notAlan; width: parent.width; wrapMode: TextEdit.Wrap
                    color: Tema.metin; selectionColor: Tema.secim; selectedTextColor: "white"
                    font.family: Tema.yazi; font.pixelSize: 13
                }
            }
        }
    }
    Text { visible: d.hata !== ""; text: d.hata; color: Tema.kirmizi; font.family: Tema.yazi; font.pixelSize: 12 }

    dugmeler: [
        Dugme { yazi: "Vazgeç"; onTiklandi: d.close() },
        Dugme { yazi: d.kimlik ? "Kaydet" : "Ekle"; birincil: true; onTiklandi: d.kaydet() }
    ]
}
