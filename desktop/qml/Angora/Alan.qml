import QtQuick
import QtQuick.Controls.Basic as C
// Metin alanı
C.TextField {
    id: a
    property int simge: 0
    property string ad: ""               // Sesli Anlatım adı; verilmezse Satir başlığı ya da yer tutucu yazı
    Accessible.name: a.ad !== "" ? a.ad : (a.parent && a.parent.parent && a.parent.parent.baslik !== undefined ? a.parent.parent.baslik : a.placeholderText)
    implicitWidth: 220
    implicitHeight: Math.max(30, Tema.yz(13) + 16)
    leftPadding: simge ? 30 : 10
    rightPadding: 10
    color: Tema.metin
    placeholderTextColor: Tema.metin3
    selectionColor: Tema.secim
    selectedTextColor: "white"
    font.family: Tema.yazi; font.pixelSize: Tema.yz(13)
    verticalAlignment: TextInput.AlignVCenter
    background: Rectangle {
        radius: 7
        color: Tema.koyu ? "#1C1C1E" : "#FFFFFF"
        border.width: a.activeFocus ? (Tema.odakVurgu ? 4 : 3) : 1
        border.color: a.activeFocus ? Tema.saydam(Tema.vurgu, Tema.odakVurgu ? 1 : 0.55) : Tema.kenar
        Simge { kod: a.simge; visible: a.simge !== 0; x: 9; anchors.verticalCenter: parent.verticalCenter; boyut: 15; color: Tema.metin2 }
    }
}
