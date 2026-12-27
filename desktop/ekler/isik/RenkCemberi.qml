import QtQuick
import Angora

// Renk çemberi: açı renk, merkeze uzaklık doygunluk. Klavye: ←/→ renk, ↑/↓ doygunluk.
Item {
    id: r
    property color renk: "white"
    signal secildi(color renk)
    implicitWidth: 168; implicitHeight: 168
    readonly property real _y: Math.min(width, height) / 2
    readonly property real _ton: renk.hsvHue < 0 ? 0 : renk.hsvHue
    function _al(mx, my) {
        var dx = mx - width / 2, dy = my - height / 2
        r.secildi(Qt.hsva((Math.atan2(dy, dx) / (2 * Math.PI) + 1) % 1, Math.min(1, Math.hypot(dx, dy) / _y), 1, 1))
    }
    function _kay(t, d) { r.secildi(Qt.hsva((_ton + t + 1) % 1, Math.max(0, Math.min(1, renk.hsvSaturation + d)), 1, 1)) }
    activeFocusOnTab: true
    Accessible.role: Accessible.Slider
    Accessible.name: "Renk çemberi"
    Keys.onLeftPressed: _kay(-0.02, 0)
    Keys.onRightPressed: _kay(0.02, 0)
    Keys.onUpPressed: _kay(0, 0.05)
    Keys.onDownPressed: _kay(0, -0.05)
    Canvas {
        anchors.fill: parent
        onPaint: {
            var x = getContext("2d"), m = width / 2, y = r._y
            x.reset(); x.beginPath(); x.arc(m, height / 2, y, 0, 2 * Math.PI); x.clip()
            var k = x.createConicalGradient(m, height / 2, 0)
            for (var i = 0; i <= 12; i++) k.addColorStop(i / 12, Qt.hsva((1 - i / 12) % 1, 1, 1, 1))
            x.fillStyle = k; x.fillRect(0, 0, width, height)
            var b = x.createRadialGradient(m, height / 2, 0, m, height / 2, y)
            b.addColorStop(0, "#FFFFFFFF"); b.addColorStop(1, "#00FFFFFF")
            x.fillStyle = b; x.fillRect(0, 0, width, height)
        }
    }
    Rectangle { anchors.centerIn: parent; width: 2 * r._y; height: width; radius: width / 2; color: "transparent"; border.color: Tema.kenar }
    Rectangle {
        width: 20; height: 20; radius: 10; color: Qt.hsva(r._ton, r.renk.hsvSaturation, 1, 1); border.color: "white"; border.width: 3
        x: r.width / 2 + Math.cos(r._ton * 2 * Math.PI) * r.renk.hsvSaturation * (r._y - 6) - 10
        y: r.height / 2 + Math.sin(r._ton * 2 * Math.PI) * r.renk.hsvSaturation * (r._y - 6) - 10
        Rectangle { anchors.fill: parent; anchors.margins: -1; radius: 11; color: "transparent"; border.color: "#60000000" }
    }
    OdakHalkasi { radius: r._y + 3 }
    MouseArea { anchors.fill: parent; preventStealing: true; onPressed: (e) => r._al(e.x, e.y); onPositionChanged: (e) => r._al(e.x, e.y) }
}
