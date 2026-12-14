import QtQuick
import "semboller.js" as Sembol
// Sembol: Simge { kod: Tema.i.wifi }
// Kodun Angora sembolü varsa (semboller.js, üretici simgeler/semboller.py) o çizilir; yoksa MDI yazı tipi glifi.
// Kök Text olarak kalır: glif saydam çizilir, böylece boyut/hiza/döndürme davranışı eskisiyle birebir aynıdır.
Text {
    id: s
    property int kod: 0
    property int boyut: 16
    readonly property string _govde: kod ? Sembol.govde(kod) : ""
    text: !kod ? "" : _govde ? '<font color="transparent">' + Tema.ikon(kod) + '</font>' : Tema.ikon(kod)
    textFormat: _govde ? Text.StyledText : Text.PlainText
    font.family: Tema.mdi
    font.pixelSize: boyut
    color: Tema.metin
    horizontalAlignment: Text.AlignHCenter
    verticalAlignment: Text.AlignVCenter
    Image {
        visible: s._govde !== ""
        anchors.centerIn: parent
        width: s.boyut; height: s.boyut
        sourceSize.width: s.boyut; sourceSize.height: s.boyut
        source: visible ? "data:image/svg+xml;base64," + Qt.btoa(Sembol.svg(s._govde, s.color)) : ""
        smooth: true
    }
}
