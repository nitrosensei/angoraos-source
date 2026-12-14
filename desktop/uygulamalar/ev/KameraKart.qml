import QtQuick
import Angora
import AngoraHesap

// Kamera kartı: HA'nın camera_proxy anlık görüntüsü; görünürken düzenli tazelenir.
// Kare Canvas'a yuvarlak köşeli kırpılarak çizilir; yeni kare inene dek eskisi ekranda kalır (titreme yok).
Item {
    id: k
    property string kimlik
    property var d: ({})
    property int aralik: 10000             // ms
    property bool canli: visible
    property bool adGoster: true
    property real radius: 16
    signal tiklandi(string kimlik)
    function tazele() { d = Ev.karo(kimlik) }
    onKimlikChanged: tazele()
    Component.onCompleted: tazele()
    Connections { target: Ev; function onKarolarDegisti(l) { if (l.length === 0 || l.indexOf(k.kimlik) >= 0) k.tazele() } }

    implicitWidth: 300; implicitHeight: 169

    property int sayac: 0
    property string gosterilen: ""
    property string bekleyen: ""
    property bool hata: false
    function yukle() {
        if (!d.resim) return
        sayac++
        var a = d.resim + (d.resim.indexOf("?") >= 0 ? "&" : "?") + "_=" + sayac
        if (bekleyen && bekleyen !== gosterilen) tuval.unloadImage(bekleyen)
        bekleyen = a
        tuval.loadImage(a)
        denetim.restart()
        if (tuval.isImageLoaded(a)) tuval.yuklendi()      // önbellekteyse imageLoaded gelmez
    }
    onDChanged: if (d.resim && !gosterilen && !bekleyen) Qt.callLater(yukle)
    Timer { interval: k.aralik; repeat: true; running: k.canli && !!k.d.resim; onTriggered: k.yukle() }
    Timer { id: denetim; interval: 8000; onTriggered: if (k.bekleyen && tuval.isImageError(k.bekleyen)) k.hata = true }

    Rectangle { anchors.fill: parent; radius: k.radius; color: Tema.koyu ? "#1C1C1E" : "#D8D8DC" }
    MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: k.tiklandi(k.kimlik); z: -1 }
    Canvas {
        id: tuval
        anchors.fill: parent
        onImageLoaded: yuklendi()
        function yuklendi() {
            if (k.bekleyen && isImageLoaded(k.bekleyen)) {
                if (k.gosterilen && k.gosterilen !== k.bekleyen) unloadImage(k.gosterilen)
                k.gosterilen = k.bekleyen; k.hata = false
                requestPaint()
            }
        }
        onWidthChanged: requestPaint(); onHeightChanged: requestPaint()
        onPaint: {
            var ctx = getContext("2d")
            ctx.reset()
            if (!k.gosterilen || !isImageLoaded(k.gosterilen)) return
            var im = ctx.createImageData(k.gosterilen)
            var iw = im.width, ih = im.height
            if (!iw || !ih) return
            if (width < 1 || height < 1) return
            var o = Math.max(width / iw, height / ih), sw = Math.min(iw, Math.floor(width / o)), sh = Math.min(ih, Math.floor(height / o))
            ctx.save()
            ctx.beginPath()
            ctx.roundedRect(0, 0, width, height, k.radius, k.radius)
            ctx.clip()
            ctx.drawImage(k.gosterilen, Math.floor((iw - sw) / 2), Math.floor((ih - sh) / 2), sw, sh, 0, 0, width, height)
            if (k.adGoster) {
                var g = ctx.createLinearGradient(0, height - 60, 0, height)
                g.addColorStop(0, "rgba(0,0,0,0)"); g.addColorStop(1, "rgba(0,0,0,0.6)")
                ctx.fillStyle = g
                ctx.fillRect(0, height - 60, width, 60)
            }
            ctx.restore()
        }
    }
    // Yüklenirken: koyu, nötr kutu ve dönen gösterge. Hata: düz yazı ve yeniden deneme. Sahte kare çizilmez.
    Donen {
        anchors.centerIn: parent
        visible: !k.gosterilen && !k.hata && !k.d.yanitYok
        boyut: 24; color: "#8E8E93"
    }
    Column {
        anchors.centerIn: parent
        visible: !k.gosterilen && (k.hata || !!k.d.yanitYok)
        spacing: 8
        Text { anchors.horizontalCenter: parent.horizontalCenter; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 13
               text: k.d.yanitYok ? "Kamera yanıt vermiyor" : "Görüntü alınamadı" }
        Rectangle {
            anchors.horizontalCenter: parent.horizontalCenter
            width: yd.implicitWidth + 24; height: 28; radius: 14
            color: Tema.koyu ? "#3A3A3C" : "#C7C7CC"
            Text { id: yd; anchors.centerIn: parent; text: "Yeniden Dene"; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 12; font.weight: Font.DemiBold }
            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: { k.hata = false; k.tazele(); k.yukle() } }
        }
    }
    // Eski kare duruyor ama yenisi gelmiyorsa bunu açıkça söyle
    Rectangle {
        visible: !!k.gosterilen && k.hata
        anchors.right: parent.right; anchors.top: parent.top; anchors.margins: 10
        height: 20; radius: 6; width: eskiY.implicitWidth + 14; color: "#99000000"
        Text { id: eskiY; anchors.centerIn: parent; text: "Görüntü güncellenemiyor"; color: "white"; font.family: Tema.yazi; font.pixelSize: 11; font.weight: Font.DemiBold }
    }
    Text {
        visible: k.adGoster
        x: 12; anchors.bottom: parent.bottom; anchors.bottomMargin: 10
        width: parent.width - 24; elide: Text.ElideRight
        text: k.d.ad || ""; color: k.gosterilen ? "white" : Tema.metin
        font.family: Tema.yazi; font.pixelSize: 13; font.weight: Font.DemiBold
    }
    Rectangle {
        visible: k.d.durum === "recording" || k.d.durum === "streaming"
        x: 10; y: 10; height: 20; radius: 6; width: rozet.implicitWidth + 16
        color: "#99000000"
        Row {
            id: rozet; anchors.centerIn: parent; spacing: 5
            Rectangle { width: 7; height: 7; radius: 3.5; color: "#FF453A"; anchors.verticalCenter: parent.verticalCenter }
            Text { text: k.d.durumYazi || ""; color: "white"; font.family: Tema.yazi; font.pixelSize: 11; font.weight: Font.DemiBold }
        }
    }
}
