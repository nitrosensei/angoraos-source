import QtQuick
import QtQuick.Controls.Basic as C
import Angora
import "bicim.js" as B
// Dosya ağacı. kip "sec": onay kutulu (ekleme penceresi); "oncelik": ilerleme ve öncelikli (ayrıntı).
ListView {
    id: a
    property string kip: "oncelik"
    signal sec(string satir, bool secili)
    signal acKapat(string yol)
    signal menu(var v, real x, real y)
    signal ac(var v)
    readonly property var oncelikAdi: ({ "-1": "Karışık", "0": "İndirme", "1": "Düşük", "4": "Normal", "7": "Yüksek" })
    clip: true; boundsBehavior: Flickable.StopAtBounds
    Accessible.role: Accessible.Tree; Accessible.name: "Dosyalar"
    C.ScrollBar.vertical: C.ScrollBar { policy: a.contentHeight > a.height ? C.ScrollBar.AsNeeded : C.ScrollBar.AlwaysOff }
    delegate: Rectangle {
        id: s
        required property var v
        width: a.width; height: Tema.yz(27)
        color: fa.containsMouse ? Tema.uzerinde : "transparent"
        Accessible.role: Accessible.TreeItem
        Accessible.name: v.ad + ", " + B.boyut(v.boyut) + ", " + (a.kip === "sec" ? (v.secili ? "seçili" : "seçili değil") : a.oncelikAdi[v.oncelik])
        Accessible.onPressAction: a.kip === "sec" ? a.sec(v.id, v.secili < 1) : v.klasor ? a.acKapat(v.yol) : undefined
        MouseArea {
            id: fa
            anchors.fill: parent; hoverEnabled: true; acceptedButtons: Qt.LeftButton | Qt.RightButton
            onClicked: function (e) {
                var q = mapToItem(null, e.x, e.y)
                if (e.button === Qt.RightButton) { if (a.kip === "oncelik") a.menu(s.v, q.x, q.y); return }
                if (s.v.klasor && e.x < ikon.x + ikon.width) a.acKapat(s.v.yol)
                else if (a.kip === "sec") a.sec(s.v.id, s.v.secili < 1)
                else if (e.x > onc.x && onc.visible) a.menu(s.v, q.x, q.y)
            }
            onDoubleClicked: if (a.kip === "oncelik") s.v.klasor ? a.acKapat(s.v.yol) : a.ac(s.v)
        }
        Simge { id: okc; visible: s.v.klasor; x: 8 + s.v.derinlik * 18; anchors.verticalCenter: parent.verticalCenter; kod: s.v.acik ? Tema.i.asagi : Tema.i.ileri; boyut: 15; color: Tema.metin2 }
        Simge { id: ikon; x: 26 + s.v.derinlik * 18; anchors.verticalCenter: parent.verticalCenter; kod: s.v.klasor ? Tema.i.klasor : Tema.i.dosya; boyut: 15; color: s.v.klasor ? Tema.vurgu : Tema.metin2 }
        Rectangle {
            id: kutu
            visible: a.kip === "sec"; x: ikon.x + 22; width: visible ? 16 : 0; height: 16; radius: 4; anchors.verticalCenter: parent.verticalCenter
            color: s.v.secili > 0 ? Tema.vurgu : "transparent"; border.color: s.v.secili > 0 ? Tema.vurgu : Tema.kenar; border.width: 1.5
            Simge { visible: s.v.secili > 0; anchors.centerIn: parent; kod: s.v.secili < 1 ? Tema.i.eksi : Tema.i.tik; boyut: 12; color: "white" }
        }
        Yz { x: ikon.x + 22 + (kutu.visible ? 23 : 0); width: boy_.x - x - 10; height: parent.height; text: s.v.ad; elide: Text.ElideMiddle; opacity: s.v.secili > 0 ? 1 : 0.5 }
        Yz { id: boy_; anchors.right: cub.visible ? cub.left : parent.right; anchors.rightMargin: 14; height: parent.height; width: Tema.yz(74); horizontalAlignment: Text.AlignRight; color: Tema.metin2; text: B.boyut(s.v.boyut) }
        Cubuk { id: cub; visible: a.kip === "oncelik"; anchors.right: onc.left; anchors.rightMargin: 12; width: Tema.yz(90); anchors.verticalCenter: parent.verticalCenter
                oran: s.v.oran; renk: s.v.oran >= 1 ? Tema.yesil : B.IND; yazi: B.yuzde(s.v.oran) }
        Yz { id: onc; visible: a.kip === "oncelik"; anchors.right: parent.right; anchors.rightMargin: 14; width: Tema.yz(62); height: parent.height
             text: a.oncelikAdi[s.v.oncelik] || "Normal"; color: s.v.oncelik === 7 ? Tema.turuncu : s.v.oncelik === 0 ? Tema.metin3 : Tema.metin2 }
    }
}
