import QtQuick
import Angora

// Doğrulama kodunun kalan süresi: saat yönünde boşalan halka (son 5 saniyede kırmızı).
Canvas {
    id: h
    property real kalan: 30
    property real periyot: 30
    property int boyut: 18
    property color renk: Tema.vurgu
    property color iz: Tema.cizgi
    width: boyut; height: boyut
    readonly property bool azKaldi: kalan <= 5
    onKalanChanged: requestPaint()
    onRenkChanged: requestPaint()
    Connections { target: Tema; function onKoyuChanged() { h.requestPaint() } function onVurguChanged() { h.requestPaint() } }
    onPaint: {
        var c = getContext("2d"); c.reset()
        var r = width / 2 - 1.5
        c.lineWidth = 3
        c.strokeStyle = iz
        c.beginPath(); c.arc(width / 2, height / 2, r, 0, Math.PI * 2); c.stroke()
        c.strokeStyle = azKaldi && Qt.colorEqual(renk, Tema.vurgu) ? Tema.kirmizi : renk
        c.lineCap = "round"
        c.beginPath()
        c.arc(width / 2, height / 2, r, -Math.PI / 2, -Math.PI / 2 + Math.PI * 2 * Math.max(0.001, kalan / periyot))
        c.stroke()
    }
}
