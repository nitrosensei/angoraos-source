import QtQuick
import Angora

// Ölçüm kartı: büyük sayı ve son bir dakikanın çizgisi.
Rectangle {
    id: g
    property string baslik
    property string deger
    property string birim
    property string alt
    property var gecmis: []
    property real tavan: 100
    property color renk: Tema.vurgu
    height: 118; radius: 12; color: Tema.yuzey; border.color: Tema.cizgi; clip: true
    Accessible.role: Accessible.StaticText
    Accessible.name: baslik + " " + deger + " " + birim
    onGecmisChanged: c.requestPaint()
    onRenkChanged: c.requestPaint()
    Canvas {
        id: c
        anchors.fill: parent; anchors.margins: 1; anchors.topMargin: 62
        onPaint: {
            var x = getContext("2d"), n = g.gecmis; x.reset(); if (n.length < 2) return
            x.beginPath()
            for (var i = 0; i < n.length; i++) { var a = width * (60 - n.length + i) / 59, b = height - 3 - Math.min(1, n[i] / g.tavan) * (height - 8); i ? x.lineTo(a, b) : x.moveTo(a, b) }
            x.strokeStyle = g.renk; x.lineWidth = 2; x.stroke()
            x.lineTo(width, height); x.lineTo(width * (60 - n.length) / 59, height); x.closePath(); x.fillStyle = Qt.alpha(g.renk, 0.14); x.fill()
        }
    }
    Text { x: 14; y: 11; text: g.baslik; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: Tema.yz(12); Accessible.ignored: true }
    Row { x: 14; y: 27; spacing: 4
        Text { id: b; text: g.deger; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: Tema.yz(25); font.weight: Font.Bold; Accessible.ignored: true }
        Text { text: g.birim; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: Tema.yz(12); anchors.baseline: b.baseline; Accessible.ignored: true } }
    Text { anchors.right: parent.right; anchors.rightMargin: 14; y: 12; text: g.alt; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: Tema.yz(11) }
}
