import QtQuick
import Angora

// Yuvarlak köşeli ağ resmi (albüm kapağı vb.); yüklenemezse yedek simge gösterilir.
Item {
    id: y
    property string kaynak: ""
    property real radius: 14
    property int yedekSimge: 0
    property color zemin: Tema.koyu ? "#2C2C2E" : "#E5E5EA"
    property string _yuklu: ""
    function _yukle() { if (!kaynak) { _yuklu = ""; tuval.requestPaint(); return } tuval.loadImage(kaynak); if (tuval.isImageLoaded(kaynak)) tuval.yuklendi() }
    onKaynakChanged: Qt.callLater(_yukle)
    Component.onCompleted: Qt.callLater(_yukle)
    Rectangle { anchors.fill: parent; radius: y.radius; color: y.zemin
                Simge { anchors.centerIn: parent; visible: !y._yuklu; kod: y.yedekSimge; boyut: Math.min(parent.width, parent.height) * 0.38; color: Tema.metin3 } }
    Canvas {
        id: tuval
        anchors.fill: parent
        onImageLoaded: yuklendi()
        function yuklendi() { if (y.kaynak && isImageLoaded(y.kaynak)) { if (y._yuklu && y._yuklu !== y.kaynak) unloadImage(y._yuklu); y._yuklu = y.kaynak; requestPaint() } }
        onWidthChanged: requestPaint()
        onPaint: {
            var ctx = getContext("2d")
            ctx.reset()
            if (!y._yuklu || !isImageLoaded(y._yuklu)) return
            var im = ctx.createImageData(y._yuklu), iw = im.width, ih = im.height
            if (!iw || !ih) return
            if (width < 1 || height < 1) return
            var o = Math.max(width / iw, height / ih), sw = Math.min(iw, Math.floor(width / o)), sh = Math.min(ih, Math.floor(height / o))
            ctx.beginPath(); ctx.roundedRect(0, 0, width, height, y.radius, y.radius); ctx.clip()
            ctx.drawImage(y._yuklu, Math.floor((iw - sw) / 2), Math.floor((ih - sh) / 2), sw, sh, 0, 0, width, height)
        }
    }
}
