import QtQuick
import Angora

// Fan eğrisi: 5 nokta sürüklenir (yatay sıcaklık 25-100 °C, dikey hız %0-100). Klavye: ←/→ sıcaklık, ↑/↓ hız.
Item {
    id: e
    property var noktalar: []
    property real sicaklik: -1
    property color renk: Tema.vurgu
    signal degisti(var noktalar)
    property var _g: noktalar
    onNoktalarChanged: _g = noktalar
    implicitHeight: 210
    function px(t) { return 34 + (t - 25) / 75 * (width - 48) }
    function py(f) { return 10 + (100 - f) / 100 * (height - 36) }
    function tasi(i, t, f) {
        var n = _g.map(function (x) { return [x[0], x[1]] })
        n[i] = [Math.round(Math.max(i ? n[i - 1][0] + 1 : 25, Math.min(i < 4 ? n[i + 1][0] - 1 : 100, t))),
                Math.round(Math.max(i ? n[i - 1][1] : 0, Math.min(i < 4 ? n[i + 1][1] : 100, f)))]
        _g = n
    }
    on_GChanged: tuval.requestPaint()
    Repeater { model: [0, 25, 50, 75, 100]
        Item { required property int modelData; width: e.width
            Rectangle { x: 34; y: e.py(modelData); width: e.width - 48; height: 1; color: Tema.cizgi }
            Text { x: 0; width: 28; y: e.py(modelData) - 7; horizontalAlignment: Text.AlignRight; text: "%" + modelData; color: Tema.metin3; font.family: Tema.yazi; font.pixelSize: 10 } } }
    Repeater { model: [30, 40, 50, 60, 70, 80, 90, 100]
        Text { required property int modelData; x: e.px(modelData) - 14; width: 28; y: e.height - 18; horizontalAlignment: Text.AlignHCenter; text: modelData + "°"; color: Tema.metin3; font.family: Tema.yazi; font.pixelSize: 10 } }
    Rectangle { visible: e.sicaklik >= 25; x: e.px(Math.min(100, e.sicaklik)); y: 10; width: 2; height: e.height - 36; color: Qt.alpha(Tema.metin, 0.35) }
    Canvas {
        id: tuval
        anchors.fill: parent
        onWidthChanged: requestPaint()
        Connections { target: e; function onRenkChanged() { tuval.requestPaint() } }
        onPaint: {
            var x = getContext("2d"), n = e._g; x.reset(); if (n.length < 5) return
            x.beginPath(); x.moveTo(e.px(25), e.py(n[0][1]))
            for (var i = 0; i < 5; i++) x.lineTo(e.px(n[i][0]), e.py(n[i][1]))
            x.lineTo(e.px(100), e.py(n[4][1])); x.strokeStyle = e.renk; x.lineWidth = 2.5; x.stroke()
            x.lineTo(e.px(100), e.py(0)); x.lineTo(e.px(25), e.py(0)); x.closePath(); x.fillStyle = Qt.alpha(e.renk, 0.16); x.fill()
        }
    }
    Repeater {
        model: e._g.length === 5 ? 5 : 0
        Rectangle {
            id: n
            required property int index
            readonly property var nokta: e._g[index] || [25, 0]
            x: e.px(nokta[0]) - 8; y: e.py(nokta[1]) - 8; width: 16; height: 16; radius: 8; color: "white"; border.color: e.renk; border.width: 3
            activeFocusOnTab: true
            Accessible.role: Accessible.Slider
            Accessible.name: (index + 1) + ". nokta: " + nokta[0] + " derecede yüzde " + nokta[1]
            function klavye(t, f) { e.tasi(index, nokta[0] + t, nokta[1] + f); e.degisti(e._g) }
            Keys.onLeftPressed: klavye(-1, 0)
            Keys.onRightPressed: klavye(1, 0)
            Keys.onUpPressed: klavye(0, 2)
            Keys.onDownPressed: klavye(0, -2)
            OdakHalkasi { radius: 11 }
            Text { visible: nf.containsMouse || nf.pressed || n.activeFocus; anchors.horizontalCenter: parent.horizontalCenter; y: n.y > 26 ? -18 : 20
                   text: n.nokta[0] + "° · %" + n.nokta[1]; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 11; font.weight: Font.DemiBold }
            MouseArea { id: nf; anchors.fill: parent; anchors.margins: -6; hoverEnabled: true; preventStealing: true
                onPositionChanged: (m) => { if (pressed) { var k = mapToItem(e, m.x, m.y); e.tasi(n.index, 25 + (k.x - 34) / (e.width - 48) * 75, 100 - (k.y - 10) / (e.height - 36) * 100) } }
                onReleased: e.degisti(e._g) }
        }
    }
}
