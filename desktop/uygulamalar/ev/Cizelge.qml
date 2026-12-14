import QtQuick
import Angora

// Algılayıcı geçmişi: yumuşak çizgi + altı degrade dolgu; en düşük / en yüksek ve zaman etiketleri.
Item {
    id: c
    property var noktalar: []              // [[zaman_ms, değer]]
    property color renk: Tema.vurgu
    property string birim: ""
    property bool yukleniyor: false
    implicitWidth: 380; implicitHeight: 150

    readonly property var aralik: {
        var az = Infinity, cok = -Infinity
        for (var i = 0; i < noktalar.length; i++) { az = Math.min(az, noktalar[i][1]); cok = Math.max(cok, noktalar[i][1]) }
        if (!isFinite(az)) return [0, 1]
        if (cok - az < 0.5) { az -= 0.5; cok += 0.5 }
        return [az, cok]
    }
    function bicim(v) { var s = (Math.round(v * 10) / 10).toString().replace(".", ","); return s + (c.birim === "°C" || c.birim === "°F" ? "°" : c.birim === "%" ? "%" : (c.birim ? " " + c.birim : "")) }

    Canvas {
        id: tuval
        x: 0; y: 6; width: parent.width - 44; height: parent.height - 30
        property var n: c.noktalar
        property color r: c.renk
        onNChanged: requestPaint(); onRChanged: requestPaint(); onWidthChanged: requestPaint()
        onPaint: {
            var ctx = getContext("2d")
            ctx.reset()
            var l = c.noktalar
            ctx.strokeStyle = Tema.koyu ? "#2CFFFFFF" : "#18000000"
            ctx.lineWidth = 1
            for (var g = 0; g <= 2; g++) { var gy = Math.round(height * g / 2) + 0.5; ctx.beginPath(); ctx.moveTo(0, gy); ctx.lineTo(width, gy); ctx.stroke() }
            if (l.length < 2) return
            var t0 = l[0][0], t1 = l[l.length - 1][0], az = c.aralik[0], cok = c.aralik[1]
            function px(p) { return (p[0] - t0) / Math.max(1, t1 - t0) * width }
            function py(p) { return height - 4 - (p[1] - az) / (cok - az) * (height - 8) }
            ctx.beginPath()
            ctx.moveTo(px(l[0]), py(l[0]))
            for (var i = 1; i < l.length; i++) {
                var a = l[i - 1], b = l[i], mx = (px(a) + px(b)) / 2
                ctx.bezierCurveTo(mx, py(a), mx, py(b), px(b), py(b))
            }
            ctx.lineWidth = 2.5; ctx.lineJoin = "round"; ctx.strokeStyle = r
            ctx.stroke()
            ctx.lineTo(width, height); ctx.lineTo(0, height); ctx.closePath()
            var dg = ctx.createLinearGradient(0, 0, 0, height)
            dg.addColorStop(0, Qt.rgba(r.r, r.g, r.b, 0.32)); dg.addColorStop(1, Qt.rgba(r.r, r.g, r.b, 0))
            ctx.fillStyle = dg
            ctx.fill()
            var son = l[l.length - 1]
            ctx.fillStyle = r
            ctx.beginPath(); ctx.arc(px(son), py(son), 4, 0, Math.PI * 2); ctx.fill()
        }
    }
    Text { anchors.right: parent.right; y: tuval.y - 6; visible: c.noktalar.length > 1; text: c.bicim(c.aralik[1]); color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 11 }
    Text { anchors.right: parent.right; y: tuval.y + tuval.height - 10; visible: c.noktalar.length > 1; text: c.bicim(c.aralik[0]); color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 11 }
    Text { x: 0; anchors.bottom: parent.bottom; text: "24 sa önce"; color: Tema.metin3; font.family: Tema.yazi; font.pixelSize: 11 }
    Text { x: tuval.width - width; anchors.bottom: parent.bottom; text: "Şimdi"; color: Tema.metin3; font.family: Tema.yazi; font.pixelSize: 11 }
    Text { anchors.centerIn: tuval; visible: c.noktalar.length < 2; text: c.yukleniyor ? "Geçmiş yükleniyor…" : "Geçmiş verisi yok"; color: Tema.metin3; font.family: Tema.yazi; font.pixelSize: 12 }
}
