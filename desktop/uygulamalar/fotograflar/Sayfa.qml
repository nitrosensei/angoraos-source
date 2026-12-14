import QtQuick
import QtQuick.Window
import Angora

// Görüntüleyicide tek fotoğraf/video sayfası. Önce önbellekteki küçük resim (anında), üstüne ekran boyunda resim;
// yakınlaştırınca (×1,6 üstü) tam çözünürlük yüklenir. Aşağı kaydırma: resim parmağı izler ve küçülür, bırakınca
// görüntüleyici kapanır (ya da yerine yaylanır). Yukarı kaydırma: bilgi paneli.
Item {
    id: s
    required property int index
    required property string adres
    required property string kucuk
    required property bool video
    required property real oran
    required property string yol
    property var v_: null
    property ListView liste: null
    width: liste ? liste.width : 0
    height: liste ? liste.height : 0

    readonly property bool cari: liste && liste.currentIndex === index
    readonly property bool yakinda: liste && Math.abs(liste.currentIndex - index) <= 1
    readonly property real fitW: oran >= width / Math.max(1, height) ? width : height * oran
    readonly property real fitH: oran >= width / Math.max(1, height) ? width / oran : height
    property real olcek: 1
    readonly property bool yakin: olcek > 1.01
    readonly property real enCok: Math.max(3, (v_ && v_.oge && v_.oge.w ? v_.oge.w : fitW * 2) / Math.max(1, fitW) * 1.5)
    property real surX: 0
    property real surY: 0
    readonly property bool dikeyAktif: dikey.active || geriAnim.running
    readonly property real surOlcek: 1 - Math.min(0.4, Math.max(0, surY) / Math.max(1, height) * 0.7)

    function sifirla() {
        olcek = 1
        fl.resizeContent(fitW, fitH, Qt.point(0, 0))
        fl.contentX = -fl.leftMargin; fl.contentY = -fl.topMargin
    }
    onWidthChanged: Qt.callLater(sifirla)
    onHeightChanged: Qt.callLater(sifirla)
    onCariChanged: if (!cari) { if (yakin) sifirla(); videoYukle.active = false }
    function olcekAyarla(o, merkez) {
        o = Math.max(0.7, Math.min(enCok, o))
        var c = fl.contentItem.mapFromItem(s, merkez.x, merkez.y)
        fl.resizeContent(fitW * o, fitH * o, c)
        olcek = o
    }
    // Ekranda görünen resmin alanı (kapanış animasyonu buradan küçülür)
    function gorunenAlan() {
        var r = icerik.mapToItem(v_, 0, 0, icerik.width, icerik.height)
        if (yakin) {
            var w = v_.width, h = v_.height
            return Qt.rect(Math.max(0, r.x), Math.max(0, r.y), Math.min(w, r.width), Math.min(h, r.height))
        }
        return r
    }
    function videoDurdur() { if (videoYukle.item) videoYukle.item.durdur() }
    function videoOynatDurdur() { if (video) { if (!videoYukle.active) videoYukle.active = true; else if (videoYukle.item) videoYukle.item.oynatDurdur() } }

    Flickable {
        id: fl
        anchors.fill: parent
        contentWidth: s.fitW; contentHeight: s.fitH
        leftMargin: Math.max(0, (width - contentWidth) / 2)
        topMargin: Math.max(0, (height - contentHeight) / 2)
        interactive: s.yakin
        boundsBehavior: Flickable.StopAtBounds
        flickDeceleration: 3000
        transform: [
            Scale { origin.x: s.width / 2; origin.y: s.height / 2; xScale: s.surOlcek; yScale: s.surOlcek },
            Translate { x: s.surX; y: s.surY > 0 ? s.surY : s.surY * 0.25 }
        ]
        Item {
            id: icerik
            width: fl.contentWidth; height: fl.contentHeight
            Image {
                anchors.fill: parent
                source: s.kucuk
                asynchronous: true
                sourceSize.width: 512; sourceSize.height: 512
                visible: tam.status !== Image.Ready
                smooth: true
            }
            Image {
                id: tam
                anchors.fill: parent
                source: s.video || !s.yakinda ? "" : s.adres
                asynchronous: true
                autoTransform: true
                smooth: true
                mipmap: false
                fillMode: Image.Stretch
                // Ekranın fiziksel çözünürlüğü kadar çözülür (12 MP fotoğraf belleğe tam açılmaz)
                sourceSize.width: Math.min(2560, Math.round(s.fitW * Screen.devicePixelRatio))
                sourceSize.height: Math.min(2560, Math.round(s.fitH * Screen.devicePixelRatio))
            }
            Image {
                id: tamCoz
                anchors.fill: parent
                source: s.cari && s.olcek > 1.6 && !s.video ? s.adres : ""
                asynchronous: true
                autoTransform: true
                smooth: true
                fillMode: Image.Stretch
                sourceSize.width: Math.min(6000, Math.round(s.fitW * s.enCok * Screen.devicePixelRatio / 1.5))
                visible: status === Image.Ready
            }
            Loader {
                id: videoYukle
                anchors.fill: parent
                active: false
                source: "VideoOynatici.qml"
                onLoaded: { item.adres = Qt.binding(function () { return s.adres }); item.arayuz = Qt.binding(function () { return s.v_ ? s.v_.arayuz : true })
                            item.dokunuldu.connect(function () { if (s.v_) s.v_.arayuz = !s.v_.arayuz }) }
                onStatusChanged: if (status === Loader.Error) s._videoHata = true
            }
        }
    }
    property bool _videoHata: false

    // Video: ortada oynat düğmesi (Qt Multimedia yoksa açıkça söylenir)
    Rectangle {
        visible: s.video && !videoYukle.active
        anchors.centerIn: parent
        width: 76; height: 76; radius: 38
        color: "#99000000"
        border.color: "#60FFFFFF"
        Simge { anchors.centerIn: parent; anchors.horizontalCenterOffset: 3; kod: 0xF040A; boyut: 40; color: "white" }
        MouseArea { anchors.fill: parent; anchors.margins: -10; onClicked: videoYukle.active = true }
    }
    Text {
        visible: s._videoHata
        anchors.horizontalCenter: parent.horizontalCenter; anchors.bottom: parent.bottom; anchors.bottomMargin: 100
        width: Math.min(parent.width - 40, 440); wrapMode: Text.WordWrap; horizontalAlignment: Text.AlignHCenter
        text: "Video oynatıcı bu sistemde kurulu değil (Qt Multimedia). Videoyu Dosyalar'dan başka bir uygulamayla açabilirsiniz."
        color: "white"; font.family: Tema.yazi; font.pixelSize: 14
    }

    // Çift dokunuş: yakınlaştır / uzaklaştır (dokunulan nokta yerinde kalır). Tek dokunuş: arayüzü gizle/göster.
    property point _merkez
    property real animOlcek: 1
    onAnimOlcekChanged: if (olcekAnim.running) olcekAyarla(animOlcek, _merkez)
    NumberAnimation { id: olcekAnim; target: s; property: "animOlcek"; duration: Tema.sure(260); easing.type: Easing.OutCubic
                      onFinished: { if (s.olcek <= 1.01) s.sifirla(); fl.returnToBounds() } }
    TapHandler {
        enabled: !(s.video && videoYukle.active)
        onSingleTapped: if (s.v_) s.v_.arayuz = !s.v_.arayuz
        onDoubleTapped: (nokta) => {
            if (s.video) return
            s._merkez = nokta.position
            s.animOlcek = s.olcek
            olcekAnim.to = s.yakin ? 1 : Math.min(s.enCok, 2.6)
            olcekAnim.restart()
        }
    }
    PinchHandler {
        id: sikistir
        target: null
        enabled: !s.video
        property real bas: 1
        property point onceki
        onActiveChanged: {
            if (active) { bas = s.olcek; onceki = centroid.position; olcekAnim.stop() }
            else {
                if (s.olcek < 1) { s._merkez = Qt.point(s.width / 2, s.height / 2); s.animOlcek = s.olcek; olcekAnim.to = 1; olcekAnim.restart() }
                else fl.returnToBounds()
            }
        }
        onActiveScaleChanged: if (active) s.olcekAyarla(bas * activeScale, centroid.position)
        onCentroidChanged: if (active) {
            var p = centroid.position
            fl.contentX -= p.x - onceki.x
            fl.contentY -= p.y - onceki.y
            onceki = p
        }
    }
    WheelHandler {
        acceptedModifiers: Qt.ControlModifier
        enabled: !s.video
        onWheel: (o) => s.olcekAyarla(s.olcek * (o.angleDelta.y > 0 ? 1.15 : 1 / 1.15), Qt.point(o.x, o.y))
    }

    // Dikey kaydırma (yakınlaştırılmamışken): aşağı → kapat, yukarı → bilgi
    DragHandler {
        id: dikey
        target: null
        enabled: !s.yakin && s.cari && s.v_ && s.v_.acik
        xAxis.enabled: false
        grabPermissions: PointerHandler.CanTakeOverFromItems | PointerHandler.ApprovesTakeOverByHandlersOfDifferentType
        onActiveChanged: {
            if (active) { geriAnim.stop(); return }
            var hiz = centroid.velocity.y
            if (s.surY > 110 || (s.surY > 30 && hiz > 700)) { s.v_.kapat(); s.surX = 0; s.surY = 0 }
            else {
                if (s.surY < -60 || hiz < -700) s.v_.bilgiAc()
                geriAnim.restart()
            }
        }
        onTranslationChanged: if (active) {
            s.surY = translation.y
            s.surX = s.surY > 0 ? centroid.position.x - centroid.pressPosition.x : 0
            if (s.v_) s.v_.karartma = 1 - Math.min(0.85, Math.max(0, s.surY) / (s.height * 0.5))
            if (s.v_ && s.surY > 20) s.v_.arayuz = false
        }
    }
    ParallelAnimation {
        id: geriAnim
        SpringAnimation { target: s; property: "surY"; to: 0; spring: 4; damping: 0.4; epsilon: 0.5 }
        SpringAnimation { target: s; property: "surX"; to: 0; spring: 4; damping: 0.4; epsilon: 0.5 }
        NumberAnimation { target: s.v_; property: "karartma"; to: 1; duration: 200 }
    }
}
