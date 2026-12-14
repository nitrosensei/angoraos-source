import QtQuick
import QtQuick.Controls.Basic as C
import Angora

Satir {
    id: als
    property alias metin: al.text
    property alias yer: al.placeholderText
    property bool parola: false
    property bool mono: false
    property int genislik: 260
    signal duzenlendi(string m)
    signal onaylandi
    function odakla() { al.forceActiveFocus() }
    Alan { id: al; width: als.genislik; echoMode: als.parola ? TextInput.Password : TextInput.Normal
           font.family: als.mono ? Tema.mono : Tema.yazi; font.pixelSize: als.mono ? 12 : 13
           onTextEdited: als.duzenlendi(text); onAccepted: als.onaylandi() }
}
