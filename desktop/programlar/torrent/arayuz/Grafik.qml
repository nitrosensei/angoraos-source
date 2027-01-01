import QtQuick
import Angora
import "bicim.js" as B
// Hız grafiği: indirme (dolgulu) ve yükleme. anahtar boşsa bütün torrentler.
Item {
    id: g
    property string anahtar: ""
    property int saniye: 120
    property bool sade: false            // kenar çubuğundaki küçük sürüm: eksen yok
    property real tavan: 1
    readonly property color indRenk: B.IND
    readonly property color yukRenk: B.yuk(Tema)
    Accessible.role: Accessible.Graphic
    Accessible.name: "Hız grafiği, en yüksek " + B.hiz0(tavan)
    onAnahtarChanged: cizim.requestPaint()
    onSaniyeChanged: cizim.requestPaint()
    Connections { target: T; enabled: g.visible; function onDegisti() { cizim.requestPaint() } }
    onVisibleChanged: if (visible) cizim.requestPaint()
    Repeater {
        model: g.sade ? 0 : 5
        Item {
            required property int index
            y: Math.round(cizim.y + cizim.height * index / 4); width: g.width
            Rectangle { x: cizim.x; width: cizim.width; height: 1; color: Tema.cizgi; opacity: 0.7 }
            Yz { width: cizim.x - 8; horizontalAlignment: Text.AlignRight; y: -height / 2; boy: 10; color: Tema.metin2; text: B.hiz0(g.tavan * (4 - index) / 4) }
        }
    }
    Canvas {
        id: cizim
        x: g.sade ? 0 : Tema.yz(74); y: g.sade ? 0 : 8
        width: parent.width - x - (g.sade ? 0 : 6); height: parent.height - y - (g.sade ? 0 : 22)
        onWidthChanged: requestPaint()
        onHeightChanged: requestPaint()
        onPaint: {
            var c = getContext("2d"); c.reset()
            var d = T.hizlar(g.anahtar, g.saniye), en = 20000
            for (var s = 0; s < 2; s++) for (var i = 0; i < d[s].length; i++) en = Math.max(en, d[s][i])
            // Tavan yuvarlak bir sayı: 1, 2 ya da 5'in katı
            var k = Math.pow(10, Math.floor(Math.log(en) / Math.LN10)), o = en / k
            en = (o <= 1 ? 1 : o <= 2 ? 2 : o <= 5 ? 5 : 10) * k
            if (g.tavan !== en) g.tavan = en
            var adim = width / Math.max(1, g.saniye - 1)
            for (s = 1; s >= 0; s--) {
                var l = d[s], n = l.length, renk = s ? g.yukRenk : g.indRenk
                if (n < 2) continue
                var x0 = width - (n - 1) * adim, yy = function (v) { return 1 + (height - 2) * (1 - v / en) }
                c.beginPath(); c.moveTo(x0, yy(l[0]))
                for (i = 1; i < n; i++) c.lineTo(x0 + i * adim, yy(l[i]))
                c.lineWidth = g.sade ? 1.3 : 1.8; c.strokeStyle = renk; c.stroke()
                if (!s) { c.lineTo(width, height); c.lineTo(x0, height); c.closePath(); c.fillStyle = Qt.alpha(renk, 0.16); c.fill() }
            }
        }
    }
    Yz { visible: !g.sade; x: cizim.x; anchors.bottom: parent.bottom; boy: 10; color: Tema.metin2; text: g.saniye >= 120 ? g.saniye / 60 + " dakika önce" : g.saniye + " saniye önce" }
    Yz { visible: !g.sade; anchors.right: parent.right; anchors.rightMargin: 6; anchors.bottom: parent.bottom; boy: 10; color: Tema.metin2; text: "şimdi" }
}
