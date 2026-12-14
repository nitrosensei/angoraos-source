import QtQuick
Text {
    property int seviye: 1
    color: Tema.metin
    font.family: Tema.yazi
    font.pixelSize: Tema.yz(seviye === 1 ? 22 : seviye === 2 ? 17 : 14)
    font.weight: Font.Bold
    Accessible.role: Accessible.Heading
    Accessible.name: text
}
