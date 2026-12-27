import QtQuick
import QtQuick.Controls.Basic as C
import Angora

// Hesap ekleme: adres → (sunucular kendiliğinden bulunur) → parola → denenip kaydedilir. İlk açılışta karşılama ekranı olur.
Rectangle {
    id: e
    property var ana
    property bool karsilama: false
    property bool acik: false
    property string adim: "adres"        // adres | araniyor | parola | elle | deneniyor
    property var s: ({})
    property string hata: ""
    property string kimlik: ""
    visible: karsilama || acik; z: 10
    color: Tema.zemin
    function ac(h) { hata = ""; s = ({}); adim = "adres"; kimlik = h ? h.kimlik : ""; adres.text = h ? h.eposta : ""; isim.text = h ? h.ad : Posta.kullaniciAdi(); parola.text = ""; acik = true; if (h) ara(); else adres.forceActiveFocus() }
    function ara() { if (!Posta.adresGecerli(adres.text)) { hata = "Bu bir e-posta adresine benzemiyor."; return } hata = ""; adim = "araniyor"; Posta.sunucuBul(adres.text) }
    function elleAc() { is_.text = s.imap ? s.imap.sunucu : ""; ip.text = s.imap ? s.imap.port : 993; ig.currentIndex = s.imap && s.imap.guvenlik === "starttls" ? 1 : 0
                        ss.text = s.smtp ? s.smtp.sunucu : ""; sp.text = s.smtp ? s.smtp.port : 465; sg.currentIndex = s.smtp && s.smtp.guvenlik === "starttls" ? 1 : 0; ku.text = s.kullanici || adres.text; adim = "elle" }
    function ekle() {
        hata = ""
        var v = { kimlik: kimlik, ad: isim.text, eposta: adres.text.trim(), parola: parola.text, kullanici: s.kullanici, imap: s.imap, smtp: s.smtp, gonderilen_kendisi: !!s.gonderilen_kendisi, microsoft: !!s.microsoft }
        if (adim === "elle") { v.imap = { sunucu: is_.text, port: Number(ip.text), guvenlik: ig.currentIndex ? "starttls" : "ssl" }; v.smtp = { sunucu: ss.text, port: Number(sp.text), guvenlik: sg.currentIndex ? "starttls" : "ssl" }; v.kullanici = ku.text
                               if (!is_.text.trim() || !ss.text.trim() || !v.imap.port || !v.smtp.port) { hata = "Gelen ve giden sunucuyu yazın."; return } s = Object.assign({}, s, { imap: v.imap, smtp: v.smtp, kullanici: v.kullanici, elle: true }) }
        if (!v.microsoft && !parola.text) { hata = "Parolanızı yazın."; return }
        adim = "deneniyor"; Posta.hesapEkle(v)
    }
    Component.onCompleted: { isim.text = Posta.kullaniciAdi(); if (karsilama) (isim.text ? adres : isim).forceActiveFocus() }
    Connections {
        target: Posta
        function onBulundu(r) { if (e.adim !== "araniyor") return; e.s = r; if (r.bulunamadi) e.elleAc(); else { e.adim = "parola"; parola.forceActiveFocus() } }
        function onHesapSonucu(tamam, m) { if (tamam) { e.acik = false; parola.text = ""; e.adim = "adres"; adres.text = ""; e.kimlik = ""; e.ana.alt("Hesap eklendi, iletiler indiriliyor") } else { e.hata = m; e.adim = e.s.elle ? "elle" : "parola" } }
    }
    MouseArea { anchors.fill: parent; hoverEnabled: true; onWheel: (o) => o.accepted = true }
    SimgeDugme { visible: e.acik && !e.karsilama; anchors.right: parent.right; anchors.margins: 14; anchors.top: parent.top; kod: Tema.i.kapat; ad: "Kapat"; z: 2; onTiklandi: { Posta.girisIptal(); e.acik = false; e.adim = "adres" } }
    Flickable {
        anchors.fill: parent; contentHeight: Math.max(height, kol.height + 60); boundsBehavior: Flickable.StopAtBounds; clip: true
        Column {
            id: kol
            anchors.horizontalCenter: parent.horizontalCenter; y: Math.max(30, (parent.height - height) / 2 - 20); width: Math.min(400, parent.width - 48); spacing: 14
            UygSimge { visible: e.adim !== "elle"; anchors.horizontalCenter: parent.horizontalCenter; ad: "angora-posta"; boyut: 84 }
            Text { width: parent.width; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.WordWrap; text: e.adim === "elle" ? "Sunucu Ayarları" : e.karsilama ? "Posta'ya hoş geldiniz" : "Hesap Ekle"; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: Tema.yz(24); font.weight: Font.Bold }
            Text { width: parent.width; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.WordWrap; lineHeight: 1.25; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: Tema.yz(13)
                   text: e.adim === "elle" ? "Ayarlar kendiliğinden bulunamadıysa e-posta sağlayıcınızın verdiği bilgileri yazın." : "Adresinizi yazın, sunucu ayarlarını Posta bulsun. Parolanız yalnız bu bilgisayarın anahtarlığında saklanır." }
            Item { width: 1; height: 2 }
            component Yazi: Text { color: Tema.metin; font.family: Tema.yazi; font.pixelSize: Tema.yz(12); font.weight: Font.Medium }
            Column { visible: e.adim !== "elle"; width: parent.width; spacing: 5
                Yazi { text: "Adınız" }
                Alan { id: isim; width: parent.width; implicitHeight: 36; ad: "Adınız"; enabled: e.adim === "adres" || e.adim === "parola" } }
            Column { visible: e.adim !== "elle"; width: parent.width; spacing: 5
                Yazi { text: "E-posta adresi" }
                Alan { id: adres; width: parent.width; implicitHeight: 36; ad: "E-posta adresi"; inputMethodHints: Qt.ImhEmailCharactersOnly | Qt.ImhNoAutoUppercase; enabled: e.adim === "adres" || e.adim === "parola"
                       onTextEdited: if (e.adim === "parola") { e.adim = "adres"; e.s = ({}) }
                       onAccepted: if (e.adim === "adres") e.ara() } }
            // Sağlayıcının özel isteği (uygulama parolası) ve doğrudan bağlantısı
            Rectangle {
                visible: (e.adim === "parola" || e.adim === "deneniyor") && !!e.s.not; width: parent.width; height: nk.height + 24; radius: 10; color: Tema.saydam(Tema.vurgu, Tema.koyu ? 0.16 : 0.09)
                Column { id: nk; x: 14; y: 12; width: parent.width - 28; spacing: 7
                    Text { width: parent.width; wrapMode: Text.WordWrap; text: e.s.not || ""; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: Tema.yz(12); lineHeight: 1.2 }
                    Text { text: "Uygulama parolası oluştur"; color: Tema.vurgu; font.family: Tema.yazi; font.pixelSize: Tema.yz(12); font.weight: Font.DemiBold; Accessible.role: Accessible.Link; Accessible.name: text
                           MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: Posta.baglantiAc(e.s.baglanti) } } }
            }
            Text { visible: !!e.s.microsoft && !e.s.microsoftVar && e.adim === "parola"; width: parent.width; wrapMode: Text.WordWrap; lineHeight: 1.2; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: Tema.yz(13)
                   text: "Outlook.com, Hotmail ve Microsoft 365 hesapları henüz eklenemiyor. Microsoft bu hesaplarda parolayla girişi kapattı; kendi oturum sayfasıyla giriş, uygulamanın Microsoft'a kaydı tamamlanınca gelecek." }
            Column { visible: (e.adim === "parola" || e.adim === "elle" || e.adim === "deneniyor") && !e.s.microsoft; width: parent.width; spacing: 5
                Yazi { text: e.s.not ? "Uygulama parolası" : "Parola" }
                Alan { id: parola; width: parent.width; implicitHeight: 36; ad: "Parola"; echoMode: TextInput.Password; enabled: e.adim !== "deneniyor"; onAccepted: e.ekle() } }
            component Sunucu: Row { spacing: 8; width: parent.width }
            Column { visible: e.adim === "elle"; width: parent.width; spacing: 5
                Yazi { text: "Kullanıcı adı" }
                Alan { id: ku; width: parent.width; implicitHeight: 34; ad: "Kullanıcı adı" }
                Item { width: 1; height: 4 }
                Yazi { text: "Gelen (IMAP)" }
                Sunucu { Alan { id: is_; width: parent.width - 196; implicitHeight: 34; placeholderText: "mail.ornek.com"; ad: "Gelen sunucu" } Alan { id: ip; width: 62; implicitHeight: 34; ad: "Gelen bağlantı noktası"; validator: IntValidator { bottom: 1; top: 65535 } }
                         Secici { id: ig; ad: "Gelen güvenlik"; width: 118; implicitHeight: 34; secenekler: ["SSL/TLS", "STARTTLS"]; onActivated: ip.text = currentIndex ? 143 : 993 } }
                Item { width: 1; height: 4 }
                Yazi { text: "Giden (SMTP)" }
                Sunucu { Alan { id: ss; width: parent.width - 196; implicitHeight: 34; placeholderText: "mail.ornek.com"; ad: "Giden sunucu" } Alan { id: sp; width: 62; implicitHeight: 34; ad: "Giden bağlantı noktası"; validator: IntValidator { bottom: 1; top: 65535 } }
                         Secici { id: sg; ad: "Giden güvenlik"; width: 118; implicitHeight: 34; secenekler: ["SSL/TLS", "STARTTLS"]; onActivated: sp.text = currentIndex ? 587 : 465 } } }
            Text { visible: e.hata !== ""; width: parent.width; wrapMode: Text.WordWrap; textFormat: Text.PlainText; text: e.hata; color: Tema.kirmizi; font.family: Tema.yazi; font.pixelSize: Tema.yz(12); Accessible.role: Accessible.AlertMessage; Accessible.name: text }
            Dugme { width: parent.width; implicitHeight: 38; birincil: true; visible: !(e.s.microsoft && !e.s.microsoftVar && e.adim === "parola")
                    etkin: e.adim !== "araniyor" && !(e.adim === "deneniyor" && !e.s.microsoft) && adres.text !== ""
                    yazi: e.adim === "araniyor" ? "Ayarlar bulunuyor…" : e.adim === "deneniyor" ? (e.s.microsoft ? "Tarayıcıda onaylayın… (Vazgeç)" : "Bağlanılıyor…") : e.adim === "adres" ? "Devam" : e.s.microsoft ? "Microsoft ile Giriş Yap" : "Hesabı Ekle"
                    onTiklandi: e.adim === "adres" ? e.ara() : e.adim === "deneniyor" ? Posta.girisIptal() : e.ekle() }
            Text { visible: e.adim === "parola" && !e.s.microsoft || e.adim === "elle"; anchors.horizontalCenter: parent.horizontalCenter; text: e.adim === "elle" ? "Adresi değiştir" : "Sunucu ayarlarını göster"; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: Tema.yz(12)
                   Accessible.role: Accessible.Button; Accessible.name: text
                   MouseArea { anchors.fill: parent; anchors.margins: -6; cursorShape: Qt.PointingHandCursor; onClicked: { e.hata = ""; if (e.adim === "elle") { e.s = ({}); e.adim = "adres" } else e.elleAc() } } }
        }
    }
}
