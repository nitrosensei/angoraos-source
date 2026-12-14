import QtQuick
import Angora

// Öğe simgesi: site adının baş harfi, siteye özgü renkte yumuşak kare. Wi‑Fi, kod ve not için kendi glifleri.
// (Site logoları internetten çekilmez: hangi sitelere hesabınız olduğu kimseye gitmesin.)
Rectangle {
    id: k
    property var oge: ({})
    property int boyut: 32
    property int kod: 0                // verilirse harf yerine glif
    width: boyut; height: boyut
    radius: Math.round(boyut * 0.24)
    readonly property color renk: kod ? (oge.renk || Tema.gri) : (oge.renk || Tema.gri)
    gradient: Gradient {
        GradientStop { position: 0; color: Qt.lighter(k.renk, 1.22) }
        GradientStop { position: 1; color: k.renk }
    }
    Text {
        anchors.centerIn: parent
        visible: !k.kod
        text: k.oge.harf || "?"
        color: "white"; font.family: Tema.yazi; font.weight: Font.Bold
        font.pixelSize: Math.round(k.boyut * 0.46)
    }
    Simge { anchors.centerIn: parent; visible: k.kod !== 0; kod: k.kod; boyut: Math.round(k.boyut * 0.58); color: "white" }
}
