import QtQuick
import QtQuick.Window
import org.kde.layershell as LS
import Angora

// Menü çubuğu: logo menüsü, etkin uygulama, durum simgeleri, saat. Her ekranda bir tane (Kabuk: Instantiator);
// etkin olmayan ekrandaki çubuk macOS gibi soluk görünür, tıklanınca o ekran etkin olur ve paneller orada açılır.
Window {
    id: w
    property string ekranAd: ""
    readonly property bool etkin: ekranAd === kabuk.etkinEkranAd
    screen: kabuk.ekran(ekranAd)
    visible: true
    color: "transparent"
    height: kabuk.ustYukseklik
    title: "Angora Menü Çubuğu"
    LS.Window.layer: LS.Window.LayerTop
    LS.Window.anchors: LS.Window.AnchorTop | LS.Window.AnchorLeft | LS.Window.AnchorRight
    LS.Window.exclusionZone: kabuk.ustYukseklik
    LS.Window.keyboardInteractivity: LS.Window.KeyboardInteractivityNone
    LS.Window.scope: "angora-ustcubuk"

    property date simdi: new Date()
    Timer { interval: 1000; running: true; repeat: true; onTriggered: w.simdi = new Date() }

    readonly property color yaziRenk: Tema.koyu ? "#F5F5F7" : "#1D1D1F"

    // Buzlu cam: menü çubuğunun arkası KWin'de bulanıklaşır (tüm pencere)
    Bulanik { id: ubul; pencere: w }
    Rectangle {
        anchors.fill: parent
        color: Tema.koyu ? (w.etkin ? (ubul.var_ ? "#8C161618" : "#B3161618") : "#73161618")
                         : (w.etkin ? (ubul.var_ ? "#A6F2F2F4" : "#C8F2F2F4") : "#80F2F2F4")
        Behavior on color { ColorAnimation { duration: 200 } }
        Rectangle { width: parent.width; height: 1; anchors.bottom: parent.bottom; color: Tema.koyu ? "#20FFFFFF" : "#14000000" }
    }

    // Menü açıkken çubuğun boş yerine tıklamak menüyü kapatır (o sırada katman çubuğu örtmez)
    MouseArea { anchors.fill: parent; onPressed: if (kabuk.panel !== "") kabuk.kapat() }

    component Oge: Rectangle {
        id: o
        property string panelAdi
        default property alias ic: icYer.data
        signal tik
        // Sesli Anlatım: simge yalnız öğelerin de anlamlı adı olsun
        property string ad: ""
        Accessible.role: Accessible.Button
        Accessible.name: o.ad
        Accessible.onPressAction: { var p = o.mapToItem(null, 0, 0); kabuk.ekranSec(w.ekranAd); if (o.panelAdi) kabuk.ac(o.panelAdi, p.x, w.ekranAd); o.tik() }
        width: icYer.childrenRect.width + 16; height: 24; radius: 5
        anchors.verticalCenter: parent ? parent.verticalCenter : undefined
        color: (panelAdi && kabuk.panel === panelAdi) || fa.pressed ? (Tema.koyu ? "#33FFFFFF" : "#22000000") : "transparent"
        Item { id: icYer; x: 8; height: parent.height; width: childrenRect.width }
        MouseArea {
            id: fa; anchors.fill: parent; hoverEnabled: true
            onClicked: { var p = o.mapToItem(null, 0, 0); kabuk.ekranSec(w.ekranAd); if (o.panelAdi) kabuk.ac(o.panelAdi, p.x, w.ekranAd); o.tik() }
            onContainsMouseChanged: {
                // Bir menü açıkken diğer menü başlığına gelince o açılır (macOS davranışı)
                if (containsMouse && kabuk.cubukMenusuMu(o.panelAdi) && kabuk.cubukMenusuMu(kabuk.panel) && kabuk.panel !== o.panelAdi && kabuk.panelEkrani === w.ekranAd)
                    kabuk.ac(o.panelAdi, o.mapToItem(null, 0, 0).x, w.ekranAd)
            }
        }
    }

    Row {
        x: 8; height: parent.height; spacing: 0
        opacity: w.etkin ? 1 : 0.5
        Behavior on opacity { NumberAnimation { duration: 200 } }
        Oge { panelAdi: "logo"; ad: "Angora menüsü"
            Image { anchors.verticalCenter: parent.verticalCenter; height: 16; width: 16; fillMode: Image.PreserveAspectFit; sourceSize.height: 32
                    source: Sistem.kaynak(Tema.koyu ? "logo-beyaz.svg" : "logo-siyah.svg") } }
        Oge { panelAdi: "uygulama"; ad: kabuk.etkinAd
            Text { anchors.verticalCenter: parent.verticalCenter; text: kabuk.etkinAd; color: w.yaziRenk; font.family: Tema.yazi; font.pixelSize: 13; font.weight: Font.Bold } }
        // Uygulamanın bildirdiği menüler (Pencere.qml "menuler"): Dosya, Düzen, Görünüm…
        Repeater {
            model: kabuk.etkinPencere ? ((Sistem.uygulamaMenuleri || {})[kabuk.etkinId] || []) : []
            delegate: Oge {
                required property var modelData
                required property int index
                panelAdi: "amenu:" + index; ad: modelData.baslik
                Text { anchors.verticalCenter: parent.verticalCenter; text: modelData.baslik; color: w.yaziRenk; font.family: Tema.yazi; font.pixelSize: 13 }
            }
        }
        Oge { panelAdi: "pencere"; ad: "Pencere"
            Text { anchors.verticalCenter: parent.verticalCenter; text: "Pencere"; color: w.yaziRenk; font.family: Tema.yazi; font.pixelSize: 13 } }
        Oge { onTik: Sistem.calistir(["angora-ayarlar", "yardim"]); ad: "Yardım"
            Text { anchors.verticalCenter: parent.verticalCenter; text: "Yardım"; color: w.yaziRenk; font.family: Tema.yazi; font.pixelSize: 13 } }
    }

    Row {
        anchors.right: parent.right; anchors.rightMargin: 8; height: parent.height
        layoutDirection: Qt.LeftToRight
        opacity: w.etkin ? 1 : 0.5
        Behavior on opacity { NumberAnimation { duration: 200 } }
        // Konum Servisleri: bir uygulama şu an konumunuzu kullanıyorsa ok (macOS gibi); tıklayınca Konum Servisleri ayarları
        Oge { visible: typeof Konum !== "undefined" && Konum.kullaniliyor; onTik: Sistem.ayarlariAc("konum")
              ad: typeof Konum !== "undefined" && Konum.sonKullanan ? "Konumunuzu kullanıyor: " + Konum.sonKullanan : "Bir uygulama konumunuzu kullanıyor"
            Simge { anchors.verticalCenter: parent.verticalCenter; kod: 0xF0390; boyut: 15; color: w.yaziRenk } }
        Oge { visible: Sistem.durum.dikteVar === true && Sistem.durum.mikrofonVar === true; onTik: Sistem.dikte(); ad: Sistem.durum.dikteAcik ? "Dikteyi durdur" : "Dikte"
            Simge { anchors.verticalCenter: parent.verticalCenter; kod: Tema.i.mikrofon; boyut: 16
                    color: Sistem.durum.dikteAcik ? Tema.kirmizi : w.yaziRenk } }
        // Takılı USB bellekler: tıklayınca her biri için Dosyalar'da Aç / Güvenle Çıkar
        Oge { id: usbOge
            readonly property var l: typeof Usb !== "undefined" ? Usb.aygitlar : []
            visible: l.length > 0 && kabuk.a.menu_usb !== false
            ad: l.length === 1 ? "USB bellek: " + l[0].ad : l.length + " USB bellek takılı"
            onTik: {
                var m = []
                for (var i = 0; i < usbOge.l.length; i++) (function (d) {
                    if (m.length) m.push({ ayrac: true })
                    m.push({ yazi: d.ad + (d.boyut ? "  ·  " + d.boyut : ""), devre: true })
                    m.push({ yazi: "Dosyalar'da Aç", devre: d.cikariliyor, eylem: function () { Usb.ac(d.aygit) } })
                    m.push({ yazi: d.cikariliyor ? "Çıkarılıyor…" : "Güvenle Çıkar", devre: d.cikariliyor, eylem: function () { Usb.cikar(d.aygit) } })
                })(usbOge.l[i])
                var p = usbOge.mapToItem(null, 0, 0)
                kabuk.menuGoster(p.x, kabuk.ustYukseklik + 2, m, w.ekranAd)
            }
            Simge { anchors.verticalCenter: parent.verticalCenter; kod: Tema.i.usb; boyut: 16; color: w.yaziRenk } }
        Oge { visible: Sistem.durum.pil >= 0; panelAdi: "pil"; ad: "Pil, yüzde " + Sistem.durum.pil + (Sistem.durum.sarj ? ", şarj oluyor" : "")
            Row { spacing: 4; anchors.verticalCenter: parent.verticalCenter
                Text { visible: kabuk.a.pil_yuzde !== false; text: "%" + Sistem.durum.pil; color: w.yaziRenk; font.family: Tema.yazi; font.pixelSize: 12; anchors.verticalCenter: parent.verticalCenter }
                Simge { kod: Sistem.durum.sarj ? Tema.i.pilSarj : Tema.i.pil; boyut: 17; color: Sistem.durum.pil <= 15 && !Sistem.durum.sarj ? Tema.kirmizi : w.yaziRenk
                        rotation: Sistem.durum.sarj ? 0 : 90; anchors.verticalCenter: parent.verticalCenter } } }
        Oge { panelAdi: "wifi"; ad: Sistem.durum.ethernet ? "Ağ: kablolu bağlı" : Sistem.durum.wifiAg ? "Wi‑Fi: " + Sistem.durum.wifiAg : "Wi‑Fi"
            visible: Sistem.durum.wifiVar === true || Sistem.durum.ethernetVar === true || Sistem.durum.agBagli === true
            Simge { anchors.verticalCenter: parent.verticalCenter; boyut: 16; color: w.yaziRenk
                    kod: Sistem.durum.wifiAcik && Sistem.durum.wifiAg ? (Sistem.durum.wifiGuc > 66 ? Tema.i.wifi : Sistem.durum.wifiGuc > 33 ? Tema.i.wifi2 : Tema.i.wifi1)
                       : typeof Dosya !== "undefined" && Dosya.telefon && Dosya.telefon.internet.some(function (x) { return x.bagli }) ? 0xF0121   // telefondan internet
                       : Sistem.durum.ethernet ? Tema.i.ethernet
                       : !Sistem.durum.wifiVar ? (Sistem.durum.agBagli ? Tema.i.ag : Sistem.durum.ethernetVar ? 0xF0319 : Tema.i.wifiYok)   // 0xF0319: kablo takılı değil
                       : !Sistem.durum.wifiAcik || !Sistem.durum.wifiAg ? Tema.i.wifiYok
                       : Sistem.durum.wifiGuc > 66 ? Tema.i.wifi : Sistem.durum.wifiGuc > 33 ? Tema.i.wifi2 : Tema.i.wifi1 } }
        // Bluetooth: açıkken görünür; tıklayınca eşleşmiş aygıtlar
        Oge { visible: Sistem.durum.btVar === true && Sistem.durum.btAcik === true && kabuk.a.menu_bt !== false; panelAdi: "bt"; ad: "Bluetooth"
            Simge { anchors.verticalCenter: parent.verticalCenter; boyut: 16; color: w.yaziRenk
                    kod: Tema.i.bt } }
        // Klavye düzeni: birden çok düzen varsa kısa adı (TR, US…); tıklayınca seçim menüsü
        Oge { id: duzenOge; ad: "Klavye düzeni"
            readonly property var kd: Sistem.klavyeDuzeni || ({ liste: [], etkin: -1 })
            visible: kd.liste.length > 1 && kd.etkin >= 0
            onTik: {
                var l = [], d = duzenOge.kd
                for (var i = 0; i < d.liste.length; i++) (function (j) {
                    l.push({ yazi: d.liste[j].ad, tik: j === d.etkin, eylem: function () { Sistem.klavyeDuzeniSec(j) } })
                })(i)
                l.push({ ayrac: true }, { yazi: "Klavye Ayarları…", eylem: function () { Sistem.ayarlariAc("klavye") } })
                var p = duzenOge.mapToItem(null, 0, 0)
                kabuk.menuGoster(p.x, kabuk.ustYukseklik + 2, l, w.ekranAd)
            }
            Rectangle { anchors.verticalCenter: parent.verticalCenter; width: dy.implicitWidth + 8; height: 17; radius: 4
                        color: "transparent"; border.width: 1.2; border.color: w.yaziRenk
                Text { id: dy; anchors.centerIn: parent; text: duzenOge.kd.etkin >= 0 && duzenOge.kd.liste[duzenOge.kd.etkin] ? duzenOge.kd.liste[duzenOge.kd.etkin].kisa : ""
                       color: w.yaziRenk; font.family: Tema.yazi; font.pixelSize: 10; font.weight: Font.Bold } } }
        Oge { panelAdi: "ses"; visible: Sistem.durum.sesVar !== false; ad: Sistem.durum.sessiz ? "Ses: kapalı" : "Ses: yüzde " + Sistem.durum.ses
            Simge { anchors.verticalCenter: parent.verticalCenter; boyut: 16; color: w.yaziRenk
                    kod: Sistem.durum.sessiz || Sistem.durum.ses === 0 ? Tema.i.sesYok : Sistem.durum.ses < 40 ? Tema.i.sesAz : Tema.i.ses } }
        // Tablette Masaüstü Modu: tek dokunuşla tablet moduna dönüş (açık uygulamalar kapanmaz)
        Oge { visible: kabuk.tablette === true; onTik: kabuk.tabletModunaDon(false); ad: "Tablet Moduna Dön"
            color: Tema.koyu ? "#33FFFFFF" : "#1A000000"
            Row { spacing: 5; anchors.verticalCenter: parent.verticalCenter
                Simge { kod: 0xF04F6; boyut: 15; color: w.yaziRenk; anchors.verticalCenter: parent.verticalCenter }
                Text { text: "Tablet"; color: w.yaziRenk; font.family: Tema.yazi; font.pixelSize: 12; font.weight: Font.DemiBold
                       anchors.verticalCenter: parent.verticalCenter } }
            }
        // Kuzgun Asistan (desktop/asistan): hizmet kapalıysa D-Bus başlatır; Meta+K ile aynı
        Oge { visible: (kabuk.a.asistan || {}).menu_simgesi !== false; ad: "Kuzgun Asistan"
              onTik: Sistem.calistir(["dbus-send", "--session", "--type=method_call", "--dest=org.angoraos.Asistan",
                                      "/Asistan", "org.angoraos.Asistan.Degistir"])
            Simge { anchors.verticalCenter: parent.verticalCenter; kod: 0xF0674; boyut: 16; color: w.yaziRenk } }   // mdi-creation (ışıltı)
        Oge { panelAdi: "spotlight"; ad: "Ara (Spotlight)"
            Simge { anchors.verticalCenter: parent.verticalCenter; kod: Tema.i.ara; boyut: 16; color: w.yaziRenk } }
        Oge { panelAdi: "denetim"; ad: "Denetim Merkezi"
            Simge { anchors.verticalCenter: parent.verticalCenter; kod: 0xF062E; boyut: 16; color: w.yaziRenk } }
        Oge { panelAdi: "merkez"; ad: "Bildirim Merkezi, " + w.simdi.toLocaleString(Qt.locale("tr_TR"), "d MMMM dddd HH:mm")
            Row { spacing: 8; anchors.verticalCenter: parent.verticalCenter
                Simge { visible: kabuk.a.rahatsiz_etme === true; kod: Tema.i.ay; boyut: 14; color: w.yaziRenk; anchors.verticalCenter: parent.verticalCenter }
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    // Ayarlar → Tarih ve Saat → 24 saat biçimi (kapalıysa "ÖÖ/ÖS"), Dock ve Menü Çubuğu → saniyeyi göster
                    text: w.simdi.toLocaleString(Qt.locale("tr_TR"), "d MMM ddd  "
                          + (kabuk.a.saat_24 === false ? (kabuk.a.saat_saniye ? "h:mm:ss AP" : "h:mm AP")
                                                       : (kabuk.a.saat_saniye ? "HH:mm:ss" : "HH:mm")))
                    font.features: { "tnum": 1 }
                    color: w.yaziRenk; font.family: Tema.yazi; font.pixelSize: 13; font.weight: Font.Medium
                } } }
    }
}
