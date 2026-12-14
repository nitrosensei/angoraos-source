import QtQuick
import Angora

// İmlecin yanında 8× büyüteç: ortadaki piksel çerçeveli, altta fiziksel piksel koordinatı.
Item {
    id: b
    property string kaynak
    property real gx: 0          // genel mantıksal koordinat
    property real gy: 0
    property real lx: 0          // pencere içi
    property real ly: 0
    property real alanEn: 0
    property real alanBoy: 0
    readonly property int kat: 8
    readonly property int boyut: 120

    width: boyut; height: boyut + 30
    x: lx + 26 + boyut > alanEn ? lx - 26 - boyut : lx + 26
    y: ly + 26 + height > alanBoy ? ly - 26 - height : ly + 26

    Rectangle {
        id: cerceve
        width: b.boyut; height: b.boyut; radius: 16
        color: "#000000"
        border.width: 2; border.color: "white"
        Item {
            anchors.fill: parent; anchors.margins: 2
            clip: true
            Image {
                // gx,gy noktası büyüteç ortasına gelir
                readonly property real ix: (b.gx - Ekran.kokX) * b.kat
                readonly property real iy: (b.gy - Ekran.kokY) * b.kat
                x: parent.width / 2 - ix; y: parent.height / 2 - iy
                width: Ekran.kokEn * b.kat; height: Ekran.kokBoy * b.kat
                source: b.kaynak
                smooth: false; cache: false
            }
            // Orta piksel
            Rectangle {
                x: parent.width / 2 - 1; y: parent.height / 2 - 1
                width: b.kat + 2; height: b.kat + 2
                color: "transparent"; border.width: 1; border.color: "white"
                Rectangle { anchors.fill: parent; anchors.margins: -1; color: "transparent"; border.width: 1; border.color: "#80000000" }
            }
            Rectangle { x: parent.width / 2 + b.kat / 2 - 0.5; width: 1; height: parent.height; color: "#40FFFFFF" }
            Rectangle { y: parent.height / 2 + b.kat / 2 - 0.5; height: 1; width: parent.width; color: "#40FFFFFF" }
        }
    }
    Rectangle {
        anchors.horizontalCenter: cerceve.horizontalCenter
        y: cerceve.height + 6
        width: konum.implicitWidth + 14; height: 22; radius: 6
        color: "#C8000000"
        Text {
            id: konum
            anchors.centerIn: parent
            text: Math.round((b.gx - Ekran.kokX) * Ekran.olcek) + ", " + Math.round((b.gy - Ekran.kokY) * Ekran.olcek)
            color: "white"; font.family: Tema.yazi; font.pixelSize: 11; font.weight: Font.Medium
            font.features: { "tnum": 1 }
        }
    }
}
