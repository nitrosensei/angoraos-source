import QtQuick
import Angora

// Apple Ev tarzı büyük dikey kaydırıcı (parlaklık, perde konumu, fan hızı, ses).
// Sürükleme göreli çalışır (parmağın yeri değeri zıplatmaz); kısa dokunuş o noktaya atlar; tekerlek de çalışır.
Item {
    id: k
    property real deger: 0                 // 0..1
    property color renk: "#FFCC00"
    property color simgeRenk: "#4D3B00"
    property int simge: 0
    property real adim: 0                  // 0: sürekli; ör. 0.2 → 5 basamak
    property bool etkin: true
    signal surukleniyor(real deger)
    signal birakildi(real deger)
    implicitWidth: 112
    implicitHeight: 290
    opacity: etkin ? 1 : 0.4

    readonly property real r: width * 0.28
    property real _gorunen: deger
    property bool _surukle: false
    onDegerChanged: if (!_surukle) _gorunen = deger
    Behavior on _gorunen { enabled: !k._surukle; NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }

    function _yuvarla(v) {
        v = Math.max(0, Math.min(1, v))
        return k.adim > 0 ? Math.round(v / k.adim) * k.adim : v
    }

    Rectangle {
        id: yol
        anchors.fill: parent
        radius: k.r
        color: Tema.koyu ? "#3A3A3C" : "#E3E3E8"
        border.color: Tema.koyu ? "#1AFFFFFF" : "#0F000000"
    }
    Rectangle {
        id: dolgu
        readonly property real h: Math.max(0, Math.min(k.height, k.height * k._gorunen))
        anchors.bottom: parent.bottom
        width: parent.width
        height: h
        visible: h > 0.5
        color: k.renk
        bottomLeftRadius: Math.min(k.r, h); bottomRightRadius: Math.min(k.r, h)
        topLeftRadius: Math.max(0, k.r - (k.height - h)); topRightRadius: topLeftRadius
        Behavior on color { ColorAnimation { duration: 200 } }
    }
    Simge {
        visible: k.simge !== 0
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom; anchors.bottomMargin: 22
        kod: k.simge; boyut: 30
        color: k._gorunen * k.height > 54 ? k.simgeRenk : (Tema.koyu ? "#8E8E93" : "#8E8E93")
    }
    MouseArea {
        anchors.fill: parent
        enabled: k.etkin
        cursorShape: Qt.PointingHandCursor
        property real basY: 0
        property real basDeger: 0
        property bool oynadi: false
        onPressed: (m) => { basY = m.y; basDeger = k._gorunen; oynadi = false }
        onPositionChanged: (m) => {
            if (!pressed) return
            if (!oynadi && Math.abs(m.y - basY) < 4) return
            oynadi = true; k._surukle = true
            var v = k._yuvarla(basDeger + (basY - m.y) / k.height)
            if (v !== k._gorunen) { k._gorunen = v; k.surukleniyor(v) }
        }
        onReleased: (m) => {
            if (!oynadi) { k._surukle = true; k._gorunen = k._yuvarla(1 - m.y / k.height); k.surukleniyor(k._gorunen) }
            k.birakildi(k._gorunen)
            k._surukle = false
        }
        onWheel: (w) => {
            var v = k._yuvarla(k._gorunen + (w.angleDelta.y > 0 ? 1 : -1) * (k.adim > 0 ? k.adim : 0.05))
            k._surukle = true; k._gorunen = v; k.surukleniyor(v); k.birakildi(v); k._surukle = false
        }
    }
}
