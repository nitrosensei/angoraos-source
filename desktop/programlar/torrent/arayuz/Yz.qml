import QtQuick
import Angora
// Düz metin. Torrentten, izleyiciden ve eşlerden gelen hiçbir şey zengin metin olarak yorumlanmaz.
Text {
    property real boy: 12
    textFormat: Text.PlainText
    color: Tema.metin
    font.family: Tema.yazi; font.pixelSize: Tema.yz(boy)
    elide: Text.ElideRight
    verticalAlignment: Text.AlignVCenter
}
