import QtQuick
import QtQuick.Window
import org.kde.layershell as LS
import Angora

// Tuş göstergesi (macOS): ses, parlaklık, klavye ışığı, mikrofon, dokunmatik yüzey, büyük harf kilidi ve performans
// modu. Ekranın ortasında, alta yakın kare kart; ortada büyük simge, altında 16 dilimli düzey ya da kısa yazı.
Window {
    id: w
    color: "transparent"
    title: "Angora Gösterge"
    flags: Qt.FramelessWindowHint | Qt.WindowTransparentForInput      // altındaki pencereye tıklanabilsin
    readonly property int altBosluk: Math.max(110, Math.round((screen ? screen.height : 900) * 0.15))
    width: 200; height: 200 + altBosluk
    visible: kart.opacity > 0 && !gecis
    // Etkin ekranda görünür; ekran değişince yüzey yeni ekranda yeniden kurulur
    screen: kabuk.ekran(kabuk.etkinEkranAd)
    property bool gecis: false
    function yenidenKur() { if (visible) { gecis = true; gecis = false } }
    onScreenChanged: Qt.callLater(yenidenKur)
    LS.Window.layer: LS.Window.LayerOverlay
    LS.Window.anchors: LS.Window.AnchorBottom
    LS.Window.exclusionZone: -1
    LS.Window.keyboardInteractivity: LS.Window.KeyboardInteractivityNone
    LS.Window.scope: "angora-gosterge"

    property string tur: "ses"
    property int duzey: 0
    property bool kapali: false
    readonly property bool aygitYok: duzey < 0

    function goster(t, d, k) {
        tur = t; duzey = d; kapali = k
        kart.opacity = 1
        gizle.restart()
    }

    // Performans uygulaması (üreticinin performans tuşu): seçilen mod, kaçıncı mod olduğu noktalarla
    property string pKart: ""
    property string pAd: ""
    property int pSira: 0
    property int pToplam: 0
    readonly property bool performansta: tur === "performans"
    function performans(k, ad, s, t) {
        pKart = k; pAd = ad; pSira = s; pToplam = t
        goster("performans", 0, false)
    }
    readonly property var performansSimge: ({ sessiz: 0xF032A, dengeli: 0xF05D1, performans: 0xF04C5, turbo: 0xF14DE })

    readonly property bool duzeyli: !aygitYok && (tur === "ses" || tur === "parlaklik" || tur === "klavye")
    readonly property int simge: performansta ? (performansSimge[pKart] || 0xF04C5)
                               : tur === "parlaklik" ? Tema.i.gunes
                               : tur === "klavye" ? Tema.i.klavye
                               : tur === "dokunmatik" ? Tema.i.dokunmatik
                               : tur === "buyukharf" ? Tema.i.buyukHarf
                               : tur === "mikrofon" ? (kapali ? Tema.i.mikrofonYok : Tema.i.mikrofon)
                               : (kapali || duzey === 0 ? Tema.i.sesYok : duzey < 40 ? Tema.i.sesAz : Tema.i.ses)
    readonly property string yazi: performansta ? pAd
                               : aygitYok ? (tur === "parlaklik" ? "Parlaklık ayarlanamıyor" : tur === "klavye" ? "Klavye ışığı ayarlanamıyor"
                                             : tur === "mikrofon" ? "Mikrofon bulunamadı" : "Ses çıkışı bulunamadı")
                               : tur === "mikrofon" ? (kapali ? "Mikrofon\nKapalı" : "Mikrofon\nAçık")
                               : tur === "dokunmatik" ? (kapali ? "Dokunmatik Yüzey\nKapalı" : "Dokunmatik Yüzey\nAçık")
                               : tur === "buyukharf" ? (kapali ? "Büyük Harf\nKapalı" : "Büyük Harf\nAçık") : ""

    Timer { id: gizle; interval: 1300; onTriggered: kart.opacity = 0 }

    Rectangle {
        id: kart
        objectName: "kart"
        width: 200; height: 200; radius: 20
        opacity: 0
        Behavior on opacity { NumberAnimation { duration: kart.opacity > 0.5 ? 380 : 90; easing.type: Easing.OutCubic } }
        color: Tema.koyu ? "#E6262629" : "#EBF6F6F8"
        border.width: 1
        border.color: Tema.koyu ? "#26FFFFFF" : "#1A000000"
        readonly property color on: Tema.koyu ? "#E6FFFFFF" : "#CC1D1D1F"

        Item {
            anchors.horizontalCenter: parent.horizontalCenter
            y: w.duzeyli ? 36 : 26; width: 96; height: 96
            Simge { anchors.centerIn: parent; kod: w.simge; boyut: 88; color: kart.on; opacity: w.kapali || w.aygitYok ? 0.55 : 1 }
            // Kapalı dokunmatik yüzey: simgenin üstünden eğik çizgi
            Rectangle {
                visible: w.tur === "dokunmatik" && w.kapali
                anchors.centerIn: parent; width: 108; height: 7; radius: 3.5; rotation: 45
                color: kart.on; border.width: 1; border.color: kart.color
            }
        }
        // Düzey: 16 dilim; ince ayarda son dilim kısmen dolar
        Row {
            visible: w.duzeyli
            anchors.horizontalCenter: parent.horizontalCenter; y: 164; spacing: 2
            Repeater {
                model: 16
                Rectangle {
                    required property int index
                    readonly property real dolu: w.kapali ? 0 : Math.max(0, Math.min(1, w.duzey * 0.16 - index))
                    width: 8; height: 8; radius: 1.5
                    color: Tema.saydam(kart.on, 0.16)
                    Rectangle { width: parent.width * parent.dolu; height: parent.height; radius: 1.5; color: kart.on }
                }
            }
        }
        Text {
            visible: !w.duzeyli
            x: 12; width: parent.width - 24; y: 128; height: 40
            horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter; wrapMode: Text.WordWrap; maximumLineCount: 2; elide: Text.ElideRight
            text: w.yazi; color: kart.on; font.family: Tema.yazi; font.pixelSize: 15; font.weight: Font.DemiBold
        }
        // Performans: kaçıncı mod
        Row {
            visible: w.performansta
            anchors.horizontalCenter: parent.horizontalCenter; y: 176; spacing: 6
            Repeater {
                model: w.pToplam
                Rectangle {
                    required property int index
                    width: index + 1 === w.pSira ? 18 : 7; height: 7; radius: 3.5
                    color: index + 1 === w.pSira ? kart.on : Tema.saydam(kart.on, 0.25)
                    Behavior on width { NumberAnimation { duration: Tema.sure(180); easing.type: Easing.OutCubic } }
                }
            }
        }
    }
}
