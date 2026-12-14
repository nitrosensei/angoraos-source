import QtQuick
import Angora

// Yuvarlak köşeli fotoğraf (baloncuk içindeki resim). Henüz inmediyse soluk zemin üstünde dönen gösterge.
Item {
    id: g
    property string kaynak: ""
    property real radius: 17
    readonly property string _url: kaynak ? (kaynak.indexOf("file:") === 0 ? kaynak : "file://" + kaynak) : ""
    property string _yuklu: ""
    function _yukle() { if (!_url) { _yuklu = ""; tuval.requestPaint(); return } tuval.loadImage(_url); if (tuval.isImageLoaded(_url)) tuval.yuklendi() }
    on_UrlChanged: Qt.callLater(_yukle)
    Component.onCompleted: Qt.callLater(_yukle)
    Rectangle {
        anchors.fill: parent; radius: g.radius; visible: !g._yuklu
        color: Tema.koyu ? "#2C2C2E" : "#E5E5EA"
        Simge { anchors.centerIn: parent; kod: 0xF0772; boyut: 22; color: Tema.metin3
                RotationAnimation on rotation { running: !g._yuklu && g.visible; from: 0; to: 360; duration: 900; loops: Animation.Infinite } }
    }
    Canvas {
        id: tuval
        anchors.fill: parent
        onImageLoaded: yuklendi()
        function yuklendi() { if (g._url && isImageLoaded(g._url)) { g._yuklu = g._url; requestPaint() } }
        onWidthChanged: requestPaint()
        onHeightChanged: requestPaint()
        onPaint: {
            var c = getContext("2d"); c.reset()
            if (!g._yuklu || !isImageLoaded(g._yuklu)) return
            var im = c.createImageData(g._yuklu), iw = im.width, ih = im.height
            if (!iw || !ih || width < 1 || height < 1) return
            var o = Math.max(width / iw, height / ih), sw = Math.min(iw, Math.floor(width / o)), sh = Math.min(ih, Math.floor(height / o))
            c.beginPath(); c.roundedRect(0, 0, width, height, g.radius, g.radius); c.clip()
            c.drawImage(g._yuklu, Math.floor((iw - sw) / 2), Math.floor((ih - sh) / 2), sw, sh, 0, 0, width, height)
        }
    }
}
