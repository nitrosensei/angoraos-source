import QtQuick
import Angora

// Ortası sıfır olan kaydırıcı (−1…1): dolgu ortadan değere doğru, sıfıra yakın bırakınca sıfıra oturur.
// Değeri dışarıdan bağlanır (deger), sürükleyince degisti(yeni) yayılır; bağlama hiç bozulmaz.
// Çift dokunuş sıfırlar. Klavye: ←/→ %5.
Item {
    id: k
    property real deger: 0
    property string ad: ""
    signal degisti(real yeni)
    implicitWidth: 200; implicitHeight: 30
    activeFocusOnTab: visible
    Accessible.role: Accessible.Slider
    Accessible.name: ad
    Accessible.description: Math.round(deger * 100).toString()
    Keys.onRightPressed: degisti(Math.min(1, deger + 0.05))
    Keys.onLeftPressed: degisti(Math.max(-1, deger - 0.05))
    readonly property real _x: (deger + 1) / 2 * iz.width
    Rectangle { id: iz; anchors.verticalCenter: parent.verticalCenter; x: 9; width: parent.width - 18; height: 4; radius: 2; color: "#48484A" }
    Rectangle { x: 9 + iz.width / 2 - 1; width: 2; height: 12; anchors.verticalCenter: parent.verticalCenter; color: "#80FFFFFF" }
    Rectangle {
        anchors.verticalCenter: parent.verticalCenter; height: 4; radius: 2; color: "#FFD60A"
        x: 9 + Math.min(k._x, iz.width / 2); width: Math.abs(k._x - iz.width / 2)
    }
    Rectangle {
        width: 20; height: 20; radius: 10; color: "white"; border.color: "#33000000"
        anchors.verticalCenter: parent.verticalCenter
        x: 9 + k._x - 10
        scale: ma.pressed ? 1.15 : 1
        Behavior on scale { NumberAnimation { duration: 100 } }
    }
    MouseArea {
        id: ma
        anchors.fill: parent; anchors.topMargin: -8; anchors.bottomMargin: -8
        preventStealing: true
        // Göreli sürükleme (iPadOS): dokunulan yere atlamaz, parmak ne kadar giderse değer o kadar değişir
        property real basX: 0
        property real basD: 0
        onPressed: (m) => { basX = m.x; basD = k.deger }
        onPositionChanged: (m) => {
            if (!pressed) return
            var d = Math.max(-1, Math.min(1, basD + (m.x - basX) / iz.width * 2))
            k.degisti(Math.abs(d) < 0.025 ? 0 : d)           // ortada hafif mıknatıs
        }
        onDoubleClicked: k.degisti(0)
    }
}
