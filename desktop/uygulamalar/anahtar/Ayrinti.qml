import QtQuick
import Angora

// Seçili öğenin ayrıntısı: parola, doğrulama kodu, güvenli not ya da Wi‑Fi ağı. Her satıra tıklayınca kopyalanır.
Kaydirma {
    id: a
    property var oge: null
    property var wifi: null
    property bool parolaAcik: false
    property string wifiSifresi: ""
    property string wifiHata: ""
    property bool wifiBekliyor: false
    bosluk: 28
    onOgeChanged: { parolaAcik = false; gosterilen = "" }
    onWifiChanged: { wifiSifresi = ""; wifiHata = ""; wifiBekliyor = false }
    property string gosterilen: ""
    readonly property var kod: oge && oge.totpVar && !oge.silindi ? (p.simdi, AnahtarZinciri.kod(oge.id)) : ({})

    Connections {
        target: AnahtarZinciri
        function onWifiSifre(uuid, sifre, hata) {
            if (!a.wifi || uuid !== a.wifi.uuid) return
            a.wifiBekliyor = false; a.wifiSifresi = sifre; a.wifiHata = hata
        }
    }

    component Etiket: Text { color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 12 }
    component Deger: Text { color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 13; elide: Text.ElideRight }
    // Kopyalanabilir satır: üzerine gelince "Kopyala" ipucu
    component KSatir: Item {
        id: ks
        property string etiket
        property string deger
        property bool cizgi: true
        property bool mono: false
        signal tiklandi
        default property alias sagEk: ekYer.data
        width: parent ? parent.width : 300; height: 50
        Rectangle { anchors.fill: parent; anchors.margins: 1; radius: 9; color: ksf.containsMouse ? Tema.uzerinde : "transparent" }
        Column {
            x: 14; anchors.verticalCenter: parent.verticalCenter; width: parent.width - 28 - ekYer.width; spacing: 2
            Etiket { text: ks.etiket }
            Deger { width: parent.width; text: ks.deger; font.family: ks.mono ? Tema.mono : Tema.yazi }
        }
        Row { id: ekYer; anchors.right: parent.right; anchors.rightMargin: 12; anchors.verticalCenter: parent.verticalCenter; spacing: 6
              Text { visible: ksf.containsMouse && ekYer.children.length <= 1; text: "Kopyala"; color: Tema.vurgu; font.family: Tema.yazi; font.pixelSize: 12
                     anchors.verticalCenter: parent.verticalCenter } }
        MouseArea { id: ksf; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; z: -1; onClicked: ks.tiklandi() }
        Rectangle { visible: ks.cizgi; height: 1; color: Tema.cizgi; anchors.bottom: parent.bottom; x: 14; width: parent.width - 28 }
    }

    // ── Öğe ───────────────────────────────────────────────────
    Column {
        visible: !!a.oge
        width: parent.width; spacing: 18

        Row {
            spacing: 14; width: parent.width
            Karo { oge: a.oge || ({}); boyut: 60; kod: a.oge && a.oge.tur === "not" ? 0xF039E : a.oge && a.oge.tur === "kod" ? 0xF09AF : 0 }
            Column {
                width: parent.width - 74; anchors.verticalCenter: parent.verticalCenter; spacing: 3
                Text { width: parent.width; elide: Text.ElideRight; text: a.oge ? a.oge.baslik : ""; color: Tema.metin
                       font.family: Tema.yazi; font.pixelSize: 22; font.weight: Font.Bold }
                Text { width: parent.width; elide: Text.ElideRight; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 12
                       text: !a.oge ? "" : a.oge.silindi ? "Silindi · " + p.kalanGun(a.oge) + " gün sonra kalıcı olarak silinecek"
                           : "Son değişiklik " + p.tarih(a.oge.degisme) }
            }
        }

        // Güvenlik önerisi
        Rectangle {
            visible: !!a.oge && !a.oge.silindi && (a.oge.sizinti > 0 || a.oge.tekrar > 1 || a.oge.zayif)
            width: parent.width; height: gk.height + 24; radius: 10
            readonly property color r: a.oge && a.oge.sizinti > 0 ? Tema.kirmizi : Tema.turuncu
            color: Tema.saydam(r, 0.12); border.color: Tema.saydam(r, 0.35)
            Row {
                id: gk; x: 12; y: 12; width: parent.width - 24; spacing: 10
                Simge { kod: a.oge && a.oge.sizinti > 0 ? 0xF0ECC : 0xF0028; boyut: 22; color: parent.parent.r }
                Column {
                    width: parent.width - 32 - (degDugme.visible ? degDugme.width + 10 : 0); spacing: 3
                    Text { width: parent.width; wrapMode: Text.WordWrap; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 13; font.weight: Font.DemiBold
                           text: !a.oge ? "" : a.oge.sizinti > 0 ? "Bu parola bir veri sızıntısında görüldü"
                               : a.oge.tekrar > 1 ? "Bu parola " + a.oge.tekrar + " yerde kullanılıyor" : "Zayıf parola" }
                    Text { width: parent.width; wrapMode: Text.WordWrap; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 12
                           text: !a.oge ? "" : a.oge.sizinti > 0 ? "Bu parola " + a.oge.sizinti.toLocaleString(Qt.locale("tr_TR"), "f", 0) + " kez sızdırılmış listelerde yer alıyor. Hemen değiştirin."
                               : a.oge.tekrar > 1 ? "Bir sitedeki sızıntı ötekileri de tehlikeye atar. Her site için ayrı parola kullanın."
                               : a.oge.neden + ". Uzun, rastgele bir parolayla değiştirin." }
                }
                Dugme { id: degDugme; visible: !!a.oge && a.oge.site !== ""; yazi: "Parolayı Değiştir"; anchors.verticalCenter: parent.verticalCenter
                        onTiklandi: Qt.openUrlExternally(a.oge.site.indexOf("://") > 0 ? a.oge.site : "https://" + a.oge.site) }
            }
        }

        Grup {
            visible: !!a.oge && a.oge.tur !== "not"
            KSatir {
                visible: !!a.oge && a.oge.kullanici !== ""
                etiket: "Kullanıcı adı"; deger: a.oge ? a.oge.kullanici : ""
                onTiklandi: AnahtarZinciri.kopyala(a.oge.id, "kullanici")
            }
            KSatir {
                id: parolaSatir
                visible: !!a.oge && a.oge.parolaVar
                etiket: "Parola"; mono: a.parolaAcik
                deger: a.parolaAcik ? a.gosterilen : (a.oge ? "•".repeat(Math.min(16, a.oge.parolaUzunluk)) : "")
                onTiklandi: AnahtarZinciri.kopyala(a.oge.id, "parola")
                SimgeDugme { kod: a.parolaAcik ? Tema.i.gizle : Tema.i.gozat; ipucu: a.parolaAcik ? "Gizle" : "Göster"; anchors.verticalCenter: parent.verticalCenter
                             onTiklandi: { a.gosterilen = a.parolaAcik ? "" : AnahtarZinciri.parola(a.oge.id); a.parolaAcik = !a.parolaAcik } }
                SimgeDugme { kod: 0xF018F; ipucu: "Parolayı Kopyala"; anchors.verticalCenter: parent.verticalCenter; onTiklandi: AnahtarZinciri.kopyala(a.oge.id, "parola") }
            }
            KSatir {
                visible: !!a.oge && a.oge.totpVar
                etiket: "Doğrulama kodu" + (a.oge && a.oge.veren && a.oge.veren !== a.oge.baslik ? " · " + a.oge.veren : "")
                deger: p.kodYaz(a.kod.kod || ""); mono: true
                onTiklandi: AnahtarZinciri.kopyala(a.oge.id, "kod")
                Text { text: Math.ceil(a.kod.kalan || 0) + " sn"; color: (a.kod.kalan || 0) <= 5 ? Tema.kirmizi : Tema.metin3; font.family: Tema.yazi; font.pixelSize: 11
                       anchors.verticalCenter: parent.verticalCenter }
                KodHalkasi { boyut: 20; kalan: a.kod.kalan || 0; periyot: a.kod.periyot || 30; anchors.verticalCenter: parent.verticalCenter }
            }
            KSatir {
                visible: !!a.oge && a.oge.site !== ""
                etiket: "Web sitesi"; deger: a.oge ? a.oge.site : ""
                onTiklandi: AnahtarZinciri.kopyala(a.oge.id, "site")
                SimgeDugme { kod: 0xF03CC; ipucu: "Web Sitesini Aç"; anchors.verticalCenter: parent.verticalCenter
                             onTiklandi: Qt.openUrlExternally(a.oge.site.indexOf("://") > 0 ? a.oge.site : "https://" + a.oge.site) }
            }
            Item {    // Kod ekle
                visible: !!a.oge && !a.oge.totpVar && !a.oge.silindi
                width: parent.width; height: 44
                Row { x: 14; anchors.verticalCenter: parent.verticalCenter; spacing: 8
                    Simge { kod: 0xF09AF; boyut: 16; color: Tema.vurgu; anchors.verticalCenter: parent.verticalCenter }
                    Text { text: "Doğrulama Kodu Ekle…"; color: Tema.vurgu; font.family: Tema.yazi; font.pixelSize: 13; anchors.verticalCenter: parent.verticalCenter } }
                MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: kodEkle.ac(a.oge.id) }
            }
        }

        // Not
        Column {
            visible: !!a.oge && a.oge.not !== ""
            width: parent.width; spacing: 6
            Etiket { text: a.oge && a.oge.tur === "not" ? "" : "Not"; visible: text !== ""; leftPadding: 4 }
            Rectangle {
                width: parent.width; height: notMetin.height + 28; radius: 10; color: Tema.yuzey; border.color: Tema.cizgi
                TextEdit {
                    id: notMetin; x: 14; y: 14; width: parent.width - 28
                    text: a.oge ? a.oge.not : ""; readOnly: true; selectByMouse: true; wrapMode: TextEdit.Wrap
                    color: Tema.metin; selectionColor: Tema.secim; selectedTextColor: "white"
                    font.family: Tema.yazi; font.pixelSize: 13
                }
            }
        }

        Text {
            visible: !!a.oge && a.oge.tur === "parola" && a.oge.parolaDegisme > 0
            text: a.oge ? "Oluşturma: " + p.tarih(a.oge.olusturma) + (a.oge.parolaDegisme - a.oge.olusturma > 60 ? "   ·   Parola değişikliği: " + p.tarih(a.oge.parolaDegisme) : "") : ""
            color: Tema.metin3; font.family: Tema.yazi; font.pixelSize: 11; leftPadding: 4
        }

        Row {
            spacing: 8
            Dugme { visible: !!a.oge && !a.oge.silindi; yazi: "Düzenle"; simge: Tema.i.duzenle; onTiklandi: duzenle.ac(a.oge.tur, a.oge) }
            Dugme { visible: !!a.oge && a.oge.totpVar && !a.oge.silindi && a.oge.tur !== "kod"; yazi: "Kodu Kaldır"
                    onTiklandi: iletisim.soru("Doğrulama kodu kaldırılsın mı?", "Bu siteye girerken kodu başka bir yerden almanız gerekir.", "Kaldır",
                                              function () { AnahtarZinciri.kodKaldir(a.oge.id) }, { tehlike: true }) }
            Dugme { visible: !!a.oge && !!a.oge.silindi; yazi: "Geri Al"; birincil: true; onTiklandi: AnahtarZinciri.geriAl(a.oge.id) }
            Dugme { visible: !!a.oge; yazi: a.oge && a.oge.silindi ? "Kalıcı Olarak Sil…" : "Sil…"; tehlike: true; onTiklandi: p.silIste(a.oge) }
        }
    }

    // ── Wi‑Fi ─────────────────────────────────────────────────
    Column {
        visible: !!a.wifi
        width: parent.width; spacing: 18
        Row {
            spacing: 14
            Karo { boyut: 60; kod: a.wifi && a.wifi.sifreli ? 0xF16BF : Tema.i.wifi; oge: ({ renk: "#34C759" }) }
            Column {
                anchors.verticalCenter: parent.verticalCenter; spacing: 3
                Text { text: a.wifi ? a.wifi.ssid : ""; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 22; font.weight: Font.Bold }
                Text { text: a.wifi && a.wifi.son ? "Son bağlantı " + p.tarih(a.wifi.son) : "Wi‑Fi ağı"; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 12 }
            }
        }
        Grup {
            KSatir { etiket: "Ağ adı"; deger: a.wifi ? a.wifi.ssid : ""; onTiklandi: AnahtarZinciri.panoya(a.wifi.ssid, false) }
            KSatir { etiket: "Güvenlik"; deger: a.wifi ? a.wifi.guvenlik : ""; onTiklandi: AnahtarZinciri.panoya(a.wifi.guvenlik, false); cizgi: !!a.wifi && a.wifi.sifreli }
            KSatir {
                visible: !!a.wifi && a.wifi.sifreli
                etiket: "Şifre"; cizgi: false; mono: a.wifiSifresi !== ""
                deger: a.wifiBekliyor ? "Okunuyor…" : a.wifiSifresi !== "" ? a.wifiSifresi : a.wifi && a.wifi.kurumsal ? "Kurumsal ağ: kullanıcı adı ve parolayla girilir" : "••••••••••"
                onTiklandi: {
                    if (a.wifiSifresi) AnahtarZinciri.panoya(a.wifiSifresi, true)
                    else if (a.wifi && !a.wifi.kurumsal) { a.wifiBekliyor = true; AnahtarZinciri.wifiSifreAl(a.wifi.uuid) }
                }
                SimgeDugme { visible: !!a.wifi && !a.wifi.kurumsal; kod: a.wifiSifresi ? Tema.i.gizle : Tema.i.gozat; ipucu: a.wifiSifresi ? "Gizle" : "Göster"; anchors.verticalCenter: parent.verticalCenter
                             onTiklandi: { if (a.wifiSifresi) a.wifiSifresi = ""; else { a.wifiBekliyor = true; a.wifiHata = ""; AnahtarZinciri.wifiSifreAl(a.wifi.uuid) } } }
                SimgeDugme { visible: a.wifiSifresi !== ""; kod: 0xF018F; ipucu: "Şifreyi Kopyala"; anchors.verticalCenter: parent.verticalCenter
                             onTiklandi: { AnahtarZinciri.panoya(a.wifiSifresi, true); p.toast("Wi‑Fi şifresi kopyalandı", AnahtarZinciri.panoSuresi + " saniye sonra panodan silinecek.") } }
            }
        }
        Text { visible: a.wifiHata !== ""; text: a.wifiHata; color: Tema.turuncu; font.family: Tema.yazi; font.pixelSize: 12; width: parent.width; wrapMode: Text.WordWrap; leftPadding: 4 }
        Text { visible: !!a.wifi && a.wifi.sifreli && !a.wifi.kurumsal; width: parent.width; wrapMode: Text.WordWrap; leftPadding: 4
               color: Tema.metin3; font.family: Tema.yazi; font.pixelSize: 11
               text: "Wi‑Fi şifreleri bilgisayarın ağ ayarlarında saklanır; göstermek için yönetici onayı istenebilir." }
    }
}
