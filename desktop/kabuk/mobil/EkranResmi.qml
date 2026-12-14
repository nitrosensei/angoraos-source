import QtQuick
import QtQuick.Window
import org.kde.layershell as LS
import Angora

// Ekran görüntüsü (iPadOS): güç + ses tuşu (ya da Kontrol Merkezi). Görüntü kaydedilince ekran beyaz parlar,
// deklanşör sesi çalar ve görüntü tam ekrandan sol alt köşeye küçülerek küçük resim olur. Küçük resme dokununca
// tam ekran önizleme açılır (Bitti / Dosyalar'da Göster / Sil); sola kaydırınca ya da 6 sn sonra kaybolur.
QtObject {
    id: er
    property string yol: ""
    property bool kucuk: false            // köşedeki küçük resim görünür
    property bool onizleme: false         // tam ekran önizleme açık
    readonly property real oran: kabuk.ekranEn > 0 ? kabuk.ekranBoy / kabuk.ekranEn : 0.625
    readonly property real kEn: kabuk.genis ? 150 : 110
    readonly property real kBoy: kEn * oran
    readonly property real kX: 18
    readonly property real kY: kabuk.ekranBoy - kabuk.altYukseklik - kBoy - 18

    function goster(y) {
        yol = "file://" + y
        kucuk = false; onizleme = false
        Sistem.sesCal("ekran-resmi")
        kabuk.titret(14)
        yuz.visible = true
        gecisAnim.restart()
    }
    function kapat() { kucuk = false; onizleme = false; sure.stop() }
    property Timer sure: Timer { interval: 6000; onTriggered: if (!er.onizleme) er.kucuk = false }

    // ── 1) Parlama + tam ekrandan köşeye küçülme (dokunuşları geçirir) ──
    property var gecis: Window {
        id: g
        color: "transparent"
        title: "Angora Ekran Görüntüsü Geçişi"
        flags: Qt.FramelessWindowHint | Qt.WindowTransparentForInput
        visible: yuz.visible
        LS.Window.layer: LS.Window.LayerOverlay
        LS.Window.anchors: LS.Window.AnchorTop | LS.Window.AnchorBottom | LS.Window.AnchorLeft | LS.Window.AnchorRight
        LS.Window.exclusionZone: -1
        LS.Window.keyboardInteractivity: LS.Window.KeyboardInteractivityNone
        LS.Window.scope: "angora-ekran-resmi-gecis"
        Item {
            id: yuz
            anchors.fill: parent
            visible: false
            Rectangle {
                id: cerceve
                property real t: 0                 // 0 = tam ekran, 1 = köşede
                x: er.kX * t; y: er.kY * t
                width: g.width + (er.kEn - g.width) * t
                height: g.height + (er.kBoy - g.height) * t
                radius: 4 + 6 * t
                color: "white"
                border.width: 4 * t; border.color: "white"
                Image {
                    anchors.fill: parent; anchors.margins: 4 * cerceve.t
                    source: er.yol; fillMode: Image.PreserveAspectCrop
                    sourceSize.width: 480; asynchronous: false; smooth: true
                }
            }
            Rectangle { id: parlama; anchors.fill: parent; color: "white"; opacity: 0 }
        }
    }
    property var gecisAnim: SequentialAnimation {
        ScriptAction { script: { cerceve.t = 0; parlama.opacity = 0.95 } }
        NumberAnimation { target: parlama; property: "opacity"; to: 0; duration: Tema.sure(260); easing.type: Easing.OutQuad }
        PauseAnimation { duration: 60 }
        NumberAnimation { target: cerceve; property: "t"; to: 1; duration: Tema.sure(420); easing.type: Easing.OutBack; easing.overshoot: 0.7 }
        ScriptAction { script: { er.kucuk = true; er.sure.restart() } }
        PauseAnimation { duration: 50 }
        ScriptAction { script: yuz.visible = false }
    }

    // ── 2) Köşedeki küçük resim (dokunulur, sola kaydırılır) ──
    property var kose: Window {
        id: k
        color: "transparent"
        title: "Angora Ekran Görüntüsü"
        width: er.kEn + 40; height: er.kBoy + 18 + kabuk.altYukseklik + 18
        visible: er.kucuk || kart.x > -kart.width - 9
        LS.Window.layer: LS.Window.LayerOverlay
        LS.Window.anchors: LS.Window.AnchorBottom | LS.Window.AnchorLeft
        LS.Window.exclusionZone: -1
        LS.Window.keyboardInteractivity: LS.Window.KeyboardInteractivityNone
        LS.Window.scope: "angora-ekran-resmi"
        Rectangle {
            id: kart
            x: er.kucuk ? er.kX : -width - 10
            y: 18
            width: er.kEn; height: er.kBoy; radius: 10
            color: "white"
            Behavior on x { enabled: !sur.drag.active; NumberAnimation { duration: Tema.sure(280); easing.type: Easing.OutCubic } }
            Image {
                anchors.fill: parent; anchors.margins: 4
                source: er.yol; fillMode: Image.PreserveAspectCrop
                sourceSize.width: 480; smooth: true
            }
            // Gölge yerine ince kenar (yuvarlak gölge katman ister; bu GPU'da katman yok)
            Rectangle { anchors.fill: parent; anchors.margins: -1; radius: 11; color: "transparent"; border.width: 1; border.color: "#33000000" }
            MouseArea {
                id: sur
                anchors.fill: parent
                drag.target: kart; drag.axis: Drag.XAxis; drag.minimumX: -kart.width - 20; drag.maximumX: er.kX + 12
                onPressed: er.sure.stop()
                onReleased: {
                    if (kart.x < er.kX - 40) { er.kucuk = false }
                    else { kart.x = Qt.binding(function () { return er.kucuk ? er.kX : -kart.width - 10 }); er.sure.restart() }
                }
                onClicked: { er.onizleme = true; kabuk.titret(8) }
            }
        }
    }

    // ── 3) Tam ekran önizleme ──
    property var tam: Window {
        id: t
        color: "transparent"
        title: "Angora Ekran Görüntüsü Önizleme"
        visible: er.onizleme || ic.opacity > 0.01
        LS.Window.layer: LS.Window.LayerOverlay
        LS.Window.anchors: LS.Window.AnchorTop | LS.Window.AnchorBottom | LS.Window.AnchorLeft | LS.Window.AnchorRight
        LS.Window.exclusionZone: -1
        LS.Window.keyboardInteractivity: LS.Window.KeyboardInteractivityOnDemand
        LS.Window.scope: "angora-ekran-resmi-onizleme"
        Item {
            id: ic
            anchors.fill: parent
            opacity: er.onizleme ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: Tema.sure(220); easing.type: Easing.OutCubic } }
            Rectangle { anchors.fill: parent; color: Tema.koyu ? "#111113" : "#EDEDF0" }
            Item {
                id: ust
                width: parent.width; height: kabuk.ustYukseklik + 44
                Text {
                    x: 20; anchors.bottom: parent.bottom; anchors.bottomMargin: 12
                    text: "Bitti"; color: Tema.vurgu; font.family: Tema.yazi; font.pixelSize: 17; font.weight: Font.DemiBold
                    MouseArea { anchors.fill: parent; anchors.margins: -12; onClicked: er.kapat() }
                }
                Text {
                    anchors.horizontalCenter: parent.horizontalCenter; anchors.bottom: parent.bottom; anchors.bottomMargin: 12
                    text: "Ekran Görüntüsü"; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 17; font.weight: Font.DemiBold
                }
                Row {
                    anchors.right: parent.right; anchors.rightMargin: 20; anchors.bottom: parent.bottom; anchors.bottomMargin: 10
                    spacing: 22
                    // Fotoğraflar'da aç: tam ekran görüntüleyici (yakınlaştır, düzenle, paylaş)
                    Simge { kod: 0xF02F9; boyut: 24; color: Tema.vurgu
                        MouseArea { anchors.fill: parent; anchors.margins: -10
                            onClicked: { Sistem.calistir(["angora-fotograflar", er.yol.replace("file://", "")]); er.kapat() } } }
                    // Dosyalar'da göster: dosya seçili, bilgi paneli açık
                    Simge { kod: 0xF024B; boyut: 24; color: Tema.vurgu
                        MouseArea { anchors.fill: parent; anchors.margins: -10
                            onClicked: { Sistem.calistir(["angora-dosyalar", "--bilgi", er.yol.replace("file://", "")]); er.kapat() } } }
                    // Sil: Çöp Sepeti'ne taşınır
                    Simge { kod: 0xF0A7A; boyut: 24; color: "#FF453A"
                        MouseArea { anchors.fill: parent; anchors.margins: -10
                            onClicked: { Dosya.copeTasi([er.yol.replace("file://", "")]); er.kapat() } } }
                }
            }
            Image {
                anchors.top: ust.bottom; anchors.bottom: parent.bottom; anchors.left: parent.left; anchors.right: parent.right
                anchors.margins: 24; anchors.bottomMargin: 30
                source: er.onizleme ? er.yol : ""
                fillMode: Image.PreserveAspectFit; asynchronous: true; smooth: true
                sourceSize.width: kabuk.ekranEn * 2
                scale: er.onizleme ? 1 : 0.92
                Behavior on scale { SpringAnimation { spring: 4; damping: 0.35; epsilon: 0.002 } }
            }
        }
    }
}
