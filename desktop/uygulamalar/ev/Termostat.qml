import QtQuick
import Angora

// Termostat halkası: 270°lik yay, sürüklenebilir hedef tutamağı, ortada hedef ve şimdiki sıcaklık.
Item {
    id: t
    property real hedef: NaN              // HA hedef bildirmiyorsa NaN: "—" gösterilir, sürükleme kapalı
    property real simdiki: NaN
    property real enAz: 7
    property real enCok: 35
    property real adim: 0.5
    property color renk: "#FF9F0A"
    property bool kapali: false
    readonly property bool bilinmiyor: isNaN(hedef)
    property string ustYazi: "Hedef"
    property string altYazi: ""
    signal degisti(real deger)
    signal birakildi(real deger)
    implicitWidth: 270; implicitHeight: 270

    readonly property real bas: 135          // derece (saat yönünde, 0 = sağ)
    readonly property real acikAci: 270
    readonly property real kalinlik: 22
    readonly property real yr: Math.min(width, height) / 2 - kalinlik / 2 - 4
    property real _gorunen: isNaN(hedef) ? enAz : hedef
    property bool _surukle: false
    onHedefChanged: if (!_surukle && !isNaN(hedef)) _gorunen = hedef

    function oran(v) { return Math.max(0, Math.min(1, (v - enAz) / Math.max(0.001, enCok - enAz))) }
    function yazi(v) { var s = (Math.round(v * 10) / 10).toString().replace(".", ","); return s + "°" }
    function yuvarla(v) { return Math.max(enAz, Math.min(enCok, Math.round(v / adim) * adim)) }
    function noktaAci(a) { var r = a * Math.PI / 180; return Qt.point(width / 2 + Math.cos(r) * yr, height / 2 + Math.sin(r) * yr) }

    Canvas {
        id: tuval
        anchors.fill: parent
        antialiasing: true
        property real o: t.oran(t._gorunen)
        property real so: isNaN(t.simdiki) ? -1 : t.oran(t.simdiki)
        property color r: t.renk
        property bool k: t.kapali || t.bilinmiyor
        property bool koyu: Tema.koyu
        onOChanged: requestPaint(); onSoChanged: requestPaint(); onRChanged: requestPaint(); onKChanged: requestPaint(); onKoyuChanged: requestPaint()
        onWidthChanged: requestPaint()
        onPaint: {
            var ctx = getContext("2d")
            ctx.reset()
            var cx = width / 2, cy = height / 2, b = t.bas * Math.PI / 180, top = t.acikAci * Math.PI / 180
            ctx.lineCap = "round"
            ctx.lineWidth = t.kalinlik
            ctx.strokeStyle = koyu ? "#3A3A3C" : "#E3E3E8"
            ctx.beginPath(); ctx.arc(cx, cy, t.yr, b, b + top, false); ctx.stroke()
            if (!k) {
                var g = ctx.createLinearGradient(0, height, width, 0)
                g.addColorStop(0, Qt.lighter(r, 1.25)); g.addColorStop(1, r)
                ctx.strokeStyle = g
                ctx.beginPath(); ctx.arc(cx, cy, t.yr, b, b + Math.max(0.001, top * o), false); ctx.stroke()
            }
            // Şimdiki sıcaklık: halkada küçük çentik
            if (so >= 0) {
                var a = b + top * so
                ctx.lineWidth = 3
                ctx.strokeStyle = koyu ? "#F5F5F7" : "#1D1D1F"
                ctx.globalAlpha = 0.55
                ctx.beginPath()
                ctx.moveTo(cx + Math.cos(a) * (t.yr - 8), cy + Math.sin(a) * (t.yr - 8))
                ctx.lineTo(cx + Math.cos(a) * (t.yr + 8), cy + Math.sin(a) * (t.yr + 8))
                ctx.stroke()
                ctx.globalAlpha = 1
            }
        }
    }
    Rectangle {
        visible: !t.kapali && !t.bilinmiyor
        readonly property point p: t.noktaAci(t.bas + t.acikAci * t.oran(t._gorunen))
        x: p.x - width / 2; y: p.y - height / 2
        width: t.kalinlik + 8; height: width; radius: width / 2
        color: "white"
        border.color: "#26000000"
    }
    Column {
        anchors.centerIn: parent
        spacing: 0
        Text { anchors.horizontalCenter: parent.horizontalCenter; text: t.ustYazi; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 13; font.weight: Font.Medium }
        Text { anchors.horizontalCenter: parent.horizontalCenter; text: t.kapali ? "Kapalı" : t.bilinmiyor ? "—" : t.yazi(t._gorunen); color: Tema.metin
               font.family: Tema.yazi; font.pixelSize: t.kapali ? 34 : 56; font.weight: Font.DemiBold }
        Text { anchors.horizontalCenter: parent.horizontalCenter; visible: t.altYazi !== ""; text: t.altYazi; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 13 }
    }
    MouseArea {
        anchors.fill: parent
        enabled: !t.kapali && !t.bilinmiyor
        property bool halkada: false
        function deger(m) {
            var a = Math.atan2(m.y - t.height / 2, m.x - t.width / 2) * 180 / Math.PI
            var g = (a - t.bas + 720) % 360
            if (g > t.acikAci) g = g > t.acikAci + (360 - t.acikAci) / 2 ? 0 : t.acikAci   // alttaki boşluk: en yakın uca
            return t.yuvarla(t.enAz + (t.enCok - t.enAz) * g / t.acikAci)
        }
        onPressed: (m) => {
            var dx = m.x - t.width / 2, dy = m.y - t.height / 2, r = Math.sqrt(dx * dx + dy * dy)
            halkada = Math.abs(r - t.yr) < t.kalinlik * 1.4
            if (!halkada) { m.accepted = false; return }
            t._surukle = true; var v = deger(m); if (v !== t._gorunen) { t._gorunen = v; t.degisti(v) }
        }
        onPositionChanged: (m) => { if (pressed && halkada) { var v = deger(m); if (v !== t._gorunen) { t._gorunen = v; t.degisti(v) } } }
        onReleased: { if (halkada) t.birakildi(t._gorunen); t._surukle = false }
        onWheel: (w) => { var v = t.yuvarla(t._gorunen + (w.angleDelta.y > 0 ? t.adim : -t.adim)); t._gorunen = v; t.degisti(v); t.birakildi(v) }
    }
}
