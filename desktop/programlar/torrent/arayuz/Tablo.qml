import QtQuick
import QtQuick.Controls.Basic as C
import Angora
// Başlıklı liste: kolonlar eldeki genişliğe göre paylaşılır; hücre(satır, kolon) → yazı. Torrent, eş, izleyici tabloları kullanır.
Item {
    id: t
    property var model: null
    property var kolonlar: []              // {k, ad, g, sag, cubuk}; g: 0 olan kolon kalan yeri alır
    property var hucre: function (v, k) { return String(v[k]) }
    property var renk: function (v, k) { return Tema.metin }
    property var cubuk: function (v) { return { oran: 0, renk: Tema.vurgu, yazi: "" } }
    property var secili: ({})
    property string sirala: ""
    property bool azalan: false
    property bool siralanir: false
    property string ad: ""
    property string bosYazi: ""
    property int satirY: Tema.yz(28)
    property alias liste: liste
    signal baslikSec(string k)
    signal baslikMenu(real x, real y)
    signal tikla(var v, int sira, int tus, int degistirici, real x, real y)
    signal ciftTikla(var v)
    // Dar pencerede sondaki kolonlar (önemsizler) gizlenir: esnek kolona en az 150 kalsın
    readonly property var yerlesim: {
        var kalan = width - 20, l = [], esnek = -1, sabit = 0
        for (var i = 0; i < kolonlar.length; i++) {
            var k = kolonlar[i], w = k.g ? Tema.yz(k.g) : 0
            if (!k.g) esnek = l.length
            else if (sabit + w > kalan - Tema.yz(150)) continue
            sabit += w
            l.push(Object.assign({}, k, { w: w }))
        }
        if (esnek >= 0) l[esnek].w = Math.max(60, kalan - sabit)
        return l
    }
    Kolonlar { id: bas; kolonlar: t.yerlesim; sirala: t.sirala; azalan: t.azalan; tiklanir: t.siralanir
               onSec: function (k) { t.baslikSec(k) } onMenu: function (x, y) { t.baslikMenu(x, y) } }
    ListView {
        id: liste
        anchors.top: bas.bottom; anchors.bottom: parent.bottom; width: parent.width
        clip: true; model: t.model; boundsBehavior: Flickable.StopAtBounds
        reuseItems: true
        Accessible.role: Accessible.Table; Accessible.name: t.ad
        C.ScrollBar.vertical: C.ScrollBar { policy: liste.contentHeight > liste.height ? C.ScrollBar.AsNeeded : C.ScrollBar.AlwaysOff }
        delegate: Rectangle {
            id: s
            required property var v
            required property int index
            readonly property bool sec: t.secili[v.id] === true
            width: liste.width; height: t.satirY
            color: sec ? Tema.secimSoluk : fa.containsMouse ? Tema.uzerinde : index % 2 ? (Tema.koyu ? "#06FFFFFF" : "#05000000") : "transparent"
            Accessible.role: Accessible.Row; Accessible.selected: sec
            Accessible.name: t.yerlesim.map(function (k) { return k.ad + " " + (k.cubuk ? t.cubuk(s.v).yazi : t.hucre(s.v, k.k)) }).join(", ")
            Row {
                x: 10; height: parent.height
                Repeater {
                    model: t.yerlesim
                    Item {
                        id: h
                        required property var modelData
                        width: modelData.w; height: s.height
                        Yz { visible: !h.modelData.cubuk; anchors.fill: parent; anchors.rightMargin: 12; text: h.modelData.cubuk ? "" : t.hucre(s.v, h.modelData.k)
                             color: t.renk(s.v, h.modelData.k); horizontalAlignment: h.modelData.sag ? Text.AlignRight : Text.AlignLeft
                             elide: h.modelData.orta ? Text.ElideMiddle : Text.ElideRight; font.features: ({ "tnum": 1 }) }
                        Loader { active: h.modelData.cubuk === true; width: parent.width - 14; anchors.verticalCenter: parent.verticalCenter
                                 sourceComponent: Cubuk { readonly property var c: t.cubuk(s.v); oran: c.oran; renk: c.renk; yazi: c.yazi } }
                    }
                }
            }
            MouseArea {
                id: fa
                anchors.fill: parent; hoverEnabled: true; acceptedButtons: Qt.LeftButton | Qt.RightButton
                onClicked: function (e) { var q = mapToItem(null, e.x, e.y); t.tikla(s.v, s.index, e.button, e.modifiers, q.x, q.y) }
                onDoubleClicked: function (e) { if (e.button === Qt.LeftButton) t.ciftTikla(s.v) }
            }
        }
    }
    Yz { visible: liste.count === 0 && t.bosYazi !== ""; anchors.centerIn: liste; width: parent.width - 40; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.WordWrap
         boy: 13; color: Tema.metin2; text: t.bosYazi }
}
