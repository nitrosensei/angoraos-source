import QtQuick
import QtQuick.Window
import org.kde.layershell as LS
import Angora

// Ses / parlaklık göstergesi (iPadOS): ses tuşuna basınca sağ üstte, durum çubuğunun altında ince bir kapsül belirir,
// düzey yay animasyonuyla dolar; tuş bırakılınca kısa süre sonra küçülerek kaybolur. Dokunuşları geçirir
// (uygulama ya da ana ekran kullanılmaya devam eder). Düzey gerçek: Mobil.sesAdim'in yazdığı değer; yüzde olarak
// gösterilir (%5 kademe, Denetim Merkezi kaydırıcısı ve çıkışın gerçek düzeyiyle aynı).
Window {
    id: w
    color: "transparent"
    title: "Angora Ses Göstergesi"
    width: 300; height: kabuk.ustYukseklik + 6 + 52
    flags: Qt.FramelessWindowHint | Qt.WindowTransparentForInput
    visible: kapsul.opacity > 0.01
    LS.Window.layer: LS.Window.LayerOverlay
    LS.Window.anchors: LS.Window.AnchorTop | LS.Window.AnchorRight
    LS.Window.exclusionZone: -1
    LS.Window.keyboardInteractivity: LS.Window.KeyboardInteractivityNone
    LS.Window.scope: "angora-ses-gostergesi"

    property string tur: "ses"            // "ses" | "parlaklik"
    property int duzey: 0                 // 0..100, -1: çıkış yok
    property bool sessiz: false
    property bool gorunur: false
    readonly property bool yok: duzey < 0

    function goster(t, d, s) {
        tur = t; sessiz = s
        duzey = d
        gorunur = true
        gizle.restart()
    }
    Timer { id: gizle; interval: 1500; onTriggered: w.gorunur = false }

    readonly property int simge: tur === "parlaklik" ? Tema.i.gunes
                               : (yok || sessiz || duzey === 0) ? Tema.i.sesYok : duzey < 45 ? Tema.i.sesAz : Tema.i.ses

    Item {
        id: kapsul
        anchors.right: parent.right; anchors.rightMargin: 14
        y: kabuk.ustYukseklik + 6
        width: 232; height: 46
        opacity: w.gorunur ? 1 : 0
        scale: w.gorunur ? 1 : 0.86
        transformOrigin: Item.TopRight
        Behavior on opacity { NumberAnimation { duration: Tema.sure(w.gorunur ? 160 : 320); easing.type: Easing.OutCubic } }
        Behavior on scale { SpringAnimation { spring: 4.5; damping: 0.32; epsilon: 0.002 } }

        Rectangle {
            anchors.fill: parent; radius: height / 2
            color: Tema.koyu ? "#E61C1C1E" : "#F2F7F7FA"
            border.width: 1; border.color: Tema.koyu ? "#26FFFFFF" : "#1A000000"
        }
        Simge {
            id: ikon
            x: 16; anchors.verticalCenter: parent.verticalCenter
            kod: w.simge; boyut: 20; color: Tema.metin
            // Ses kademesi değişince simge hafifçe zıplar
            scale: 1
            Behavior on kod { SequentialAnimation {
                NumberAnimation { target: ikon; property: "scale"; to: 1.18; duration: 70 }
                NumberAnimation { target: ikon; property: "scale"; to: 1; duration: 160; easing.type: Easing.OutBack } } }
        }
        // Çubuk
        Rectangle {
            id: iz
            x: 48; anchors.verticalCenter: parent.verticalCenter
            width: parent.width - 48 - 52; height: 8; radius: 4
            color: Tema.koyu ? "#40FFFFFF" : "#26000000"
            visible: !w.yok
            Rectangle {
                id: dolgu
                height: parent.height; radius: 4
                property real oran: (w.sessiz ? 0 : Math.max(0, Math.min(100, w.duzey))) / 100
                width: Math.max(0, parent.width * yayDuzey.deger)
                color: Tema.koyu ? "white" : "#1C1C1E"
            }
        }
        // Çubuk dolgusu yaylı izler (basılı tutarken akıcı, sonda hafif oturma)
        QtObject {
            id: yayDuzey
            property real deger: dolgu.oran
            Behavior on deger { SpringAnimation { spring: 6; damping: 0.42; epsilon: 0.001 } }
        }
        Text {
            visible: !w.yok
            anchors.right: parent.right; anchors.rightMargin: 16; anchors.verticalCenter: parent.verticalCenter
            width: 40; horizontalAlignment: Text.AlignRight
            text: w.tur === "parlaklik" ? "%" + w.duzey : (w.sessiz || w.duzey === 0 ? "Kapalı" : "%" + w.duzey)
            color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: w.sessiz || w.duzey === 0 ? 11 : 13
            font.weight: Font.DemiBold; font.features: { "tnum": 1 }
        }
        Text {
            visible: w.yok
            x: 48; anchors.verticalCenter: parent.verticalCenter
            text: "Ses çıkışı bulunamadı"; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 13
        }
    }
}
