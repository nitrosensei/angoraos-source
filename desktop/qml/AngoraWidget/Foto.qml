import QtQuick

// Akıllı kırpılmış fotoğraf: alanı doldurur, odak noktası (yüz / üçte bir) görünür kalır; yol değişince
// iki katman arasında yumuşak geçiş yapar. Döndürme bilgisi (EXIF) uygulanır.
Item {
    id: f
    property string yol
    property real odakX: 0.5
    property real odakY: 0.4
    property int gecis: 700
    readonly property bool hazir: (a.status === Image.Ready && a.opacity > 0.5) || (b.status === Image.Ready && b.opacity > 0.5)
    clip: true

    property bool aEtkin: true
    function _url(y) { return !y ? "" : (/^(file|https?|image|qrc):/.test(y) ? y : "file:///" + y.replace(/^\/+/, "")) }
    onYolChanged: {
        var hedef = aEtkin ? b : a
        if ((aEtkin ? a : b).source.toString() === _url(yol)) return
        hedef.source = _url(yol)
    }
    Component.onCompleted: a.source = _url(yol)

    component Katman: Image {
        id: k
        readonly property real s: implicitWidth > 0 ? Math.max(f.width / implicitWidth, f.height / implicitHeight) : 1
        width: implicitWidth * s; height: implicitHeight * s
        x: Math.max(f.width - width, Math.min(0, f.width / 2 - f.odakX * width))
        y: Math.max(f.height - height, Math.min(0, f.height / 2 - f.odakY * height))
        sourceSize: Qt.size(Math.max(f.width, f.height) * 2, Math.max(f.width, f.height) * 2)
        asynchronous: true; autoTransform: true; cache: false; smooth: true; mipmap: true
        fillMode: Image.Stretch
        opacity: 0
        Behavior on opacity { NumberAnimation { duration: f.gecis; easing.type: Easing.InOutQuad } }
    }
    Katman { id: a
        onStatusChanged: if (status === Image.Ready && source.toString() === f._url(f.yol)) { f.aEtkin = true; a.opacity = 1; b.opacity = 0 } }
    Katman { id: b
        onStatusChanged: if (status === Image.Ready && source.toString() === f._url(f.yol)) { f.aEtkin = false; b.opacity = 1; a.opacity = 0 } }
}
