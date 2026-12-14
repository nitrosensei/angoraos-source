import QtQuick
import Angora

// Kitaplık ızgarasında bir fotoğraf/video karesi. Önbellekteki küçük resim (image://foto/k/…) kareye kırpılır; tam
// çözünürlüklü dosya hiçbir zaman açılmaz. Video: sağ altta süre. Favori: sol altta kalp. Seçim kipinde onay dairesi.
Item {
    id: h
    property string kucuk
    property bool video: false
    property string sure: ""
    property bool favori: false
    property bool secMod: false
    property bool secili: false
    property real kenar: 1          // komşu kareyle arasındaki boşluk (Apple: 1–2 px)
    property int kucukPx: 256       // istenen kaynak boyutu (yoğunluğa göre 128/256/512 basamakları)
    readonly property alias resim: r

    Rectangle {
        id: zemin
        anchors.fill: parent
        anchors.rightMargin: h.kenar; anchors.bottomMargin: h.kenar
        color: Tema.koyu ? "#2A2A2D" : "#E4E4E8"
        clip: true
        Image {
            id: r
            anchors.fill: parent
            source: h.kucuk
            asynchronous: true
            fillMode: Image.PreserveAspectCrop
            sourceSize.width: h.kucukPx; sourceSize.height: h.kucukPx
            smooth: true
            opacity: status === Image.Ready ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: 140 } }
        }
        // Video süresi ve favori: okunur kalsın diye alt kenarda hafif karartma
        Rectangle {
            visible: h.video || h.favori
            anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom
            height: Math.min(30, parent.height * 0.4)
            gradient: Gradient { GradientStop { position: 0; color: "#00000000" } GradientStop { position: 1; color: "#66000000" } }
        }
        Text {
            visible: h.video && h.width > 54
            anchors.right: parent.right; anchors.bottom: parent.bottom; anchors.margins: 5
            text: h.sure; color: "white"; font.family: Tema.yazi; font.pixelSize: 11; font.weight: Font.DemiBold
        }
        Simge {
            visible: h.video && h.width <= 54
            anchors.right: parent.right; anchors.bottom: parent.bottom; anchors.margins: 3
            kod: 0xF0567; boyut: 12; color: "white"
        }
        Simge {
            visible: h.favori && h.width > 40
            anchors.left: parent.left; anchors.bottom: parent.bottom; anchors.margins: 5
            kod: 0xF02D1; boyut: 13; color: "white"
        }
        Rectangle {
            anchors.fill: parent
            visible: h.secili
            color: "#33FFFFFF"
        }
        // Seçim dairesi (iPadOS: sağ altta mavi onay)
        Rectangle {
            visible: h.secMod && (h.secili || h.width > 40)
            width: 22; height: 22; radius: 11
            anchors.right: parent.right; anchors.bottom: parent.bottom; anchors.margins: 6
            color: h.secili ? Tema.vurgu : "#33000000"
            border.width: 1.5; border.color: "white"
            Simge { anchors.centerIn: parent; visible: h.secili; kod: 0xF012C; boyut: 15; color: "white" }
        }
    }
}
