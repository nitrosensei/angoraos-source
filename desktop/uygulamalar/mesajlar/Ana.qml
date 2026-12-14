import QtQuick
import QtQuick.Controls.Basic as C
import Angora

// Mesajlar (iMessage gibi): Matrix sohbetleri (uçtan uca şifreli, mavi) ve telefonun SMS'leri (yeşil) tek listede.
// Arka uç: Mesajlar (angora/mesajlar_arka.py). Hesaplar Sistem Ayarları → İnternet Hesapları'nda eklenir,
// telefon NitroDrop ile (Ayarlar → NitroDrop → Telefon, Bluetooth) bağlanır. Argüman: matrix:u/ad:sunucu, https://matrix.to/#/@…, sms:+90…
Pencere {
    id: p
    title: sohbet.yeniSms ? sohbet.yeniSms : s_bilgi.ad ? s_bilgi.ad : "Mesajlar"
    altBaslik: sohbet.yeniSms ? "Yeni metin mesajı · SMS" : (s_bilgi.altBaslik || "")
    baslikGoster: !sohbet.yeniKip && (!!s_bilgi.kimlik || sohbet.yeniSms !== "")
    width: 980; height: 680
    minimumWidth: 660; minimumHeight: 440
    kenarCubuguVar: true
    kenarGenislik: 312

    readonly property var s_bilgi: Mesajlar.seciliBilgi
    property string arama: ""
    readonly property bool bos: !Mesajlar.hesapVar && !Mesajlar.telefonVar
    readonly property var gorunen: {
        var q = arama.toLocaleLowerCase(), l = Mesajlar.konusmalar
        if (!q) return l
        return l.filter(function (k) { return (k.ad + " " + k.son + " " + k.adres).toLocaleLowerCase().indexOf(q) >= 0 })
    }
    property double simdi: Date.now()
    Timer { interval: 60000; running: true; repeat: true; onTriggered: p.simdi = Date.now() }
    readonly property var gunler: ["Pazar", "Pazartesi", "Salı", "Çarşamba", "Perşembe", "Cuma", "Cumartesi"]
    function zamanYazi(ms) {
        if (!ms) return ""
        var t = new Date(ms), b = new Date(p.simdi)
        var gun = Math.round((new Date(b.getFullYear(), b.getMonth(), b.getDate()) - new Date(t.getFullYear(), t.getMonth(), t.getDate())) / 86400000)
        if (gun <= 0) return ("0" + t.getHours()).slice(-2) + ":" + ("0" + t.getMinutes()).slice(-2)
        if (gun === 1) return "Dün"
        if (gun < 7) return gunler[t.getDay()]
        return ("0" + t.getDate()).slice(-2) + "." + ("0" + (t.getMonth() + 1)).slice(-2) + "." + String(t.getFullYear()).slice(-2)
    }
    function yeniIleti() { Mesajlar.sec(""); sohbet.yeniSms = ""; sohbet.yeniKip = true; Qt.callLater(sohbet.kimeOdakla) }

    onActiveChanged: Mesajlar.odakta = active
    Component.onCompleted: { Mesajlar.odakta = active; if (Uyg.argumanlar.length) baglanti.ac(Uyg.argumanlar[0]) }
    Connections {
        target: Uyg
        function onIstendi(a) { if (a.length) baglanti.ac(a[0]) }
    }
    // Bağlantı (matrix:, sms:) hesap bağlanana kadar birkaç kez denenir
    Timer {
        id: baglanti
        property string hedef: ""
        property int deneme: 0
        interval: 1000; repeat: true
        function ac(a) { hedef = a; deneme = 0; start(); triggered() }
        onTriggered: {
            var h = Mesajlar.baglantiAc(hedef)
            if (!h || ++deneme >= 20) { stop(); if (h) iletisim.bilgi("Sohbet açılamadı", h) }
        }
    }
    Connections {
        target: Mesajlar
        function onOneGetir() { Sistem.kendiniOneGetir() }
        function onHata(b, m) { iletisim.bilgi(b, m) }
        function onAcildi(k) {
            if (k.indexOf("y|") === 0) { sohbet.yeniSms = k.split("|").slice(2).join("|"); sohbet.yeniKip = false }
            else { sohbet.yeniKip = false; sohbet.yeniSms = "" }
            Qt.callLater(sohbet.yaziOdakla)
        }
        function onKaydedildi(y) { bilgiSeridi.goster("Kaydedildi: " + y.split("/").pop(), y) }
        function onKonusmalarDegisti() {
            // Yeni SMS gönderildikten sonra telefon sohbeti bildirince ona geç
            if (!sohbet.yeniSms) return
            var r = sohbet.yeniSms.replace(/\D/g, "").slice(-9)
            var k = Mesajlar.konusmalar.find(function (x) { return x.kanal === "sms" && x.adres.replace(/\D/g, "").slice(-9) === r && !x.grup })
            if (k) { sohbet.yeniSms = ""; Mesajlar.sec(k.kimlik) }
        }
    }

    // ── Araç çubuğu ───────────────────────────────────────────
    araclar: [
        SimgeDugme {
            visible: !!p.s_bilgi.kimlik && p.s_bilgi.kanal === "matrix" && !p.s_bilgi.davet
            kod: 0xF02FD; onTiklandi: ayrinti.open()
            C.ToolTip.visible: hovered_; C.ToolTip.delay: 600; C.ToolTip.text: "Sohbet bilgileri"
            property bool hovered_: false
            HoverHandler { onHoveredChanged: parent.hovered_ = hovered }
        }
    ]

    // ── Kenar çubuğu ──────────────────────────────────────────
    kenarIcerik: Item {
        anchors.fill: parent
        Row {
            id: ust
            x: 12; y: 2
            spacing: 8
            Alan {
                id: araAlan
                width: p.kenarGenislik - 24 - yeniD.width - 8
                simge: Tema.i.ara
                placeholderText: "Ara"
                onTextChanged: p.arama = text
                Keys.onEscapePressed: text = ""
            }
            SimgeDugme {
                id: yeniD
                anchors.verticalCenter: parent.verticalCenter
                kod: 0xF090C; enabled: !p.bos; etkin: !p.bos
                onTiklandi: p.yeniIleti()
            }
        }
        ListView {
            id: konusmaListesi
            anchors.top: ust.bottom; anchors.topMargin: 10; anchors.bottom: altDurum.top
            width: parent.width
            clip: true
            model: p.gorunen
            boundsBehavior: Flickable.StopAtBounds
            C.ScrollBar.vertical: C.ScrollBar { policy: C.ScrollBar.AsNeeded }
            delegate: KonusmaSatiri {
                secili: modelData.kimlik === Mesajlar.secili
                zamanYazi: p.zamanYazi(modelData.zaman)
                onTiklandi: { sohbet.yeniKip = false; sohbet.yeniSms = ""; Mesajlar.sec(modelData.kimlik); Qt.callLater(sohbet.yaziOdakla) }
                onSagTik: (x, y) => {
                    var g = mapToItem(kenarMenu.parent, x, y), k = modelData
                    var l = [{ yazi: "Aç", eylem: function () { Mesajlar.sec(k.kimlik) } }]
                    if (k.kanal === "matrix" && !k.davet)
                        l.push({ ayrac: true }, { yazi: "Sohbetten Çık…", tehlike: true, eylem: function () { p.cikSor(k) } })
                    if (k.davet)
                        l.push({ ayrac: true }, { yazi: "Katıl", eylem: function () { Mesajlar.katil(k.kimlik) } },
                               { yazi: "Reddet", tehlike: true, eylem: function () { Mesajlar.reddet(k.kimlik) } })
                    kenarMenu.goster(g.x, g.y, l)
                }
            }
            Text {
                anchors.centerIn: parent; width: parent.width - 40
                visible: konusmaListesi.count === 0 && !p.bos
                horizontalAlignment: Text.AlignHCenter; wrapMode: Text.Wrap
                text: p.arama ? "Sonuç yok" : (Mesajlar.durumYazisi === "Bağlanıyor…" ? "Sohbetler yükleniyor…" : "Henüz sohbet yok")
                color: Tema.metin3; font.family: Tema.yazi; font.pixelSize: 13
            }
        }
        AcilirMenu { id: kenarMenu }
        // Altta durum: bağlanıyor / hata / bağlı telefon
        Item {
            id: altDurum
            anchors.bottom: parent.bottom
            width: parent.width
            height: altYazi.text ? altYazi.implicitHeight + 16 : 0
            Rectangle { width: parent.width; height: 1; color: Tema.cizgi; visible: parent.height > 0 }
            Text {
                id: altYazi
                x: 14; y: 8; width: parent.width - 28; wrapMode: Text.Wrap
                text: Mesajlar.durumYazisi || (Mesajlar.telefonVar ? "SMS: " + Mesajlar.telefonlar.map(function (t) { return t.ad }).join(", ") : "")
                color: Mesajlar.durumYazisi && Mesajlar.durumYazisi !== "Bağlanıyor…" ? Tema.turuncu : Tema.metin3
                font.family: Tema.yazi; font.pixelSize: 11
            }
        }
    }

    function silSor(i) {
        if (i.kimlik.indexOf("tx:") === 0) { Mesajlar.sil(i.kimlik); return }    // gönderilemeyen ileti: yalnız buradan kalkar
        iletisim.soru("İleti herkes için silinsin mi?",
                      "İleti sohbetteki herkesten kaldırılır; yerinde “Bu ileti silindi” yazar. Bu geri alınamaz.",
                      "Sil", function () { Mesajlar.sil(i.kimlik) }, { tehlike: true })
    }
    function cikSor(k) {
        iletisim.soru("“" + k.ad + "” sohbetinden çıkılsın mı?", "Sohbet listenizden kaldırılır. Yeniden katılmak için davet gerekir.",
                      "Çık", function () { Mesajlar.sohbettenCik(k.kimlik) }, { tehlike: true })
    }

    // ── İçerik ────────────────────────────────────────────────
    Sohbet {
        id: sohbet
        anchors.fill: parent
        visible: !p.bos && (yeniKip || yeniSms !== "" || !!Mesajlar.secili)
        onHataVar: (b, m) => iletisim.bilgi(b, m)
        onMenuIstendi: (i, gx, gy) => {
            var g = menu.parent.mapFromItem(null, gx, gy)
            var l = []
            var gercek = i.kanal === "matrix" && i.kimlik.indexOf("tx:") !== 0 && i.tur !== "silindi"
            if (gercek && i.tur !== "sifreli")
                l.push({ yazi: "Yanıtla", simge: 0xF045A, eylem: function () { sohbet.yanitla(i) } })
            if (i.tur === "metin") l.push({ yazi: "Kopyala", simge: 0xF018F, eylem: function () { Sistem.panoyaYaz(i.metin) } })
            if (gercek && i.tur !== "sifreli")
                l.push({ yazi: "Tepki Ver…", simge: 0xF01F5, eylem: function () { tepki.goster(i.kimlik, i.tepkiler, g.x, g.y) } })
            if (gercek && i.ben && i.tur === "metin")
                l.push({ yazi: "Düzenle", simge: 0xF03EB, eylem: function () { sohbet.duzenle(i.kimlik, i.metin) } })
            if (i.tur === "resim" || i.tur === "video" || i.tur === "dosya" || i.tur === "ses") {
                if (i.dosya && i.kanal === "matrix") l.push({ yazi: "Aç", eylem: function () { Qt.openUrlExternally("file://" + i.dosya) } })
                l.push({ yazi: "İndirilenler'e Kaydet", simge: 0xF01DA, eylem: function () { Mesajlar.kaydet(i.kimlik) } })
            }
            if (i.durum === "hata" && i.tur === "metin") l.push({ ayrac: true }, { yazi: "Yeniden Gönder", eylem: function () { Mesajlar.yenidenGonder(i.kimlik) } })
            if (i.kanal === "matrix" && Mesajlar.silinebilir(i.kimlik))
                l.push({ ayrac: true }, { yazi: "Sil…", simge: 0xF0A7A, tehlike: true, eylem: function () { p.silSor(i) } })
            if (l.length) menu.goster(g.x, g.y, l)
        }
        onTepkiIstendi: (i, gx, gy) => {
            if (i.kanal !== "matrix" || i.tur === "sifreli" || i.tur === "bilgi" || i.tur === "silindi" || i.kimlik.indexOf("tx:") === 0) return
            var g = menu.parent.mapFromItem(null, gx, gy)
            tepki.goster(i.kimlik, i.tepkiler, g.x, g.y)
        }
    }

    // Hiç sohbet seçili değil
    Column {
        visible: !p.bos && !sohbet.visible
        anchors.centerIn: parent
        spacing: 10
        Simge { anchors.horizontalCenter: parent.horizontalCenter; kod: 0xF036A; boyut: 54; color: Tema.metin3 }
        Text { anchors.horizontalCenter: parent.horizontalCenter
               text: Mesajlar.konusmalar.length ? "Bir sohbet seçin" : "Yeni bir sohbet başlatın"
               color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 15; font.weight: Font.DemiBold }
        Dugme { anchors.horizontalCenter: parent.horizontalCenter; yazi: "Yeni İleti"; simge: 0xF090C; onTiklandi: p.yeniIleti() }
    }

    // Hesap da telefon da yok: dürüst boş durum
    Column {
        visible: p.bos
        anchors.centerIn: parent
        width: Math.min(420, parent.width - 60)
        spacing: 14
        UygSimge { anchors.horizontalCenter: parent.horizontalCenter; ad: "angora-mesajlar"; boyut: 96 }
        Text { anchors.horizontalCenter: parent.horizontalCenter; text: "Mesajlar"; color: Tema.metin
               font.family: Tema.yazi; font.pixelSize: 22; font.weight: Font.Bold }
        Text {
            width: parent.width; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.Wrap
            text: "Mesajlaşmak için bir Matrix hesabı ekleyin ya da telefonunuzu Ayarlar → NitroDrop → Telefon'dan bağlayın."
            color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 13; lineHeight: 1.15
        }
        Text {
            width: parent.width; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.Wrap
            text: "Matrix iletileri uçtan uca şifrelidir. Telefon bağlıysa SMS'lerinizi de buradan gönderip alırsınız."
            color: Tema.metin3; font.family: Tema.yazi; font.pixelSize: 12
        }
        Row {
            anchors.horizontalCenter: parent.horizontalCenter
            spacing: 10
            topPadding: 6
            Dugme { yazi: "Telefon Bağla"; simge: 0xF0121; visible: Mesajlar.telefonUygulamasi
                    onTiklandi: Sistem.ayarlariAc("nitrodrop") }
            Dugme { yazi: "Hesap Ekle"; birincil: true; onTiklandi: Sistem.calistir(["angora-ayarlar", "hesaplar"]) }
        }
    }

    // ── Sohbet bilgileri ──────────────────────────────────────
    C.Popup {
        id: ayrinti
        modal: true; dim: true
        width: 380; padding: 22
        x: (parent.width - width) / 2; y: 60
        C.Overlay.modal: Rectangle { color: "#40000000" }
        background: Rectangle { radius: 12; color: Tema.koyu ? "#2C2C2E" : "#FFFFFF"; border.color: Tema.cizgi }
        contentItem: Column {
            spacing: 12
            Avatar { anchors.horizontalCenter: parent.horizontalCenter; boyut: 64; kaynak: p.s_bilgi.avatar || ""; harf: p.s_bilgi.harf || ""; grup: !!p.s_bilgi.grup }
            Text { width: parent.width; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.Wrap; text: p.s_bilgi.ad || ""
                   color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 17; font.weight: Font.Bold }
            Text { width: parent.width; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.Wrap; text: p.s_bilgi.altBaslik || ""
                   color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 12 }
            Rectangle {
                width: parent.width; height: sifreYazi.implicitHeight + 20; radius: 9
                color: Tema.saydam(p.s_bilgi.sifreli ? Tema.yesil : Tema.turuncu, 0.12)
                Row {
                    x: 10; y: 10; spacing: 8; width: parent.width - 20
                    Simge { kod: p.s_bilgi.sifreli ? 0xF0CCC : 0xF0028; boyut: 18; color: p.s_bilgi.sifreli ? Tema.yesil : Tema.turuncu }
                    Text {
                        id: sifreYazi; width: parent.width - 26; wrapMode: Text.Wrap
                        text: p.s_bilgi.sifreli
                              ? "Uçtan uca şifreli. Bu sürümde cihaz doğrulaması (emoji karşılaştırma) yok: iletiler, karşı tarafın doğrulanmamış cihazlarına da şifreli olarak gönderilir."
                              : "Bu sohbet şifreli değil; sunucu iletileri okuyabilir."
                        color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 12
                    }
                }
            }
            Text { width: parent.width; wrapMode: Text.Wrap; visible: !!p.s_bilgi.hesap; text: "Hesap: " + (p.s_bilgi.hesap || "")
                   color: Tema.metin3; font.family: Tema.yazi; font.pixelSize: 11 }
            Row {
                anchors.right: parent.right; spacing: 8
                Dugme { yazi: "Sohbetten Çık…"; tehlike: true; onTiklandi: { ayrinti.close(); p.cikSor(p.s_bilgi) } }
                Dugme { yazi: "Tamam"; birincil: true; onTiklandi: ayrinti.close() }
            }
        }
    }

    // Kaydedildi şeridi
    Rectangle {
        id: bilgiSeridi
        property string yol: ""
        function goster(m, y) { yazi.text = m; yol = y; opacity = 1; sure.restart() }
        anchors.horizontalCenter: parent.horizontalCenter; anchors.bottom: parent.bottom; anchors.bottomMargin: 72
        width: Math.min(parent.width - 40, sr.implicitWidth + 28); height: 36; radius: 18
        color: Tema.koyu ? "#3A3A3C" : "#FFFFFF"; border.color: Tema.cizgi
        opacity: 0; visible: opacity > 0
        Behavior on opacity { NumberAnimation { duration: 200 } }
        Timer { id: sure; interval: 4000; onTriggered: bilgiSeridi.opacity = 0 }
        Row {
            id: sr; anchors.centerIn: parent; spacing: 10
            Text { id: yazi; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 12; anchors.verticalCenter: parent.verticalCenter
                   elide: Text.ElideMiddle; width: Math.min(implicitWidth, 360) }
            Text { text: "Göster"; color: Tema.vurgu; font.family: Tema.yazi; font.pixelSize: 12; font.weight: Font.DemiBold
                   anchors.verticalCenter: parent.verticalCenter
                   MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                               onClicked: Sistem.calistir(["angora-dosyalar", bilgiSeridi.yol.substring(0, bilgiSeridi.yol.lastIndexOf("/"))]) } }
        }
    }

    TepkiSecici { id: tepki }
    AcilirMenu { id: menu }
    Iletisim { id: iletisim }
}
