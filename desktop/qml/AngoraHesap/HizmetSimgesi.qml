import QtQuick
import Angora

// Hizmet simgesi. 'logo' verildiyse sistemin simge temasından (Papirus) renkli marka logosu gösterilir
// ("ad1|ad2|genel" zinciri, son öğe her zaman genel bir simge). Logo yoksa marka renginde yumuşak kare + glif ya da harf.
Item {
    id: hs
    property string logo: ""
    property color renk: Tema.gri
    property int kod: 0
    property string harf: ""
    property int boyut: 36
    width: boyut; height: boyut
    UygSimge { visible: hs.logo !== ""; anchors.fill: parent; boyut: hs.boyut; ad: hs.logo }
    Rectangle {
        visible: hs.logo === ""
        anchors.fill: parent; radius: Math.round(hs.boyut * 0.26)
        gradient: Gradient { GradientStop { position: 0; color: Qt.lighter(hs.renk, 1.18) } GradientStop { position: 1; color: hs.renk } }
        Simge { anchors.centerIn: parent; visible: hs.kod !== 0 || hs.harf === ""; kod: hs.kod || Tema.i.bulut; boyut: Math.round(hs.boyut * 0.58); color: "white" }
        Text { anchors.centerIn: parent; visible: hs.kod === 0 && hs.harf !== ""; text: hs.harf; color: "white"; font.family: Tema.yazi
               font.pixelSize: Math.round(hs.boyut * (hs.harf.length > 2 ? 0.3 : hs.harf.length > 1 ? 0.38 : 0.5)); font.weight: Font.Bold }
    }
}
