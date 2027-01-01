import QtQuick
import Angora
// Tablo başlığı. kolonlar: [{k, ad, g (genişlik, 0: kalan), sag}]; sıralanabilirse tıklanır.
Rectangle {
    id: b
    property var kolonlar: []
    property string sirala: ""
    property bool azalan: false
    property bool tiklanir: false
    signal sec(string k)
    signal menu(real x, real y)
    width: parent ? parent.width : 0; height: Tema.yz(26)
    color: Tema.koyu ? "#0DFFFFFF" : "#08000000"
    Row {
        x: 10; height: parent.height
        Repeater {
            model: b.kolonlar
            Item {
                required property var modelData
                width: modelData.w; height: b.height
                Accessible.role: Accessible.ColumnHeader; Accessible.name: modelData.ad
                Accessible.onPressAction: if (b.tiklanir) b.sec(modelData.k)
                Yz { anchors.fill: parent; anchors.rightMargin: 12; boy: 11; color: Tema.metin2; font.weight: Font.DemiBold
                     horizontalAlignment: modelData.sag ? Text.AlignRight : Text.AlignLeft
                     text: modelData.ad + (b.sirala === modelData.k ? (b.azalan ? " ↓" : " ↑") : "") }
            }
        }
    }
    MouseArea {
        anchors.fill: parent; acceptedButtons: Qt.LeftButton | Qt.RightButton; enabled: b.tiklanir
        onClicked: function (e) {
            if (e.button === Qt.RightButton) { var q = mapToItem(null, e.x, e.y); b.menu(q.x, q.y); return }
            var x = 10
            for (var i = 0; i < b.kolonlar.length; i++) { x += b.kolonlar[i].w; if (e.x < x) { b.sec(b.kolonlar[i].k); return } }
        }
    }
    Rectangle { width: parent.width; height: 1; anchors.bottom: parent.bottom; color: Tema.cizgi }
}
