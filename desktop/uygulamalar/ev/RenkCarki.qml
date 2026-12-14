import QtQuick
import Angora

// Renk tekerleği: açı = ton (0..360), merkezden uzaklık = doygunluk (0..1). Piksel piksel bir kez çizilir.
Item {
    id: c
    property real ton: 0
    property real doygunluk: 0
    signal secildi(real ton, real doygunluk)
    implicitWidth: 220; implicitHeight: 220
    readonly property real yaricap: Math.min(width, height) / 2

    function rgb(h, s, v) {
        var i = Math.floor(h / 60) % 6, f = h / 60 - Math.floor(h / 60)
        var p = v * (1 - s), q = v * (1 - f * s), t = v * (1 - (1 - f) * s)
        return [[v, t, p], [q, v, p], [p, v, t], [p, q, v], [t, p, v], [v, p, q]][i]
    }

    Canvas {
        id: tuval
        anchors.fill: parent
        renderStrategy: Canvas.Immediate
        onPaint: {
            var ctx = getContext("2d")
            var n = Math.floor(Math.min(width, height))
            if (n <= 0) return
            ctx.reset()
            var img = ctx.createImageData(n, n), d = img.data, R = n / 2
            for (var y = 0; y < n; y++) {
                for (var x = 0; x < n; x++) {
                    var dx = x + 0.5 - R, dy = y + 0.5 - R, r = Math.sqrt(dx * dx + dy * dy), o = (y * n + x) * 4
                    if (r > R) { d[o + 3] = 0; continue }
                    var h = (Math.atan2(dy, dx) * 180 / Math.PI + 360) % 360
                    var k = c.rgb(h, Math.min(1, r / R), 1)
                    d[o] = k[0] * 255; d[o + 1] = k[1] * 255; d[o + 2] = k[2] * 255
                    d[o + 3] = Math.max(0, Math.min(255, (R - r) * 255))     // kenar yumuşatma
                }
            }
            ctx.drawImage(img, 0, 0)
        }
        onWidthChanged: requestPaint()
        onHeightChanged: requestPaint()
    }
    Rectangle {
        id: tutamak
        width: 30; height: 30; radius: 15
        readonly property real a: c.ton * Math.PI / 180
        x: c.yaricap + Math.cos(a) * c.doygunluk * c.yaricap - width / 2
        y: c.yaricap + Math.sin(a) * c.doygunluk * c.yaricap - height / 2
        color: { var k = c.rgb(c.ton % 360, c.doygunluk, 1); return Qt.rgba(k[0], k[1], k[2], 1) }
        border.width: 3; border.color: "white"
        Rectangle { anchors.fill: parent; anchors.margins: -1; radius: width / 2; color: "transparent"; border.color: "#40000000" }
    }
    MouseArea {
        anchors.fill: parent
        cursorShape: Qt.CrossCursor
        function sec(m) {
            var dx = m.x - c.yaricap, dy = m.y - c.yaricap
            c.ton = (Math.atan2(dy, dx) * 180 / Math.PI + 360) % 360
            c.doygunluk = Math.min(1, Math.sqrt(dx * dx + dy * dy) / c.yaricap)
            c.secildi(c.ton, c.doygunluk)
        }
        onPressed: (m) => sec(m)
        onPositionChanged: (m) => { if (pressed) sec(m) }
    }
}
