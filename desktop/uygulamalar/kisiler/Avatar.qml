import QtQuick
import Angora

// Profil resmi: fotoğraf varsa yuvarlak (arka uç yuvarlak PNG üretir), yoksa macOS gibi gri degrade üstünde baş harfler.
Item {
    id: a
    property string foto: ""
    property string harfler: ""
    property bool sirket: false
    property int boyut: 32
    width: boyut; height: boyut

    Rectangle {
        anchors.fill: parent; radius: width / 2
        visible: resim.status !== Image.Ready
        gradient: Gradient {
            GradientStop { position: 0; color: Tema.koyu ? "#8E8E93" : "#B4B6BD" }
            GradientStop { position: 1; color: Tema.koyu ? "#5E5E63" : "#8A8D96" }
        }
        Text {
            anchors.centerIn: parent
            visible: a.harfler !== "" && !a.sirket
            text: a.harfler
            color: "white"; font.family: Tema.yazi; font.weight: Font.DemiBold
            font.pixelSize: Math.round(a.boyut * (a.harfler.length > 1 ? 0.38 : 0.44))
        }
        Simge {
            anchors.centerIn: parent
            visible: a.harfler === "" || a.sirket
            kod: a.sirket ? 0xF0991 : 0xF0004
            boyut: Math.round(a.boyut * 0.58); color: "white"
        }
    }
    Image {
        id: resim
        anchors.fill: parent
        source: a.foto ? (/^[a-z]+:/.test(a.foto) ? a.foto : "file://" + a.foto) : ""
        sourceSize.width: a.boyut * 2; sourceSize.height: a.boyut * 2
        fillMode: Image.PreserveAspectCrop
        asynchronous: true; smooth: true; mipmap: true
    }
    Rectangle { anchors.fill: parent; radius: width / 2; color: "transparent"; visible: resim.status === Image.Ready
                border.color: Tema.koyu ? "#30FFFFFF" : "#18000000" }
}
