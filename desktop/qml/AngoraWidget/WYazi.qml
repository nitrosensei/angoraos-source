import QtQuick
import Angora

// Widget yazısı: tur 1 birincil, 2 ikincil, 3 üçüncül renk; renkler en yakın WidgetKutu'dan gelir.
Text {
    id: y
    property int tur: 1
    property int boyut: 13
    property int kalinlik: Font.Normal
    readonly property var kutu: { var p = parent; while (p && p.widgetKutu !== true) p = p.parent; return p }
    color: !kutu ? Tema.metin : tur === 2 ? kutu.metin2 : tur === 3 ? kutu.metin3 : kutu.metin
    font.family: Tema.yazi
    font.pixelSize: boyut
    font.weight: kalinlik
    font.features: { "tnum": 1 }
    elide: Text.ElideRight
    maximumLineCount: 1
    textFormat: Text.PlainText
}
