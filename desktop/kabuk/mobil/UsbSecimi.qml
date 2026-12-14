import QtQuick
import QtQuick.Window
import org.kde.layershell as LS
import Angora

// Bilgisayara USB kablosu takılınca üstten inen kart (Android'deki "USB tercihleri" gibi): "USB bağlandı — ne yapılsın?"
//   • Yalnızca şarj   : bilgisayar cihazı görmez (varsayılan)
//   • Tanılama portu  : acil durum ve geliştirme için USB ağı (Samsung'un tanılama portu gibi); Ayarlar > Hakkında'dan da açılıp kapanır
// Seçim kalıcıdır (/etc/angora/usb-modu). Hiçbir şey seçilmezse kart kendiliğinden kapanır, kip değişmez.
// Bilgisayar portu yavaş şarj ettiği için (çoğunlukla en çok 0,5 A) bu dürüstçe yazılır.
Window {
    id: w
    color: "transparent"
    title: "Angora USB Seçimi"
    width: Math.min(kabuk.ekranEn - 32, 460); height: kabuk.ustYukseklik + 8 + kart.height
    visible: kart.y > -kart.height
    LS.Window.layer: LS.Window.LayerOverlay
    LS.Window.anchors: LS.Window.AnchorTop
    LS.Window.exclusionZone: -1
    LS.Window.keyboardInteractivity: LS.Window.KeyboardInteractivityNone
    LS.Window.scope: "angora-usb-secimi"

    readonly property var u: Mobil.usb
    property bool acik: false
    property string bekleyen: ""             // seçilen, uygulanıyor
    property string hata: ""
    function goster() { hata = ""; bekleyen = ""; acik = true; sure.restart(); kabuk.titret(10) }
    function sec(kip) {
        sure.restart()
        if (kip === u.modu) { acik = false; return }
        hata = ""; bekleyen = kip
        Mobil.usbModuAyarla(kip)
    }
    Timer { id: sure; interval: 20000; onTriggered: w.acik = false }
    Connections {
        target: Mobil
        function onUsbSonuc(ok, ileti) {
            if (!w.bekleyen) return
            w.bekleyen = ""
            if (ok) kapat.restart()
            else w.hata = ileti || "Değiştirilemedi."
        }
        // Kablo çıkarılınca kart kapanır
        function onUsbDegisti() { if (w.acik && Mobil.usb.kablo !== "bilgisayar") w.acik = false }
    }
    Timer { id: kapat; interval: 700; onTriggered: w.acik = false }

    readonly property string akimYazi: {
        var a = u.akim || 0
        if (a <= 0) return ""
        return (a / 1000).toLocaleString(Qt.locale("tr_TR"), "f", a % 1000 === 0 ? 0 : 1) + " A"
    }

    Item {
        id: kart
        x: 0; width: parent.width; height: icerik.implicitHeight + 32
        y: w.acik ? kabuk.ustYukseklik + 8 : -height - 4
        Behavior on y { SpringAnimation { spring: 3.2; damping: 0.34; epsilon: 0.25 } }
        Rectangle {
            anchors.fill: parent; radius: 22
            color: Tema.koyu ? "#F21C1C1E" : "#F7F7F7FA"
            border.width: 1; border.color: Tema.koyu ? "#26FFFFFF" : "#1A000000"
        }
        // Yukarı itince kapanır (seçeneklerin altında; seçenekler kendi dokunuşlarını alır)
        MouseArea {
            anchors.fill: parent
            property real basY: 0
            onPressed: (m) => { basY = m.y; sure.stop() }
            onReleased: (m) => { if (basY - m.y > 24) w.acik = false; else sure.restart() }
        }
        Column {
            id: icerik
            x: 16; y: 16; width: parent.width - 32; spacing: 12
            Row {
                spacing: 12
                Rectangle {
                    width: 44; height: 44; radius: 12; color: Tema.vurgu
                    Simge { anchors.centerIn: parent; boyut: 26; color: "white"; kod: 0xF0553 }
                }
                Column {
                    width: icerik.width - 44 - 12; spacing: 2
                    Text { width: parent.width; elide: Text.ElideRight
                           text: "USB bağlandı — ne yapılsın?"
                           color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 15; font.weight: Font.DemiBold }
                    Text { width: parent.width; wrapMode: Text.WordWrap
                           text: "Bilgisayar portu yavaş şarj eder" + (w.akimYazi ? " (en çok " + w.akimYazi + ")" : "")
                                 + "; ekran açıkken pil yine de azalabilir. Hızlı şarj için şarj adaptörü kullanın."
                           color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 13 }
                }
            }
            Secenek {
                kip: "sarj"; simge: 0xF0084
                baslik: "Yalnızca şarj"
                aciklama: "Bilgisayar bu cihazı görmez."
            }
            Secenek {
                kip: "tani"; simge: 0xF018D
                baslik: "Tanılama portu"
                aciklama: "Acil durum ve geliştirme içindir: bağlı bilgisayar bu cihaza erişebilir. İşiniz bitince kapatın."
            }
            Text {
                visible: w.hata !== ""; width: parent.width; wrapMode: Text.WordWrap
                text: w.hata; color: Tema.kirmizi; font.family: Tema.yazi; font.pixelSize: 13
            }
        }
    }

    component Secenek: Rectangle {
        id: s
        property string kip
        property int simge
        property string baslik
        property string aciklama
        readonly property bool secili: (w.bekleyen || w.u.modu) === kip
        width: icerik.width; height: Math.max(56, yazilar.implicitHeight + 20); radius: 14
        color: secili ? (Tema.koyu ? "#2E0A84FF" : "#1F0A84FF") : (Tema.koyu ? "#1FFFFFFF" : "#0D000000")
        border.width: secili ? 1.5 : 0; border.color: Tema.vurgu
        scale: ma.pressed ? 0.98 : 1
        Behavior on scale { SpringAnimation { spring: 5; damping: 0.4 } }
        Simge { id: sg; x: 14; anchors.verticalCenter: parent.verticalCenter; boyut: 22; kod: s.simge
                color: s.secili ? Tema.vurgu : Tema.metin2 }
        Column {
            id: yazilar
            x: 14 + 22 + 12; anchors.verticalCenter: parent.verticalCenter
            width: s.width - x - 14 - 24 - 8; spacing: 1
            Text { text: s.baslik; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 14; font.weight: Font.DemiBold }
            Text { width: parent.width; wrapMode: Text.WordWrap; text: s.aciklama
                   color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 12 }
        }
        // Seçili: onay işareti; uygulanırken dönen gösterge yerine yarı saydam onay
        Simge { anchors.right: parent.right; anchors.rightMargin: 14; anchors.verticalCenter: parent.verticalCenter
                visible: s.secili; boyut: 22; kod: 0xF012C; color: Tema.vurgu
                opacity: w.bekleyen === s.kip ? 0.4 : 1 }
        MouseArea { id: ma; anchors.fill: parent; enabled: !w.bekleyen; onClicked: w.sec(s.kip) }
    }
}
