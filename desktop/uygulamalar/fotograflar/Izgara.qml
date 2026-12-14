import QtQuick
import QtQuick.Window
import QtQuick.Controls.Basic as C
import Angora

// Fotoğraf ızgarası (Tüm Fotoğraflar, albümler, arama). En eski üstte, en yeni altta; açılışta en alttan başlar.
// İki parmakla sıkıştırınca sütun sayısı değişir (iPadOS gibi, parmakların altındaki fotoğraf yerinde kalır);
// masaüstünde Ctrl + tekerlek ya da Ctrl +/−. Seçim kipinde parmağı yatay kaydırınca aradaki her şey seçilir.
Item {
    id: iz
    property var model: null
    property bool secMod: false
    property var secili: ({})
    property real ustBosluk: 0
    property real altBosluk: 0
    property bool tarihBasligi: true
    property int seviye: 2                      // seviyeler[] içindeki sıra
    readonly property var seviyeler: width < 520 ? [2, 3, 5, 7, 11] : width < 820 ? [3, 4, 6, 9, 13] : [3, 5, 7, 10, 15]
    readonly property int sutun: seviyeler[Math.max(0, Math.min(seviyeler.length - 1, seviye))]
    readonly property alias grid: g
    signal ac(int indeks, Item hucre)
    signal sec(int indeks)
    signal aralik(int bas, int son)            // sürükleyerek seçim
    signal aralikBitti()
    signal menu(int indeks, real gx, real gy)

    function sonaGit() { g.positionViewAtEnd() }
    function hucre(i) {
        if (i < 0) return null
        g.positionViewAtIndex(i, GridView.Contain)
        g.forceLayout()
        return g.itemAtIndex(i)
    }
    function yakinlas(yon, merkezY) {
        var y = merkezY === undefined ? g.height / 2 : merkezY
        var capa = g.indexAt(g.width / 2, g.contentY + y)
        var yeni = Math.max(0, Math.min(seviyeler.length - 1, seviye + yon))
        if (yeni === seviye) return
        seviye = yeni
        if (capa >= 0) Qt.callLater(function () { g.positionViewAtIndex(capa, GridView.Center) })
    }

    GridView {
        id: g
        anchors.fill: parent
        model: iz.model
        cellWidth: width / iz.sutun
        cellHeight: cellWidth
        topMargin: iz.ustBosluk
        bottomMargin: iz.altBosluk
        cacheBuffer: Math.max(0, Math.round(height * 0.6))
        boundsBehavior: Flickable.DragOverBounds
        reuseItems: true
        flickDeceleration: 2600
        maximumFlickVelocity: 9000
        transformOrigin: Item.TopLeft
        C.ScrollBar.vertical: C.ScrollBar { policy: g.contentHeight > g.height * 1.5 ? C.ScrollBar.AsNeeded : C.ScrollBar.AlwaysOff
                                            topPadding: iz.ustBosluk; bottomPadding: iz.altBosluk }
        readonly property int kucukPx: { var px = cellWidth * Screen.devicePixelRatio
                                         return px <= 180 ? 192 : px <= 300 ? 320 : 512 }
        delegate: Hucre {
            id: hc
            required property int index
            required kucuk
            required video
            required sure
            required favori
            required property string yol
            width: g.cellWidth; height: g.cellHeight
            kucukPx: g.kucukPx
            kenar: iz.sutun >= 10 ? 1 : 2
            secMod: iz.secMod
            secili: iz.secili[hc.yol] === true
            MouseArea {
                anchors.fill: parent
                acceptedButtons: Qt.LeftButton | Qt.RightButton
                pressAndHoldInterval: 450
                onClicked: (m) => {
                    if (m.button === Qt.RightButton) { var q = mapToItem(null, m.x, m.y); iz.menu(hc.index, q.x, q.y); return }
                    if (iz.secMod) iz.sec(hc.index); else iz.ac(hc.index, hc)
                }
                onPressAndHold: (m) => { var q = mapToItem(null, m.x, m.y); iz.menu(hc.index, q.x, q.y) }
            }
        }
        onCountChanged: if (iz._ilk && count > 0) { iz._ilk = false; Qt.callLater(g.positionViewAtEnd) }
        onContentYChanged: baslikZaman.restart()
        Behavior on scale { enabled: !sikistir.active; NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
    }
    property bool _ilk: true
    onModelChanged: { _ilk = true; if (model && model.sayi > 0) { _ilk = false; Qt.callLater(g.positionViewAtEnd) } }

    // Sıkıştırarak yakınlaştırma: hareket sırasında ızgara ölçeklenir, bırakınca sütun sayısı değişir
    PinchHandler {
        id: sikistir
        target: null
        property real olcek: 1
        onActiveScaleChanged: if (active) {
            olcek = Math.max(0.55, Math.min(1.8, activeScale))
            g.transformOrigin = Item.Center
            g.scale = olcek
        }
        onActiveChanged: if (!active) {
            var y = centroid.position.y
            g.scale = 1
            if (olcek > 1.18) iz.yakinlas(-1, y)
            else if (olcek < 0.85) iz.yakinlas(1, y)
            olcek = 1
        }
    }
    WheelHandler {
        acceptedModifiers: Qt.ControlModifier
        onWheel: (o) => iz.yakinlas(o.angleDelta.y > 0 ? -1 : 1, o.y)
    }

    // Seçim kipinde yatay kaydırma: başlangıç karesinden parmağın altındaki kareye kadar hepsi seçilir
    Item {
        anchors.fill: parent
        DragHandler {
            id: surukSec
            enabled: iz.secMod
            target: null
            yAxis.enabled: false
            grabPermissions: PointerHandler.CanTakeOverFromAnything
            property int bas: -1
            onActiveChanged: {
                if (active) {
                    var p = centroid.pressPosition
                    bas = g.indexAt(p.x, p.y + g.contentY)
                    if (bas >= 0) iz.aralik(bas, bas)
                } else { bas = -1; kaydirZaman.stop(); iz.aralikBitti() }
            }
            onCentroidChanged: if (active) {
                var p = centroid.position
                var i = g.indexAt(Math.max(1, Math.min(g.width - 1, p.x)), p.y + g.contentY)
                if (bas >= 0 && i >= 0) iz.aralik(bas, i)
                kaydirZaman.yon = p.y < 50 ? -1 : p.y > iz.height - 50 ? 1 : 0
                if (kaydirZaman.yon !== 0) kaydirZaman.start(); else kaydirZaman.stop()
            }
        }
        Timer {
            id: kaydirZaman
            property int yon: 0
            interval: 30; repeat: true
            onTriggered: {
                g.contentY = Math.max(g.originY - g.topMargin, Math.min(g.contentY + yon * 14, g.originY + g.contentHeight - g.height + g.bottomMargin))
                var p = surukSec.centroid.position
                var i = g.indexAt(Math.max(1, Math.min(g.width - 1, p.x)), p.y + g.contentY)
                if (surukSec.bas >= 0 && i >= 0) iz.aralik(surukSec.bas, i)
            }
        }
    }

    // Kayan tarih başlığı (Apple: ızgaranın üstünde, o an görünen ilk satırın tarihi)
    property string _tarih: ""
    Timer {
        id: baslikZaman
        interval: 90
        onTriggered: {
            if (!iz.model || !iz.tarihBasligi) return
            var i = g.indexAt(g.cellWidth / 2, g.contentY + iz.ustBosluk + 8)
            if (i < 0) i = g.indexAt(g.cellWidth / 2, g.contentY + iz.ustBosluk + g.cellHeight)
            iz._tarih = i >= 0 ? iz.model.oge(i).gunYazi : ""
        }
    }
    Component.onCompleted: baslikZaman.start()
    Rectangle {
        visible: iz.tarihBasligi && iz._tarih !== "" && g.count > 0
        x: 14; y: iz.ustBosluk + 12
        width: tb.implicitWidth + 22; height: 30; radius: 15
        color: Tema.koyu ? "#C0202022" : "#D9FFFFFF"
        border.color: Tema.koyu ? "#30FFFFFF" : "#18000000"
        Text { id: tb; anchors.centerIn: parent; text: iz._tarih; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 13; font.weight: Font.DemiBold }
    }
}
