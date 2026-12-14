import QtQuick
import Angora

// Akış servisi sayfası (Spotify, YouTube Music, Deezer, …): bağlantı durumu, sayılar, çalma listeleri, sanatçılar, albümler.
Kaydirma {
    id: s
    property var ana
    property string kimlik: ""
    readonly property var v: (Muzik.servisler, Muzik.servis(kimlik))
    readonly property bool bagli: v.durum === "bagli"
    readonly property int kolon: Math.max(2, Math.floor((width - 56 + 20) / (156 + 20)))
    bosluk: 28
    function sayi(n) { return Number(n || 0).toLocaleString(Qt.locale("tr_TR"), "f", 0) }
    function ac(o) { if (s.kimlik === "youtube") s.ana.webAc(o.url || ""); else Muzik.disAc(o.uri || "", o.url || "") }
    function ne_zaman(t) {
        if (!t) return ""
        var dk = Math.round((Date.now() / 1000 - t) / 60)
        return dk < 1 ? "az önce" : dk < 60 ? dk + " dakika önce" : dk < 1440 ? Math.round(dk / 60) + " saat önce" : Math.round(dk / 1440) + " gün önce"
    }

    component BeyazDugme: Rectangle {
        id: bd
        property string yazi
        property bool dolu: true
        signal tiklandi
        implicitWidth: bt.implicitWidth + 34; implicitHeight: 32; radius: 16
        color: dolu ? (bma.pressed ? "#DDFFFFFF" : "white") : (bma.containsMouse ? "#40FFFFFF" : "#2EFFFFFF")
        Text { id: bt; anchors.centerIn: parent; text: bd.yazi; color: bd.dolu ? "#111111" : "white"; font.family: Tema.yazi
               font.pixelSize: 13; font.weight: Font.DemiBold }
        MouseArea { id: bma; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: bd.tiklandi() }
    }
    component Bolum: Text { color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 18; font.weight: Font.Bold }

    Column {
        width: parent.width; spacing: 26

        // ── Kahraman kartı ─────────────────────────────────────
        Rectangle {
            width: parent.width; height: 168; radius: 16; clip: true
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop { position: 0; color: Qt.darker(s.v.renk || "#333333", 1.25) }
                GradientStop { position: 1; color: Qt.darker(s.v.renk || "#333333", 2.4) }
            }
            Image { x: parent.width - 220; y: -40; width: 300; height: 300; source: s.v.logo || ""; opacity: 0.12
                    sourceSize.width: 300; sourceSize.height: 300; smooth: true }
            Row {
                x: 28; anchors.verticalCenter: parent.verticalCenter; spacing: 20
                Image { width: 76; height: 76; source: s.v.logo || ""; sourceSize.width: 152; sourceSize.height: 152; smooth: true
                        anchors.verticalCenter: parent.verticalCenter }
                Column {
                    anchors.verticalCenter: parent.verticalCenter; spacing: 4
                    Text { text: s.v.ad || ""; color: "white"; font.family: Tema.yazi; font.pixelSize: 28; font.weight: Font.Bold }
                    Text { text: s.bagli ? ((s.v.hesap || {}).ad || "") + ((s.v.hesap || {}).ayrinti ? "  ·  " + s.v.hesap.ayrinti : "") : (s.v.aciklama || "")
                           color: "#E0FFFFFF"; font.family: Tema.yazi; font.pixelSize: 14 }
                    Item { width: 1; height: 10 }
                    Row {
                        spacing: 10
                        BeyazDugme { visible: (s.v.durum === "hazir" || s.v.durum === "hata") && s.kimlik !== "deezer"
                                     yazi: (s.v.ad || "") + " ile Giriş Yap"
                                     onTiklandi: { Muzik.servisBaglan(s.kimlik, ""); if (s.kimlik === "youtube") s.ana.webAc("giris") } }
                        BeyazDugme { visible: s.v.durum === "baglaniyor" && s.kimlik === "spotify"; yazi: "Vazgeç"; dolu: false
                                     onTiklandi: Muzik.servisIptal(s.kimlik) }
                        BeyazDugme { visible: s.kimlik === "spotify" && (s.bagli || s.v.durum === "yerel"); yazi: "Spotify'ı Aç"
                                     onTiklandi: Muzik.disAc("spotify:", "https://open.spotify.com") }
                        BeyazDugme { visible: s.kimlik === "youtube" && s.bagli; yazi: "Oynatıcıyı Aç"; onTiklandi: s.ana.webAc("") }
                        BeyazDugme { visible: s.kimlik === "deezer" && s.bagli; yazi: "Deezer'ı Aç"; onTiklandi: Muzik.disAc("", s.v.uygulama || "") }
                        BeyazDugme { visible: s.bagli; yazi: "Yenile"; dolu: false; onTiklandi: Muzik.servisYenile(s.kimlik) }
                        BeyazDugme { visible: s.bagli; yazi: s.kimlik === "deezer" ? "Profili Kaldır" : "Çıkış Yap"; dolu: false
                                     onTiklandi: s.ana.iletisim.soru(s.kimlik === "deezer" ? "Deezer profili kaldırılsın mı?" : (s.v.ad || "") + " hesabından çıkılsın mı?",
                                                                    "Hesabınız ve listeleriniz etkilenmez; yalnızca bu bilgisayardaki oturum kapanır.",
                                                                    s.kimlik === "deezer" ? "Kaldır" : "Çıkış Yap", function () { Muzik.servisKes(s.kimlik) }, { tehlike: true }) }
                    }
                }
            }
            // Hesap resmi
            Kapak { visible: s.bagli && !!(s.v.hesap || {}).resim; anchors.right: parent.right; anchors.rightMargin: 28; anchors.verticalCenter: parent.verticalCenter
                    width: 72; height: 72; yuvarlak: true; kaynak: (s.v.hesap || {}).resim || ""; simge: 0xF0B55 }
        }

        // ── Durum kartları ─────────────────────────────────────
        // Bu bilgisayardaki Spotify uygulaması (API gerekmez: prefs + MPRIS)
        Rectangle {
            readonly property var yb: s.v.yerel || ({})
            visible: s.kimlik === "spotify" && (!!yb.kullanici || !!yb.calan)
            width: parent.width; height: 76; radius: 12; color: Tema.yuzey; border.color: Tema.cizgi
            Kapak { id: yk; x: 14; anchors.verticalCenter: parent.verticalCenter; width: 48; height: 48; yaricap: 6
                    kaynak: parent.yb.calan ? parent.yb.calan.resim : ""; simge: 0xF04C7 }
            Column {
                anchors.left: yk.right; anchors.leftMargin: 14; anchors.right: parent.right; anchors.rightMargin: 18
                anchors.verticalCenter: parent.verticalCenter; spacing: 3
                Text { color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 11; font.weight: Font.DemiBold; font.letterSpacing: 0.4
                       text: parent.parent.yb.calan ? (parent.parent.yb.calan.durum === "Playing" ? "SPOTIFY'DA ÇALIYOR" : "SPOTIFY'DA DURAKLATILDI")
                                                   : "BU BİLGİSAYARDAKİ SPOTIFY" }
                Text { width: parent.width; elide: Text.ElideRight; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 14; font.weight: Font.DemiBold
                       text: parent.parent.yb.calan ? parent.parent.yb.calan.baslik : "Oturum açık: " + parent.parent.yb.kullanici }
                Text { width: parent.width; elide: Text.ElideRight; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 12
                       visible: text !== ""
                       text: parent.parent.yb.calan ? [parent.parent.yb.calan.sanatci, parent.parent.yb.calan.album].filter(function (x) { return x }).join(" — ")
                                                   + (parent.parent.yb.kullanici ? "  ·  " + parent.parent.yb.kullanici : "") : "" }
            }
        }

        BilgiKarti {
            visible: s.v.durum === "hazir" && s.kimlik === "spotify"
            width: parent.width
            simge: 0xF0341
            baslik: "Gizliliğiniz"
            metin: "Giriş Spotify'ın kendi sayfasında yapılır; parolanız Müzik'e gelmez. Müzik hesabınızda hiçbir şeyi değiştirmez, yalnızca müziklerinizi gösterir."
        }
        BilgiKarti {
            visible: s.v.durum === "baglaniyor" && s.kimlik === "spotify"
            width: parent.width
            simge: 0xF0339
            baslik: "Tarayıcıda girişi tamamlayın"
            metin: "Açılan sayfada Spotify hesabınızla giriş yapın, ardından Müzik'e dönün."
        }
        BilgiKarti {
            visible: s.v.durum === "hazir" && s.kimlik === "youtube"
            width: parent.width
            simge: 0xF0341
            baslik: "Gizliliğiniz"
            metin: "Giriş YouTube'un kendi sayfasında yapılır ve oturumunuz yalnızca bu bilgisayarda, Müzik'in içinde kalır. Çıkış yaptığınızda tümüyle silinir."
        }
        BilgiKarti {
            visible: !!s.v.hata && s.v.durum !== "baglaniyor"
            width: parent.width
            simge: 0xF05D6; renk: Tema.kirmizi
            baslik: s.bagli ? "Güncellenemedi" : "Giriş yapılamadı"
            metin: s.v.hata || ""
        }
        // Deezer: herkese açık profil bağlantısı
        Rectangle {
            visible: s.v.kimlik === "deezer" && (s.v.durum === "hazir" || s.v.durum === "baglaniyor")
            width: parent.width; height: dz.height + 36; radius: 12; color: Tema.yuzey; border.color: Tema.cizgi
            Column {
                id: dz
                x: 20; y: 18; width: parent.width - 40; spacing: 10
                Text { text: "Deezer profilinizi gösterin"; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 15; font.weight: Font.DemiBold }
                Text { width: parent.width; wrapMode: Text.WordWrap; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 13
                       text: "Deezer'da profilinizi açın, adres çubuğundaki bağlantıyı (deezer.com/profile/…) kopyalayıp buraya yapıştırın. Yalnızca herkese açık listeleriniz ve favorileriniz okunur; giriş gerekmez." }
                Row {
                    spacing: 8
                    Alan { id: dzAlan; width: Math.min(420, dz.width - 120); placeholderText: "https://www.deezer.com/profile/123456789"
                           onAccepted: Muzik.servisBaglan("deezer", text) }
                    Dugme { yazi: s.v.durum === "baglaniyor" ? "Yükleniyor…" : "Göster"; birincil: true; etkin: dzAlan.text.length > 2 && s.v.durum !== "baglaniyor"
                            onTiklandi: Muzik.servisBaglan("deezer", dzAlan.text) }
                }
            }
        }

        // ── Bağlıyken ─────────────────────────────────────────
        Grid {
            visible: s.bagli && (s.v.sayilar || []).length > 0
            width: parent.width; columns: Math.min((s.v.sayilar || []).length, width > 760 ? 4 : 2); columnSpacing: 14; rowSpacing: 14
            Repeater {
                model: s.v.sayilar || []
                Rectangle {
                    required property var modelData
                    required property int index
                    width: (parent.width - (parent.columns - 1) * 14) / parent.columns; height: 92; radius: 12
                    color: Tema.yuzey; border.color: Tema.cizgi
                    Column {
                        x: 18; anchors.verticalCenter: parent.verticalCenter; spacing: 2
                        Text { text: s.sayi(modelData.deger); color: index === 0 ? s.v.renk === "#000000" ? Tema.metin : (s.v.renk || Tema.metin) : Tema.metin
                               font.family: Tema.yazi; font.pixelSize: 30; font.weight: Font.Bold; font.features: { "tnum": 1 } }
                        Text { text: modelData.ad; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 12 }
                    }
                }
            }
        }
        // Beğenilenler: geniş kart
        Rectangle {
            visible: s.bagli && !!(s.v.ozelListe || {}).ad
            width: parent.width; height: 78; radius: 12; clip: true
            gradient: Gradient { orientation: Gradient.Horizontal
                GradientStop { position: 0; color: s.v.kimlik === "spotify" ? "#4B2BD8" : Qt.darker(s.v.renk || "#555555", 1.1) }
                GradientStop { position: 1; color: s.v.kimlik === "spotify" ? "#8FB4E8" : Qt.lighter(s.v.renk || "#555555", 1.35) } }
            Row {
                x: 18; anchors.verticalCenter: parent.verticalCenter; spacing: 14
                Simge { kod: 0xF02D1; boyut: 30; color: "white"; anchors.verticalCenter: parent.verticalCenter }
                Column { anchors.verticalCenter: parent.verticalCenter
                    Text { text: (s.v.ozelListe || {}).ad || ""; color: "white"; font.family: Tema.yazi; font.pixelSize: 16; font.weight: Font.Bold }
                    Text { text: s.sayi((s.v.ozelListe || {}).sayi) + " şarkı"; color: "#E6FFFFFF"; font.family: Tema.yazi; font.pixelSize: 12 } }
            }
            Simge { anchors.right: parent.right; anchors.rightMargin: 20; anchors.verticalCenter: parent.verticalCenter; kod: 0xF03CC; boyut: 18; color: "white" }
            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: s.ac(s.v.ozelListe) }
        }
        Column {
            visible: s.bagli && (s.v.listeler || []).length > 0
            width: parent.width; spacing: 12
            Bolum { text: "Çalma Listeleri" }
            Grid {
                width: parent.width; columns: s.kolon; columnSpacing: 20; rowSpacing: 18
                Repeater {
                    model: s.v.listeler || []
                    AlbumKarti { required property var modelData
                                 width: (parent.width - (s.kolon - 1) * 20) / s.kolon
                                 ana: s.ana; calinir: false; kaynak: modelData.resim || ""; baslik: modelData.ad; simge: 0xF0CB8
                                 altyazi: modelData.sayi >= 0 ? s.sayi(modelData.sayi) + " şarkı" : (modelData.altyazi || "")
                                 onAcildi: s.ac(modelData); onMenu: s.ac(modelData) }
                }
            }
        }
        Column {
            visible: s.bagli && (s.v.sanatcilar || []).length > 0
            width: parent.width; spacing: 12
            Bolum { text: "Takip Edilen Sanatçılar" }
            Grid {
                width: parent.width; columns: s.kolon + 1; columnSpacing: 20; rowSpacing: 14
                Repeater {
                    model: (s.v.sanatcilar || []).slice(0, (s.kolon + 1) * 2)
                    AlbumKarti { required property var modelData
                                 width: (parent.width - s.kolon * 20) / (s.kolon + 1)
                                 ana: s.ana; yuvarlak: true; kaynak: modelData.resim || ""; baslik: modelData.ad; simge: 0xF0803
                                 onAcildi: s.ac(modelData) }
                }
            }
        }
        Column {
            visible: s.bagli && (s.v.albumler || []).length > 0
            width: parent.width; spacing: 12
            Bolum { text: "Kaydedilen Albümler" }
            Grid {
                width: parent.width; columns: s.kolon; columnSpacing: 20; rowSpacing: 18
                Repeater {
                    model: (s.v.albumler || []).slice(0, s.kolon * 2)
                    AlbumKarti { required property var modelData
                                 width: (parent.width - (s.kolon - 1) * 20) / s.kolon
                                 ana: s.ana; calinir: false; kaynak: modelData.resim || ""; baslik: modelData.ad; altyazi: modelData.sanatci || ""
                                 onAcildi: s.ac(modelData); onMenu: s.ac(modelData) }
                }
            }
        }
        Text { visible: s.bagli && !!s.v.guncelleme; text: "Son güncelleme: " + s.ne_zaman(s.v.guncelleme)
               color: Tema.metin3; font.family: Tema.yazi; font.pixelSize: 11 }
    }
}
