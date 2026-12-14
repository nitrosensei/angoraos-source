import QtQuick
import QtQuick.Window
import QtQuick.Controls.Basic as C
import Angora

// Günler: her gün bir başlık ve küçük bir mozaik (ilk fotoğraf büyük). Gösterilemeyenler "+N" ile; dokununca o
// günün başından Tüm Fotoğraflar açılır. En yeni gün altta (Apple gibi).
ListView {
    id: lv
    property real ustBosluk: 0
    property real altBosluk: 0
    signal ac(int indeks, Item hucre)
    signal tumuneGit(int indeks)
    readonly property int sutun: width < 520 ? 3 : width < 900 ? 4 : 5
    readonly property real kenarPay: width < 520 ? 0 : 16
    readonly property real alanG: width - 2 * kenarPay
    function gunHucresi(indeks) {
        // kitaplık sırası → görünür bir günün karesi
        for (var i = 0; i < count; i++) {
            var d = model[i]
            if (indeks >= d.ilk && indeks < d.ilk + d.sayi) {
                positionViewAtIndex(i, ListView.Contain)
                forceLayout()
                var it = itemAtIndex(i)
                return it ? it.hucre(indeks) : null
            }
        }
        return null
    }
    function aya(anahtar) {     // "2026-11"
        for (var i = 0; i < count; i++) if (model[i].anahtar.indexOf(anahtar) === 0) { positionViewAtIndex(i, ListView.Beginning); return }
    }
    model: Fotograflar.ozet.gunler
    topMargin: ustBosluk; bottomMargin: altBosluk
    spacing: 6
    cacheBuffer: Math.max(0, height)
    boundsBehavior: Flickable.DragOverBounds
    flickDeceleration: 2600
    maximumFlickVelocity: 9000
    C.ScrollBar.vertical: C.ScrollBar { policy: lv.contentHeight > lv.height * 1.5 ? C.ScrollBar.AsNeeded : C.ScrollBar.AlwaysOff }
    property bool _ilk: true
    onCountChanged: if (_ilk && count > 0) { _ilk = false; Qt.callLater(lv.positionViewAtEnd) }

    delegate: Column {
        id: gun
        required property var modelData
        required property int index
        width: lv.width
        // Mozaik yerleşimi: [x, y, g, y] hücre birimiyle
        readonly property real b: lv.alanG / lv.sutun
        readonly property var yerler: {
            var n = modelData.ogeler.length, s = lv.sutun, l = []
            if (n === 1) return [[0, 0, s, s * 0.62]]
            if (n === 2) return [[0, 0, s / 2, s / 2], [s / 2, 0, s / 2, s / 2]]
            l.push([0, 0, 2, 2])
            var sag = []
            for (var r = 0; r < 2; r++) for (var c = 2; c < s; c++) sag.push([c, r, 1, 1])
            for (var i = 0; i < sag.length && l.length < n; i++) l.push(sag[i])
            for (var k = 0; l.length < n && k < s; k++) l.push([k, 2, 1, 1])
            return l
        }
        readonly property int gosterilen: Math.min(modelData.ogeler.length, yerler.length)
        readonly property real yukseklik: { var h = 0
            for (var i = 0; i < gosterilen; i++) h = Math.max(h, (yerler[i][1] + yerler[i][3]) * b)
            return h }
        function hucre(indeks) { for (var i = 0; i < tekrar.count; i++) { var it = tekrar.itemAt(i); if (it && it.ix === indeks) return it } return null }

        Item {
            width: parent.width; height: 54
            Text {
                id: gb
                x: 16; anchors.bottom: parent.bottom; anchors.bottomMargin: 10
                text: gun.modelData.baslik; color: Tema.metin
                font.family: Tema.yazi; font.pixelSize: 21; font.weight: Font.Bold
            }
            Text {
                anchors.left: gb.right; anchors.leftMargin: 8; anchors.baseline: gb.baseline
                text: gun.modelData.alt; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 14
            }
            Text {
                anchors.right: parent.right; anchors.rightMargin: 16; anchors.baseline: gb.baseline
                text: gun.modelData.sayi + " öğe"; color: Tema.metin3; font.family: Tema.yazi; font.pixelSize: 13
            }
        }
        Item {
            x: lv.kenarPay
            width: lv.alanG; height: gun.yukseklik
            Repeater {
                id: tekrar
                model: gun.gosterilen
                Hucre {
                    id: hc
                    required property int index
                    readonly property var o: gun.modelData.ogeler[index]
                    readonly property var yer: gun.yerler[index]
                    readonly property int ix: o.indeks
                    readonly property int kalan: gun.modelData.sayi - gun.gosterilen
                    x: yer[0] * gun.b; y: yer[1] * gun.b
                    width: yer[2] * gun.b; height: yer[3] * gun.b
                    kenar: 2
                    kucuk: o.kucuk; video: o.video; sure: o.sure
                    favori: Fotograflar.favoriler.indexOf(o.yol) >= 0
                    kucukPx: width * Screen.devicePixelRatio > 330 ? 512 : 320
                    Rectangle {
                        visible: hc.index === gun.gosterilen - 1 && hc.kalan > 0
                        anchors.fill: parent; anchors.rightMargin: 2; anchors.bottomMargin: 2
                        color: "#8C000000"
                        Text { anchors.centerIn: parent; text: "+" + hc.kalan; color: "white"; font.family: Tema.yazi; font.pixelSize: 22; font.weight: Font.DemiBold }
                    }
                    MouseArea {
                        anchors.fill: parent
                        onClicked: hc.index === gun.gosterilen - 1 && hc.kalan > 0 ? lv.tumuneGit(hc.ix) : lv.ac(hc.ix, hc)
                    }
                }
            }
        }
    }
}
