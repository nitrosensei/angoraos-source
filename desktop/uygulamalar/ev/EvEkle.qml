import QtQuick
import QtQuick.Controls.Basic as C
import Angora
import AngoraHesap

// Ev bağlama tabakası. Akış: bulunan Home Assistant → "Bağlan" → HA'nın kendi giriş sayfası tarayıcıda → bitti.
// Adresi elle yazmak ve erişim koduyla bağlanmak yalnız "Adresi kendim gireceğim" bağlantısının arkasında.
C.Popup {
    id: e
    property string adim: "liste"          // liste | adres | kod | bekliyor
    property string hata: ""
    property string adres: ""
    property bool deneniyor: false

    function ac(baslangic) { hata = ""; deneniyor = false; adim = baslangic || "liste"; if (adim === "liste") Ev.kesfet(); open() }
    function baglan(url) { hata = ""; adres = url; adim = "bekliyor"; if (!opened) open(); Ev.tarayicidaGiris(url) }

    Connections {
        target: Ev
        function onGirisDegisti() {
            var g = Ev.giris.durum
            if (g === "hazirlaniyor" || g === "tarayici" || g === "aliniyor") { if (e.adim !== "kod") e.adim = "bekliyor"; if (!e.opened) e.open() }
            else if (g === "tamam") { e.deneniyor = false; e.close() }
            else if (g === "hata") { e.deneniyor = false; e.hata = Ev.giris.ileti; if (e.adim === "bekliyor") e.adim = e.adres && kesifteYok(e.adres) ? "adres" : "liste" }
        }
        function onAdresSonuc(basari, ileti, url) {
            if (!e.opened || e.adim !== "adres") return
            e.deneniyor = false
            if (basari) e.baglan(url); else e.hata = ileti
        }
    }
    function kesifteYok(url) { for (var i = 0; i < Ev.kesifler.length; i++) if (Ev.kesifler[i].url === url) return false; return true }
    onClosed: { if (Ev.giris.durum === "hazirlaniyor" || Ev.giris.durum === "tarayici") Ev.girisIptal() }

    modal: true; dim: true
    width: 460; padding: 26
    x: parent ? (parent.width - width) / 2 : 0
    y: parent ? Math.max(30, (parent.height - height) / 2 - 20) : 60
    closePolicy: C.Popup.CloseOnEscape
    C.Overlay.modal: Rectangle { color: Tema.koyu ? "#70000000" : "#40000000" }
    enter: Transition { NumberAnimation { property: "opacity"; from: 0; to: 1; duration: 150 }
                        NumberAnimation { property: "scale"; from: 0.96; to: 1; duration: 180; easing.type: Easing.OutCubic } }
    background: Rectangle { radius: 18; color: Tema.koyu ? "#2C2C2E" : "#FFFFFF"; border.color: Tema.cizgi }

    component Baglanti: Text {
        signal tiklandi
        color: Tema.vurgu; font.family: Tema.yazi; font.pixelSize: 13
        MouseArea { anchors.fill: parent; anchors.margins: -4; cursorShape: Qt.PointingHandCursor; onClicked: parent.tiklandi() }
    }
    component Aciklama: Text { width: parent ? parent.width : 300; wrapMode: Text.WordWrap; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 13; lineHeight: 1.15 }

    contentItem: Column {
        spacing: 14

        // ── Bulunan evler ─────────────────────────────────────
        Column {
            visible: e.adim === "liste"
            width: parent.width; spacing: 14
            Text { text: "Ev Ekle"; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 19; font.weight: Font.Bold }
            Aciklama { text: Ev.kesifler.length ? "Ağınızda şu Home Assistant bulundu. Bağlan'a basın; açılan sayfada Home Assistant kullanıcı adınız ve parolanızla giriş yapın."
                                                : Ev.kesfediyor ? "Ağınızda Home Assistant aranıyor…"
                                                                : "Bu ağda Home Assistant bulunamadı. Home Assistant'ın açık olduğundan ve bilgisayarın aynı ağda olduğundan emin olun." }
            Repeater {
                model: Ev.kesifler
                Rectangle {
                    required property var modelData
                    width: parent.width; height: 60; radius: 12
                    color: Tema.koyu ? "#3A3A3C" : "#F2F2F5"
                    Rectangle { id: hs; x: 12; anchors.verticalCenter: parent.verticalCenter; width: 36; height: 36; radius: 10; color: "#18BCF2"
                                Image { anchors.centerIn: parent; source: Ev.haLogoBeyaz; width: 22; height: 22; sourceSize.width: 44; sourceSize.height: 44 } }
                    Column { anchors.left: hs.right; anchors.leftMargin: 12; anchors.right: bd.left; anchors.rightMargin: 10; anchors.verticalCenter: parent.verticalCenter
                        Text { width: parent.width; elide: Text.ElideRight; text: modelData.ad; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 14; font.weight: Font.DemiBold }
                        Text { width: parent.width; elide: Text.ElideRight; text: modelData.kayitli ? "Zaten bağlı" : modelData.url.replace(/^https?:\/\//, "")
                               color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 12 } }
                    Dugme { id: bd; anchors.right: parent.right; anchors.rightMargin: 12; anchors.verticalCenter: parent.verticalCenter
                            yazi: "Bağlan"; birincil: true; etkin: !modelData.kayitli; onTiklandi: e.baglan(modelData.url) }
                }
            }
            Row {
                visible: Ev.kesfediyor
                spacing: 8
                Donen { boyut: 16; color: Tema.metin2 }
                Text { text: "Aranıyor…"; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 13 }
            }
            Text { visible: e.hata !== ""; width: parent.width; wrapMode: Text.WordWrap; text: e.hata; color: Tema.kirmizi; font.family: Tema.yazi; font.pixelSize: 13 }
            Item {
                width: parent.width; height: 30
                Row {
                    anchors.left: parent.left; anchors.verticalCenter: parent.verticalCenter; spacing: 16
                    Baglanti { text: "Adresi kendim gireceğim"; onTiklandi: { e.hata = ""; e.adim = "adres"; Qt.callLater(adresAlani.forceActiveFocus) } }
                    Baglanti { visible: !Ev.kesfediyor; text: "Yeniden ara"; onTiklandi: Ev.kesfet() }
                }
                Dugme { anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; yazi: "Vazgeç"; onTiklandi: e.close() }
            }
        }

        // ── Adresi elle yaz ───────────────────────────────────
        Column {
            visible: e.adim === "adres"
            width: parent.width; spacing: 14
            Text { text: "Home Assistant adresi"; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 19; font.weight: Font.Bold }
            Aciklama { text: "Home Assistant'ı tarayıcıda açarken kullandığınız adresi yazın. Evin dışından bağlanıyorsanız uzaktan erişim adresinizi de yazabilirsiniz." }
            Alan { id: adresAlani; width: parent.width; placeholderText: "homeassistant.local"; simge: Ev.ik.web
                   onAccepted: bagla.tiklandi() }
            Text { visible: e.hata !== ""; width: parent.width; wrapMode: Text.WordWrap; text: e.hata; color: Tema.kirmizi; font.family: Tema.yazi; font.pixelSize: 13 }
            Item {
                width: parent.width; height: 30
                Baglanti { anchors.left: parent.left; anchors.verticalCenter: parent.verticalCenter; text: "Erişim koduyla bağlan"
                           onTiklandi: { e.hata = ""; e.adim = "kod"; Qt.callLater(kodAlani.forceActiveFocus) } }
                Row {
                    anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; spacing: 8
                    Donen { visible: e.deneniyor; boyut: 16; color: Tema.metin2; anchors.verticalCenter: parent.verticalCenter }
                    Dugme { yazi: "Geri"; onTiklandi: { e.hata = ""; e.adim = "liste" } }
                    Dugme { id: bagla; yazi: "Bağlan"; birincil: true; etkin: adresAlani.text.trim() !== "" && !e.deneniyor
                            onTiklandi: { e.hata = ""; e.deneniyor = true; Ev.adresDene(adresAlani.text) } }
                }
            }
        }

        // ── Erişim kodu (gelişmiş) ───────────────────────────
        Column {
            visible: e.adim === "kod"
            width: parent.width; spacing: 14
            Text { text: "Erişim koduyla bağlan"; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 19; font.weight: Font.Bold }
            Aciklama { text: "Home Assistant'ta profil sayfanızın Güvenlik bölümünden yeni bir erişim kodu oluşturun ve buraya yapıştırın." }
            Alan { id: kodAdres; width: parent.width; placeholderText: "homeassistant.local"; simge: Ev.ik.web; text: adresAlani.text }
            Alan { id: kodAlani; width: parent.width; placeholderText: "Home Assistant'tan aldığınız erişim kodunu yapıştırın"; simge: Ev.ik.anahtar
                   echoMode: TextInput.Password; onAccepted: kodBagla.tiklandi() }
            Text { visible: e.hata !== ""; width: parent.width; wrapMode: Text.WordWrap; text: e.hata; color: Tema.kirmizi; font.family: Tema.yazi; font.pixelSize: 13 }
            Row {
                anchors.right: parent.right; spacing: 8
                Donen { visible: Ev.giris.durum === "aliniyor"; boyut: 16; color: Tema.metin2; anchors.verticalCenter: parent.verticalCenter }
                Dugme { yazi: "Geri"; onTiklandi: { e.hata = ""; e.adim = "adres" } }
                Dugme { id: kodBagla; yazi: "Bağlan"; birincil: true; etkin: kodAdres.text.trim() !== "" && kodAlani.text.trim() !== "" && Ev.giris.durum !== "aliniyor"
                        onTiklandi: { e.hata = ""; e.adres = kodAdres.text; Ev.belirtecleGiris(kodAdres.text, kodAlani.text) } }
            }
        }

        // ── Tarayıcıda giriş bekleniyor ──────────────────────
        Column {
            visible: e.adim === "bekliyor"
            width: parent.width; spacing: 14
            Item { width: 1; height: 4 }
            Donen { anchors.horizontalCenter: parent.horizontalCenter; boyut: 34; color: Tema.metin2 }
            Text { anchors.horizontalCenter: parent.horizontalCenter; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 17; font.weight: Font.Bold
                   text: Ev.giris.durum === "aliniyor" ? "Bağlanıyor…" : "Home Assistant'ta giriş yapın" }
            Aciklama { horizontalAlignment: Text.AlignHCenter
                       text: Ev.giris.durum === "aliniyor" ? "Neredeyse bitti."
                             : Ev.giris.durum === "hazirlaniyor" ? "Giriş sayfası açılıyor…"
                             : "Tarayıcınızda Home Assistant'ın giriş sayfası açıldı. Giriş yaptıktan sonra Ev kendiliğinden bağlanacak." }
            Row {
                anchors.horizontalCenter: parent.horizontalCenter; spacing: 8
                Dugme { visible: Ev.giris.durum === "tarayici"; yazi: "Sayfayı Yeniden Aç"; onTiklandi: Ev.tarayiciyiYenidenAc() }
                Dugme { yazi: "Vazgeç"; onTiklandi: { Ev.girisIptal(); e.close() } }
            }
        }
    }
}
