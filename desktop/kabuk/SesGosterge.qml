import QtQuick
import QtQuick.Window
import org.kde.layershell as LS
import Angora

// Ses / parlaklık / mikrofon göstergesi (macOS Sonoma): tuşa basınca sağ üstte, menü çubuğunun altında
// kısa süre görünen kart. Düzey 16 adımlı çubukta; Shift+Alt ile ince adımlar da çubuğa yansır.
Window {
    id: w
    color: "transparent"
    title: "Angora Gösterge"
    width: 330; height: kabuk.ustYukseklik + 6 + 78
    visible: kart.opacity > 0 && !gecis
    // Etkin ekranda görünür; ekran değişince yüzey yeni ekranda yeniden kurulur
    screen: kabuk.ekran(kabuk.etkinEkranAd)
    property bool gecis: false
    function yenidenKur() { if (visible) { gecis = true; gecis = false } }
    onScreenChanged: Qt.callLater(yenidenKur)
    LS.Window.layer: LS.Window.LayerOverlay
    LS.Window.anchors: LS.Window.AnchorTop | LS.Window.AnchorRight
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

    readonly property string baslik: performansta ? "Performans Modu" : tur === "parlaklik" ? "Ekran Parlaklığı" : tur === "mikrofon" ? "Mikrofon" : "Ses"
    readonly property int simge: performansta ? (performansSimge[pKart] || 0xF04C5)
                               : tur === "parlaklik" ? Tema.i.gunes
                               : tur === "mikrofon" ? (kapali ? Tema.i.mikrofonYok : Tema.i.mikrofon)
                               : (kapali || duzey === 0 ? Tema.i.sesYok : duzey < 40 ? Tema.i.sesAz : Tema.i.ses)
    readonly property string altYazi: aygitYok ? (tur === "parlaklik" ? "Bu ekranın parlaklığı buradan ayarlanamıyor"
                                                  : tur === "mikrofon" ? "Mikrofon bulunamadı" : "Ses çıkışı bulunamadı")
                                    : tur === "mikrofon" ? (kapali ? "Kapalı" : "Açık")
                                    : kapali ? "Sessiz" : ""

    Timer { id: gizle; interval: 1600; onTriggered: kart.opacity = 0 }

    Rectangle {
        id: kart
        x: 0; y: kabuk.ustYukseklik + 6; width: 320; height: 78
        radius: 18
        opacity: 0
        Behavior on opacity { NumberAnimation { duration: kart.opacity > 0.5 ? 380 : 120; easing.type: Easing.OutCubic } }
        color: Tema.koyu ? "#E6262629" : "#EBF6F6F8"
        border.width: 1
        border.color: Tema.koyu ? "#26FFFFFF" : "#1A000000"

        Text {
            x: 16; y: 12
            text: w.baslik
            color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 13; font.weight: Font.DemiBold
        }
        Text {
            anchors.right: parent.right; anchors.rightMargin: 16; y: 12
            visible: !w.aygitYok && w.tur !== "mikrofon" && !w.performansta
            text: w.kapali ? "" : "%" + w.duzey
            color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 12; font.features: { "tnum": 1 }
        }

        // Çubuk: macOS'taki gibi yuvarlak uçlu, solunda simge
        Rectangle {
            id: iz
            visible: !w.aygitYok && w.tur !== "mikrofon" && !w.performansta
            x: 16; y: 42; width: parent.width - 32; height: 24; radius: 12
            color: Tema.koyu ? "#3A3A3E" : "#DDDDE2"
            Rectangle {
                height: parent.height; radius: 12
                width: Math.max(height, parent.width * (w.kapali ? 0 : Math.min(100, w.duzey) / 100))
                color: w.kapali ? "transparent" : (Tema.koyu ? "#F2F2F5" : "#FFFFFF")
                border.width: w.kapali ? 0 : (Tema.koyu ? 0 : 1); border.color: "#14000000"
                Behavior on width { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }
            }
            Simge {
                anchors.verticalCenter: parent.verticalCenter; x: 6
                kod: w.simge; boyut: 14
                color: w.kapali ? Tema.metin2 : "#6E6E73"
            }
        }
        // Mikrofon ya da aygıt yoksa: büyük simge + açıklama
        Row {
            visible: (w.aygitYok || w.tur === "mikrofon") && !w.performansta
            x: 16; y: 38; spacing: 10
            Simge { kod: w.simge; boyut: 22; color: w.kapali || w.aygitYok ? Tema.metin2 : Tema.metin; anchors.verticalCenter: parent.verticalCenter }
            Text {
                anchors.verticalCenter: parent.verticalCenter
                width: kart.width - 32 - 32
                text: w.altYazi; elide: Text.ElideRight
                color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 12
            }
        }
        // Performans modu: simge + mod adı, sağda kaçıncı mod olduğu (noktalar)
        Item {
            visible: w.performansta
            x: 16; y: 38; width: kart.width - 32; height: 30
            Row {
                anchors.verticalCenter: parent.verticalCenter; spacing: 10
                Simge { kod: w.simge; boyut: 22; color: Tema.metin; anchors.verticalCenter: parent.verticalCenter }
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: w.pAd; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 15; font.weight: Font.DemiBold
                }
            }
            Row {
                anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; spacing: 6
                Repeater {
                    model: w.pToplam
                    Rectangle {
                        required property int index
                        width: index + 1 === w.pSira ? 18 : 7; height: 7; radius: 3.5
                        color: index + 1 === w.pSira ? Tema.metin : Tema.saydam(Tema.metin, 0.25)
                        Behavior on width { NumberAnimation { duration: Tema.sure(180); easing.type: Easing.OutCubic } }
                    }
                }
            }
        }
    }
}
