import QtQuick
import Angora

// macOS pencere sekmeleri: eşit genişlikte sekmeler, etkin olan kağıt renginde; kapatma düğmesi üzerine gelince
// solda belirir, kaydedilmemiş belgede yerinde nokta durur. Orta tık sekmeyi kapatır. Sağda yeni sekme (+).
Rectangle {
    id: c
    required property Renkler renk
    property var belgeler: []
    property int etkin: 0
    signal sec(int i)
    signal kapat(int i)
    signal yeni
    height: 30
    color: Tema.koyu ? Qt.darker(Tema.zemin, 1.18) : Qt.darker(Tema.zemin, 1.045)
    Accessible.role: Accessible.PageTabList
    Accessible.name: "Sekmeler"
    readonly property real sekmeGenislik: belgeler.length ? (width - arti.width) / belgeler.length : width

    Row {
        id: satir
        height: parent.height
        Repeater {
            model: c.belgeler
            Item {
                id: s
                required property var modelData
                required property int index
                readonly property bool secili: index === c.etkin
                width: c.sekmeGenislik; height: c.height
                Accessible.role: Accessible.PageTab
                Accessible.name: modelData.ad + (modelData.degisti ? ", düzenlendi" : "")
                Accessible.selected: secili
                Accessible.onPressAction: c.sec(index)
                Rectangle {
                    anchors.fill: parent
                    color: s.secili ? c.renk.kagit : (fa.containsMouse ? Tema.uzerinde : "transparent")
                }
                // Ayraç çizgileri (etkin sekmenin yanında görünmez)
                Rectangle { visible: s.index > 0 && !s.secili && s.index - 1 !== c.etkin; width: 1; height: parent.height - 12
                            anchors.verticalCenter: parent.verticalCenter; color: Tema.cizgi }
                Rectangle { visible: !s.secili; width: parent.width; height: 1; anchors.bottom: parent.bottom; color: Tema.cizgi }
                Rectangle { visible: s.secili && Tema.yuksekKarsitlik; width: parent.width; height: 2; color: Tema.vurgu }
                Text {
                    anchors.centerIn: parent
                    width: Math.min(implicitWidth, parent.width - 56)
                    text: s.modelData.ad
                    elide: Text.ElideMiddle
                    color: s.secili ? Tema.metin : Tema.metin2
                    font.family: Tema.yazi; font.pixelSize: Tema.yz(12); font.weight: s.secili ? Font.Medium : Font.Normal
                }
                // Kapat düğmesi / kaydedilmemiş noktası
                Rectangle {
                    id: kd
                    x: 8; anchors.verticalCenter: parent.verticalCenter
                    width: 18; height: 18; radius: 4
                    color: km.containsMouse ? Tema.uzerinde : "transparent"
                    visible: fa.containsMouse || km.containsMouse || s.modelData.degisti
                    Simge { anchors.centerIn: parent; visible: fa.containsMouse || km.containsMouse; kod: Tema.i.kapat; boyut: 13; color: Tema.metin2 }
                    Rectangle { anchors.centerIn: parent; visible: !(fa.containsMouse || km.containsMouse) && s.modelData.degisti
                                width: 7; height: 7; radius: 3.5; color: Tema.metin2 }
                    MouseArea { id: km; anchors.fill: parent; hoverEnabled: true; onClicked: c.kapat(s.index)
                                Accessible.role: Accessible.Button; Accessible.name: "Sekmeyi kapat" }
                }
                MouseArea {
                    id: fa
                    anchors.fill: parent; z: -1
                    hoverEnabled: true
                    acceptedButtons: Qt.LeftButton | Qt.MiddleButton
                    onClicked: (m) => { if (m.button === Qt.MiddleButton) c.kapat(s.index); else c.sec(s.index) }
                }
            }
        }
    }
    Item {
        id: arti
        anchors.right: parent.right
        width: 34; height: parent.height
        Rectangle { width: 1; height: parent.height - 12; anchors.verticalCenter: parent.verticalCenter; color: Tema.cizgi }
        Rectangle { width: parent.width; height: 1; anchors.bottom: parent.bottom; color: Tema.cizgi }
        SimgeDugme { anchors.centerIn: parent; width: 26; height: 22; kod: Tema.i.arti; boyut: 16; ipucu: "Yeni sekme (Ctrl+T)"
                     onTiklandi: c.yeni() }
    }
}
