import QtQuick
import Angora

// Bildirim Merkezi / Bugün widget sütunu. Düzenleme kipinde sürükleyerek sıralanır; galeriden bırakılan
// widget en yakın sıraya eklenir. Küçük widget'lar yan yana ikişer dizilir (Apple ölçüleri: 2×158 + 22 = 338).
Item {
    id: s
    property string hedef: "merkez"
    property bool duzenleme: false
    property bool gorunur: true
    property bool dugme: !duzenleme            // altta "Widget'ları Düzenle"
    readonly property real olcek: width / 338
    readonly property real bosluk: 22 * olcek
    readonly property var model: kabuk.wd.model(hedef)
    onModelChanged: diz()
    height: akis.height + (dugme ? dugmeKutu.height + 16 : 0) + (bosAlan.visible ? bosAlan.height : 0)

    // Galeriden sürüklenen widget sütunun üstündeyken vurgula
    property bool hedefte: false
    function birakmaSirasi(sx, sy) {
        var p = akis.mapFromItem(null, sx, sy)
        for (var i = 0; i < rep.count; i++) {
            var o = rep.itemAt(i)
            if (!o) continue
            if (p.y < o.y + o.height / 2 && (p.y < o.y || p.x < o.x + o.width / 2)) return i
        }
        return rep.count
    }
    function icinde(sx, sy) { var p = s.mapFromItem(null, sx, sy); return p.x >= -30 && p.x <= width + 30 && p.y >= -30 && p.y <= Math.max(height, 200) + 30 }

    Rectangle {
        id: bosAlan
        visible: s.duzenleme && rep.count === 0
        width: parent.width; height: 158 * s.olcek; radius: 22 * s.olcek
        color: s.hedefte ? Tema.saydam(Tema.vurgu, 0.18) : (Tema.koyu ? "#1AFFFFFF" : "#33FFFFFF")
        border.width: 1.5; border.color: s.hedefte ? Tema.vurgu : (Tema.koyu ? "#40FFFFFF" : "#40000000")
        Text { anchors.centerIn: parent; width: parent.width - 40; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.Wrap
               text: "Widget'ları buraya sürükleyin ya da galeriden seçin"; color: Tema.koyu ? "#CCFFFFFF" : "#99000000"
               font.family: Tema.yazi; font.pixelSize: 13 }
    }

    // Yerleşim elle hesaplanır (Flow gizli pencerede çocukları atlıyor ve panel açılınca yeniden dizmiyor)
    property var yerler: []
    function diz() {
        var l = [], x = 0, y = 0, satir = 0
        for (var i = 0; s.model && i < s.model.count; i++) {
            if (s.gizli(s.model.get(i).t)) { l.push(Qt.point(x, y)); continue }    // donanımı yok: yer tutmaz
            var t = kabuk.wd.tabanlar[s.model.get(i).b] || [158, 158]
            var g = t[0] * s.olcek, h = t[1] * s.olcek
            if (x > 0 && x + g > s.width + 0.5) { x = 0; y += satir + s.bosluk; satir = 0 }
            l.push(Qt.point(x, y)); x += g + s.bosluk; satir = Math.max(satir, h)
        }
        yerler = l
        akis.height = l.length ? y + satir : 0
    }
    onWidthChanged: diz()
    // Donanımı olmayan widget (ör. pilsiz masaüstünde Piller) gizlenir; düzenleme kipinde silinebilsin diye görünür
    function gizli(t) { return !s.duzenleme && kabuk.wd.gizli(t) }
    readonly property string gizliTurler: kabuk.wd.gizliTurler
    onGizliTurlerChanged: diz()
    onDuzenlemeChanged: diz()
    Connections { target: s.model; function onCountChanged() { s.diz() } function onRowsMoved() { s.diz() } function onDataChanged() { s.diz() } }
    Component.onCompleted: diz()

    Item {
        id: akis
        width: parent.width
        Repeater {
            id: rep
            model: s.model
            delegate: Item {
                id: yer
                required property int index
                required property string k
                required property string t
                required property string b
                required property string ic
                required property bool akilli
                width: yuva.width; height: yuva.height
                visible: !(s.gizliTurler !== "" && s.gizli(t))
                x: s.yerler[index] ? s.yerler[index].x : 0
                y: s.yerler[index] ? s.yerler[index].y : 0
                Behavior on x { enabled: s.gorunur && !dh.active; NumberAnimation { duration: 240; easing.type: Easing.OutCubic } }
                Behavior on y { enabled: s.gorunur && !dh.active; NumberAnimation { duration: 240; easing.type: Easing.OutCubic } }
                z: dh.active ? 10 : 1
                property real tutX: 0
                property real tutY: 0
                WidgetYuva {
                    id: yuva
                    oge: ({ k: yer.k, t: yer.t, b: yer.b, ic: yer.ic, akilli: yer.akilli })
                    hedef: s.hedef; olcek: s.olcek; duzenleme: s.duzenleme; gorunur: s.gorunur
                    basili: dh.active
                    x: dh.active ? akis.mapFromItem(null, dh.centroid.scenePosition.x, 0).x - yer.x - yer.tutX + 0 * yer.x : 0
                    y: dh.active ? akis.mapFromItem(null, 0, dh.centroid.scenePosition.y).y - yer.y - yer.tutY + 0 * yer.y : 0
                    Behavior on x { enabled: !dh.active; NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
                    Behavior on y { enabled: !dh.active; NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
                }
                DragHandler {
                    id: dh
                    target: null
                    enabled: s.duzenleme
                    onActiveChanged: {
                        if (active) { yer.tutX = centroid.pressPosition.x; yer.tutY = centroid.pressPosition.y }
                        else kabuk.wd.siraKaydet(s.hedef)
                    }
                    onCentroidChanged: {
                        if (!active) return
                        var p = akis.mapFromItem(null, centroid.scenePosition.x, centroid.scenePosition.y)
                        for (var i = 0; i < rep.count; i++) {
                            var o = rep.itemAt(i)
                            if (i !== yer.index && o && p.x >= o.x && p.x <= o.x + o.width && p.y >= o.y && p.y <= o.y + o.height) {
                                s.model.move(yer.index, i, 1)
                                break
                            }
                        }
                    }
                }
            }
        }
    }

    Rectangle {
        id: dugmeKutu
        visible: s.dugme
        anchors.horizontalCenter: parent.horizontalCenter
        y: akis.height + (bosAlan.visible ? bosAlan.height : 0) + 16
        width: dy.implicitWidth + 28; height: 30; radius: 15
        color: df.pressed ? (Tema.koyu ? "#F0444448" : "#F0E5E5EA") : (Tema.koyu ? "#E6303033" : "#EBF5F5F7")
        border.width: 1; border.color: Tema.koyu ? "#1AFFFFFF" : "#14000000"
        Text { id: dy; anchors.centerIn: parent; text: "Widget'ları Düzenle"; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 13; font.weight: Font.Medium }
        MouseArea { id: df; anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: kabuk.galeriAc(s.hedef) }
    }
}
