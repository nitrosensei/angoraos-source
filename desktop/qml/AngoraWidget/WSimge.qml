import QtQuick
import Angora

// MDI simgesi; renk verilmezse widget'ın birincil yazı rengi.
Text {
    property int kod: 0
    property int boyut: 16
    readonly property var kutu: { var p = parent; while (p && p.widgetKutu !== true) p = p.parent; return p }
    text: kod ? String.fromCodePoint(kod) : ""
    font.family: Tema.mdi
    font.pixelSize: boyut
    color: kutu ? kutu.metin : Tema.metin
    horizontalAlignment: Text.AlignHCenter
    verticalAlignment: Text.AlignVCenter
}
