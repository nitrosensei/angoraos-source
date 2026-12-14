import QtQuick
import QtQuick.Window
import org.kde.layershell as LS
import Angora

// Fotoğraf gecikmesi: üst ortada küçük sayaç; görüntü alınmadan önce kaybolur.
Window {
    id: w
    visible: ek.geriSayim > 0
    width: 210; height: 108          // üstte 44 px boşluk (menü çubuğunun altı)
    color: "transparent"
    flags: Qt.FramelessWindowHint
    title: "Ekran Alıntısı Sayaç"
    LS.Window.layer: LS.Window.LayerOverlay
    LS.Window.anchors: LS.Window.AnchorTop
    LS.Window.exclusionZone: -1
    LS.Window.keyboardInteractivity: LS.Window.KeyboardInteractivityNone
    LS.Window.scope: "angora-ekran-sayac"

    Rectangle {
        x: 4; y: 48; width: parent.width - 8; height: 56
        radius: height / 2
        color: Tema.koyu ? "#F2232326" : "#F7F9F9FB"
        border.width: 1; border.color: Tema.koyu ? "#30FFFFFF" : "#1F000000"
        Row {
            anchors.centerIn: parent
            spacing: 12
            Simge { kod: 0xF051B; boyut: 22; color: Tema.vurgu; anchors.verticalCenter: parent.verticalCenter }
            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: ek.geriSayim + " sn sonra"
                color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 16; font.weight: Font.DemiBold
                font.features: { "tnum": 1 }
            }
            Rectangle {
                width: 26; height: 26; radius: 13
                anchors.verticalCenter: parent.verticalCenter
                color: ia.containsMouse ? (Tema.koyu ? "#2EFFFFFF" : "#1A000000") : "transparent"
                Simge { anchors.centerIn: parent; kod: 0xF0156; boyut: 16; color: Tema.metin2 }
                MouseArea { id: ia; anchors.fill: parent; hoverEnabled: true
                            onClicked: { ek.gecikmeSayaci.stop(); ek.geriSayim = 0 } }
            }
        }
    }
}
