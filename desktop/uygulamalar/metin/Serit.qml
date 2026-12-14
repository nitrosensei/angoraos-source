import QtQuick
import Angora

// Belgenin üstünde ince bilgi şeridi (macOS'taki "dosya değişti" uyarısı gibi): simge, açıklama, düğmeler.
Rectangle {
    id: s
    required property Renkler renk
    property string yazi
    property int simge: 0
    property bool uyari: false
    property var dugmeler: []           // [{ yazi, birincil, eylem }]
    width: parent ? parent.width : 400
    height: visible ? Math.max(40, satir.implicitHeight + 14) : 0
    color: uyari ? renk.uyariSerit : renk.serit
    Accessible.role: Accessible.AlertMessage
    Accessible.name: s.yazi
    Row {
        id: satir
        x: 14; width: parent.width - 28
        anchors.verticalCenter: parent.verticalCenter
        spacing: 10
        Simge { id: sm; kod: s.simge; visible: s.simge !== 0; boyut: Tema.yz(17); anchors.verticalCenter: parent.verticalCenter
                color: s.uyari ? (Tema.koyu ? Tema.turuncu : Qt.darker(Tema.turuncu, 1.45)) : Tema.metin2 }
        Text {
            width: satir.width - (sm.visible ? sm.width + 10 : 0) - dg.width - 10
            anchors.verticalCenter: parent.verticalCenter
            text: s.yazi; wrapMode: Text.WordWrap
            color: Tema.metin; font.family: Tema.yazi; font.pixelSize: Tema.yz(12)
        }
        Row {
            id: dg
            spacing: 6; anchors.verticalCenter: parent.verticalCenter
            Repeater {
                model: s.dugmeler
                Dugme { required property var modelData; yazi: modelData.yazi; birincil: !!modelData.birincil
                        implicitHeight: 26; onTiklandi: modelData.eylem() }
            }
        }
    }
    Rectangle { width: parent.width; height: 1; anchors.bottom: parent.bottom; color: Tema.cizgi }
}
