import QtQuick
import QtQuick.Controls.Basic as C
import QtQuick.Dialogs
import Angora

// Sağ bölme: seçili sohbet ya da yeni ileti ("Kime:"). Baloncuk listesi, yazıyor göstergesi, yazma çubuğu,
// sürükle-bırakla dosya gönderme.
Item {
    id: s
    property bool yeniKip: false          // "Kime:" satırı açık
    property string yeniSms: ""           // yeni SMS: numara (telefon üzerinden ilk ileti)
    readonly property var bilgi: Mesajlar.seciliBilgi
    readonly property bool davet: Mesajlar.secili.indexOf("d|") === 0
    readonly property bool sms: yeniSms !== "" || (bilgi && bilgi.kanal === "sms")
    readonly property bool yazilabilir: yeniSms !== "" || (!!bilgi.kimlik && !davet)
    signal hataVar(string baslik, string ileti)
    signal menuIstendi(var ileti, real gx, real gy)
    signal tepkiIstendi(var ileti, real gx, real gy)
    property var yanitlanan: ({})         // yazma çubuğundaki "Yanıtlanıyor" şeridi
    property string duzenlenen: ""        // düzenlenen kendi iletim
    property string vurgulanan: ""        // alıntıdan gidilen ileti (kısa parlama)

    function kimeOdakla() { kime.forceActiveFocus(); kime.selectAll() }
    function yaziOdakla() { yazma.odakla() }
    function ozet(i) {
        return i.tur === "resim" ? "Fotoğraf" : i.tur === "video" ? "Video" : i.tur === "dosya" ? "Dosya: " + i.dosyaAd
             : i.tur === "ses" ? (i.ses ? "Sesli mesaj" : "Ses") : (i.metin || "")
    }
    function yanitla(i) {
        if (s.duzenlenen) { s.duzenlenen = ""; yazma.temizle() }
        s.yanitlanan = { kimlik: i.kimlik, gonderen: i.gonderen, ben: i.ben, metin: s.ozet(i) }
        yazma.odakla()
    }
    function duzenle(kimlik, metin) {
        s.yanitlanan = ({}); s.duzenlenen = kimlik
        yazma.metin = metin; yazma.odakla()
    }
    function duzenlemeBitir() { s.duzenlenen = ""; yazma.temizle() }
    // Alıntıya tıklanınca yanıtlanan iletiye kaydır; daha eskiyse geçmişi yükleyerek ara
    function iletiyeGit(kimlik) { gitAra.hedef = kimlik; gitAra.deneme = 0; gitAra.dene() }
    Timer {
        id: gitAra
        property string hedef: ""
        property int deneme: 0
        interval: 400
        function dene() {
            var n = Mesajlar.sira(hedef)
            if (n >= 0) {
                liste.altta = false
                liste.positionViewAtIndex(n, ListView.Center)
                s.vurgulanan = ""; s.vurgulanan = hedef
                vurguBitir.restart(); hedef = ""; return
            }
            if (Mesajlar.dahaVar && ++deneme < 15) { if (!Mesajlar.yukleniyor) Mesajlar.dahaYukle(); start() }
            else hedef = ""
        }
        onTriggered: dene()
    }
    Timer { id: vurguBitir; interval: 1800; onTriggered: s.vurgulanan = "" }

    // ── Kime: ─────────────────────────────────────────────────
    Rectangle {
        id: kimeSatiri
        visible: s.yeniKip
        readonly property bool grup: kimeDurum.tur === "grup"
        width: parent.width; height: visible ? (grup ? 86 : 46) : 0
        color: "transparent"
        Text { id: kimeYazi; x: 20; y: (46 - height) / 2; text: "Kime:"; color: Tema.metin2
               font.family: Tema.yazi; font.pixelSize: 14 }
        C.TextField {
            id: kime
            anchors.left: kimeYazi.right; anchors.leftMargin: 8; anchors.right: kimeDurum.left; anchors.rightMargin: 8
            anchors.verticalCenter: kimeYazi.verticalCenter
            background: null; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 14
            placeholderText: "Telefon numarası ya da @ad:sunucu (grup için virgülle ayırın)"
            placeholderTextColor: Tema.metin3
            selectionColor: Tema.secim; selectedTextColor: "white"
            onAccepted: s.kimeOnayla()
        }
        Text {
            id: kimeDurum
            anchors.right: parent.right; anchors.rightMargin: 18; anchors.verticalCenter: kimeYazi.verticalCenter
            readonly property string tur: Mesajlar.adresDenetle(kime.text)
            text: tur === "matrix" ? "Matrix" : tur === "grup" ? "Grup · Matrix" : tur === "sms" ? "SMS" : ""
            color: tur === "sms" ? "#30B94D" : "#0A84FF"
            font.family: Tema.yazi; font.pixelSize: 12; font.weight: Font.DemiBold
        }
        // Grup: isteğe bağlı ad
        Rectangle { visible: kimeSatiri.grup; x: 20; y: 45; width: parent.width - 40; height: 1; color: Tema.cizgi; opacity: 0.4 }
        Text { visible: kimeSatiri.grup; x: 20; anchors.verticalCenter: grupAdi.verticalCenter; text: "Ad:"; color: Tema.metin2
               font.family: Tema.yazi; font.pixelSize: 14 }
        C.TextField {
            id: grupAdi
            visible: kimeSatiri.grup
            anchors.left: kimeYazi.right; anchors.leftMargin: 8; anchors.right: grupDugme.left; anchors.rightMargin: 10
            y: 46 + (40 - height) / 2
            background: null; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 14
            placeholderText: "Grup adı (isteğe bağlı)"
            placeholderTextColor: Tema.metin3
            selectionColor: Tema.secim; selectedTextColor: "white"
            onAccepted: s.kimeOnayla()
        }
        Dugme {
            id: grupDugme
            visible: kimeSatiri.grup
            anchors.right: parent.right; anchors.rightMargin: 14; anchors.verticalCenter: grupAdi.verticalCenter
            yazi: "Grubu Oluştur"; birincil: true
            onTiklandi: s.kimeOnayla()
        }
        Rectangle { anchors.bottom: parent.bottom; width: parent.width; height: 1; color: Tema.cizgi; opacity: 0.6 }
    }
    function kimeOnayla() {
        if (kimeDurum.tur === "grup") {
            var g = Mesajlar.grupSohbet(kime.text, grupAdi.text)
            if (g) s.hataVar("Grup oluşturulamadı", g); else grupAdi.text = ""
            return
        }
        var h = Mesajlar.yeniSohbet(kime.text)
        if (h) s.hataVar("Sohbet başlatılamadı", h)
    }

    // ── Davet ─────────────────────────────────────────────────
    Column {
        visible: s.davet
        anchors.centerIn: parent
        spacing: 14
        width: Math.min(360, parent.width - 60)
        Avatar { anchors.horizontalCenter: parent.horizontalCenter; boyut: 72; harf: s.bilgi.harf || ""; kaynak: s.bilgi.avatar || "" }
        Text { width: parent.width; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.Wrap; text: s.bilgi.ad || ""
               color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 18; font.weight: Font.Bold }
        Text { width: parent.width; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.Wrap; text: s.bilgi.son || ""
               color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 13 }
        Row {
            anchors.horizontalCenter: parent.horizontalCenter; spacing: 10
            Dugme { yazi: "Reddet"; onTiklandi: Mesajlar.reddet(Mesajlar.secili) }
            Dugme { yazi: "Katıl"; birincil: true; onTiklandi: Mesajlar.katil(Mesajlar.secili) }
        }
    }

    // ── İletiler ──────────────────────────────────────────────
    ListView {
        id: liste
        visible: !s.davet
        anchors.top: kimeSatiri.bottom; anchors.bottom: yaziyor.top
        width: parent.width
        clip: true
        model: s.yeniSms !== "" ? null : Mesajlar.iletiler
        spacing: 0
        boundsBehavior: Flickable.StopAtBounds
        cacheBuffer: 1600
        property bool altta: true
        onContentYChanged: {
            altta = contentY + height >= contentHeight + originY - 40
            if (contentY - originY < 200 && Mesajlar.dahaVar && !Mesajlar.yukleniyor && count > 0) Mesajlar.dahaYukle()
        }
        onCountChanged: if (altta) Qt.callLater(positionViewAtEnd)
        onHeightChanged: if (altta) Qt.callLater(positionViewAtEnd)      // yanıt şeridi açılınca son ileti görünür kalsın
        Connections {
            target: Mesajlar
            property string onceki: ""
            function onSeciliDegisti() {
                if (Mesajlar.secili === onceki) return      // aynı sohbette geçmiş yüklendi: konumu koru
                onceki = Mesajlar.secili
                liste.altta = true; Qt.callLater(liste.positionViewAtEnd)
                s.yanitlanan = ({}); if (s.duzenlenen) s.duzenlemeBitir()
                gitAra.hedef = ""; gitAra.stop()
            }
        }
        C.ScrollBar.vertical: C.ScrollBar { policy: C.ScrollBar.AsNeeded }

        header: Item {
            width: liste.width
            height: bas.height + 24
            Column {
                id: bas
                anchors.horizontalCenter: parent.horizontalCenter; y: 14
                spacing: 6
                Simge { anchors.horizontalCenter: parent.horizontalCenter; kod: 0xF0772; boyut: 18; color: Tema.metin3; visible: Mesajlar.yukleniyor
                        RotationAnimation on rotation { running: Mesajlar.yukleniyor; from: 0; to: 360; duration: 900; loops: Animation.Infinite } }
                Text {
                    visible: !Mesajlar.yukleniyor && !Mesajlar.dahaVar && !!s.bilgi.kimlik
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: Math.min(implicitWidth, liste.width - 80); wrapMode: Text.Wrap; horizontalAlignment: Text.AlignHCenter
                    text: s.bilgi.kanal === "sms" ? "Metin mesajları telefonunuz üzerinden gönderilir ve alınır."
                        : s.bilgi.sifreli ? "İletiler ve aramalar uçtan uca şifreli. Yalnız bu sohbetteki kişiler okuyabilir."
                        : "Bu sohbet şifreli değil."
                    color: Tema.metin3; font.family: Tema.yazi; font.pixelSize: 11
                }
            }
        }
        delegate: Baloncuk {
            grupSohbeti: !!s.bilgi.grup
            durumYazi: Mesajlar.durumSatiri.kimlik === kimlik ? Mesajlar.durumSatiri.yazi : ""
            durumHata: Mesajlar.durumSatiri.kimlik === kimlik && !!Mesajlar.durumSatiri.hata
            onMenuIstendi: (i, x, y) => s.menuIstendi(i, x, y)
            onTepkiIstendi: (i, x, y) => s.tepkiIstendi(i, x, y)
            vurgu: s.vurgulanan === kimlik
            onYanitIstendi: (i) => s.yanitla(i)
            onAlintiTiklandi: (k) => s.iletiyeGit(k)
        }
    }
    // Yeni SMS: henüz sohbet yok
    Column {
        visible: s.yeniSms !== ""
        anchors.centerIn: liste
        spacing: 6
        Text { anchors.horizontalCenter: parent.horizontalCenter; text: "Yeni metin mesajı"; color: Tema.metin2
               font.family: Tema.yazi; font.pixelSize: 13; font.weight: Font.DemiBold }
        Text { anchors.horizontalCenter: parent.horizontalCenter; text: "İletiniz telefonunuz üzerinden SMS olarak gönderilecek."
               color: Tema.metin3; font.family: Tema.yazi; font.pixelSize: 12 }
    }

    // Yazıyor… (üç nokta)
    Item {
        id: yaziyor
        anchors.bottom: yazma.top
        width: parent.width
        height: Mesajlar.yaziyor.length && !s.davet && s.yeniSms === "" && !!s.bilgi.kimlik ? 42 : 0
        clip: true
        Behavior on height { NumberAnimation { duration: 150 } }
        Rectangle {
            id: nokta3
            x: 18; y: 4; width: 58; height: 34; radius: 17
            color: Tema.koyu ? "#3A3A3C" : "#E9E9EB"
            Row {
                anchors.centerIn: parent; spacing: 5
                Repeater {
                    model: 3
                    Rectangle {
                        required property int index
                        width: 8; height: 8; radius: 4; color: Tema.metin2
                        SequentialAnimation on opacity {
                            running: yaziyor.height > 0; loops: Animation.Infinite
                            PauseAnimation { duration: index * 180 }
                            NumberAnimation { to: 1; duration: 260 } NumberAnimation { to: 0.3; duration: 260 }
                            PauseAnimation { duration: (2 - index) * 180 }
                        }
                        opacity: 0.3
                    }
                }
            }
        }
        Text { anchors.left: nokta3.right; anchors.leftMargin: 8; anchors.verticalCenter: nokta3.verticalCenter
               visible: !!s.bilgi.grup; text: Mesajlar.yaziyor.join(", ") + " yazıyor"
               color: Tema.metin3; font.family: Tema.yazi; font.pixelSize: 11 }
    }

    YazmaCubugu {
        id: yazma
        anchors.bottom: parent.bottom
        width: parent.width
        visible: !s.davet
        sms: s.sms
        etkin: s.yazilabilir
        yanit: s.yanitlanan
        duzenlenen: s.duzenlenen
        onYanitKapat: s.yanitlanan = ({})
        onDuzenlemeKapat: s.duzenlemeBitir()
        onSonuDuzenle: { var d = Mesajlar.sonDuzenlenebilir(); if (d.kimlik) s.duzenle(d.kimlik, d.metin) }
        onGonder: (m) => {
            if (s.duzenlenen) {
                var d = Mesajlar.duzenle(s.duzenlenen, m)
                if (d) s.hataVar("İleti düzenlenemedi", d); else s.duzenlemeBitir()
                return
            }
            var h = s.yeniSms !== "" ? Mesajlar.yeniSmsGonder(s.yeniSms, m) : Mesajlar.yanitGonder(m, s.yanitlanan.kimlik || "")
            if (h) s.hataVar("İleti gönderilemedi", h); else { yazma.temizle(); s.yanitlanan = ({}); liste.altta = true }
        }
        onEkIstendi: dosyaSec.open()
        onSesHazir: (u, sure) => { var h = Mesajlar.sesGonder(u, sure); if (h) s.hataVar("Sesli mesaj gönderilemedi", h) }
        onSesHatasi: (m) => s.hataVar("Ses kaydedilemedi", m)
    }

    FileDialog {
        id: dosyaSec
        title: "Gönderilecek dosyaları seçin"
        fileMode: FileDialog.OpenFiles
        onAccepted: { var h = Mesajlar.dosyaGonder(selectedFiles); if (h) s.hataVar("Gönderilemedi", h) }
    }

    // Sürükle-bırak
    DropArea {
        id: birak
        anchors.fill: parent
        enabled: s.yazilabilir && s.yeniSms === ""
        onDropped: (d) => { if (d.hasUrls) { var h = Mesajlar.dosyaGonder(d.urls); if (h) s.hataVar("Gönderilemedi", h) } }
    }
    Rectangle {
        anchors.fill: parent; anchors.margins: 10; radius: 14
        visible: birak.containsDrag
        color: Tema.saydam(s.sms ? Tema.yesil : Tema.vurgu, 0.10)
        border.width: 2; border.color: s.sms ? Tema.yesil : Tema.vurgu
        Column {
            anchors.centerIn: parent; spacing: 8
            Simge { anchors.horizontalCenter: parent.horizontalCenter; kod: 0xF03E2; boyut: 40; color: s.sms ? Tema.yesil : Tema.vurgu }
            Text { text: "Göndermek için bırakın"; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 15; font.weight: Font.DemiBold }
        }
    }
}
