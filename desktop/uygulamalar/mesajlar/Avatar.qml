import QtQuick
import Angora

// Kişi / sohbet resmi: fotoğraf varsa yuvarlak kırpılmış, yoksa iMessage'daki gibi gri degrade üstünde baş harfler;
// harf de yoksa kişi silüeti. Grup sohbetinde silüet "kişiler" olur.
Item {
    id: a
    property string kaynak: ""          // yerel dosya yolu
    property string harf: ""
    property bool grup: false
    property int boyut: 40
    width: boyut; height: boyut
    property string _yuklu: ""
    readonly property string _url: kaynak ? (kaynak.indexOf("file:") === 0 ? kaynak : "file://" + kaynak) : ""
    function _yukle() { if (!_url) { _yuklu = ""; tuval.requestPaint(); return } tuval.loadImage(_url); if (tuval.isImageLoaded(_url)) tuval.yuklendi() }
    on_UrlChanged: Qt.callLater(_yukle)
    Component.onCompleted: Qt.callLater(_yukle)

    Rectangle {
        anchors.fill: parent; radius: width / 2
        visible: !a._yuklu
        gradient: Gradient {
            GradientStop { position: 0; color: Tema.koyu ? "#9EA3AE" : "#A9AEB9" }
            GradientStop { position: 1; color: Tema.koyu ? "#6C707A" : "#858A95" }
        }
        Text {
            anchors.centerIn: parent; visible: a.harf !== "" && !a.grup
            text: a.harf; color: "white"; font.family: Tema.yazi; font.weight: Font.DemiBold
            font.pixelSize: Math.round(a.boyut * (a.harf.length > 1 ? 0.38 : 0.44))
        }
        Simge {
            anchors.centerIn: parent; anchors.verticalCenterOffset: a.grup ? 0 : a.boyut * 0.06
            visible: a.harf === "" || a.grup
            kod: a.grup ? 0xF000E : 0xF0004; color: "white"; boyut: Math.round(a.boyut * (a.grup ? 0.56 : 0.72))
        }
    }
    Canvas {
        id: tuval
        anchors.fill: parent
        onImageLoaded: yuklendi()
        function yuklendi() { if (a._url && isImageLoaded(a._url)) { a._yuklu = a._url; requestPaint() } }
        onWidthChanged: requestPaint()
        onPaint: {
            var c = getContext("2d"); c.reset()
            if (!a._yuklu || !isImageLoaded(a._yuklu)) return
            var im = c.createImageData(a._yuklu), iw = im.width, ih = im.height
            if (!iw || !ih || width < 1) return
            var o = Math.max(width / iw, height / ih), sw = Math.min(iw, Math.floor(width / o)), sh = Math.min(ih, Math.floor(height / o))
            c.beginPath(); c.arc(width / 2, height / 2, width / 2, 0, Math.PI * 2); c.clip()
            c.drawImage(a._yuklu, Math.floor((iw - sw) / 2), Math.floor((ih - sh) / 2), sw, sh, 0, 0, width, height)
        }
    }
}
