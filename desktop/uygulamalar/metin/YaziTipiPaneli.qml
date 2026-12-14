import QtQuick
import QtQuick.Controls.Basic as C
import Angora

// Yazı tipi paneli: aile (her biri kendi yazı tipiyle), boyut, eş aralıklılar süzgeci. Seçim hemen uygulanır.
C.Popup {
    id: p
    property string aile: ""
    property int boyut: 14
    property bool zengin: false
    property bool yalnizEs: !zengin
    property var _tum: []
    signal aileSecildi(string a)
    signal boyutSecildi(int n)
    signal sifirla
    parent: C.Overlay.overlay
    width: 300; height: 430
    padding: 10
    closePolicy: C.Popup.CloseOnEscape | C.Popup.CloseOnPressOutsideParent
    function ac(oge) {
        if (!_tum.length) _tum = Metin.yaziTipleri()
        var q = oge.mapToItem(null, oge.width / 2, oge.height + 6)
        x = Math.max(6, Math.min(q.x - width / 2, parent.width - width - 6)); y = q.y
        ara.text = ""
        open()
        ara.forceActiveFocus()
        Qt.callLater(function () {
            for (var i = 0; i < liste.count; i++) if (gorunen[i].ad === p.aile) { liste.positionViewAtIndex(i, ListView.Center); break }
        })
    }
    readonly property var gorunen: _tum.filter(function (f) {
        if (p.yalnizEs && !f.es) return false
        return ara.text === "" || f.ad.toLocaleLowerCase(Qt.locale("tr_TR")).indexOf(ara.text.toLocaleLowerCase(Qt.locale("tr_TR"))) >= 0
    })
    enter: Transition { NumberAnimation { property: "opacity"; from: 0; to: 1; duration: Tema.sure(90) } }
    exit: Transition { NumberAnimation { property: "opacity"; from: 1; to: 0; duration: Tema.sure(110) } }
    background: Rectangle { radius: 12; color: Tema.koyu ? Tema.yuzey : Tema.yuzey; border.color: Tema.yuksekKarsitlik ? Tema.kenar : Tema.cizgi }
    contentItem: Column {
        spacing: 8
        Accessible.role: Accessible.Dialog
        Accessible.name: "Yazı tipi"
        Row {
            width: parent.width; spacing: 8
            Text { text: "Boyut"; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: Tema.yz(12); anchors.verticalCenter: parent.verticalCenter }
            SimgeDugme { kod: Tema.i.eksi; ipucu: "Küçült (Ctrl+-)"; ad: "Küçült"; onTiklandi: p.boyutSecildi(Math.max(8, p.boyut - 1)) }
            Text { width: 44; horizontalAlignment: Text.AlignHCenter; text: p.boyut; color: Tema.metin
                   font.family: Tema.yazi; font.pixelSize: Tema.yz(13); anchors.verticalCenter: parent.verticalCenter
                   Accessible.role: Accessible.StaticText; Accessible.name: "Boyut " + p.boyut }
            SimgeDugme { kod: Tema.i.arti; ipucu: "Büyüt (Ctrl++)"; ad: "Büyüt"; onTiklandi: p.boyutSecildi(Math.min(48, p.boyut + 1)) }
            Item { width: 1; height: 1 }
            Dugme { yazi: "Varsayılan"; implicitHeight: 26; onTiklandi: p.sifirla() }
        }
        Alan { id: ara; width: parent.width; simge: Tema.i.ara; placeholderText: "Yazı tipi ara"; ad: "Yazı tipi ara"
               Keys.onEscapePressed: p.close() }
        Row {
            spacing: 8
            Anahtar { id: es; acik: p.yalnizEs; ad: "Yalnız eş aralıklı yazı tipleri"; onDegisti: (a) => p.yalnizEs = a }
            Text { text: "Yalnız eş aralıklı (kod için)"; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: Tema.yz(12); anchors.verticalCenter: parent.verticalCenter }
        }
        ListView {
            id: liste
            width: parent.width; height: p.availableHeight - y
            clip: true; boundsBehavior: Flickable.StopAtBounds
            model: p.gorunen
            activeFocusOnTab: true
            Accessible.role: Accessible.List
            Accessible.name: "Yazı tipleri"
            C.ScrollBar.vertical: C.ScrollBar {
                id: ysb
                contentItem: Rectangle { implicitWidth: 6; radius: 3; color: Tema.saydam(Tema.metin, ysb.pressed ? 0.5 : 0.3) }
            }
            delegate: Rectangle {
                id: o
                required property var modelData
                required property int index
                readonly property bool sec: modelData.ad === p.aile
                width: liste.width - 8; height: 30; radius: 6
                color: sec ? Tema.secimSoluk : om.containsMouse ? Tema.uzerinde : "transparent"
                Accessible.role: Accessible.ListItem
                Accessible.name: modelData.ad
                Accessible.selected: sec
                Text { x: 10; width: parent.width - 34; anchors.verticalCenter: parent.verticalCenter; elide: Text.ElideRight
                       text: o.modelData.ad; color: Tema.metin; font.family: o.modelData.ad; font.pixelSize: Tema.yz(14) }
                Simge { visible: o.sec; kod: Tema.i.tik; boyut: 15; color: Tema.vurgu; anchors.right: parent.right; anchors.rightMargin: 8
                        anchors.verticalCenter: parent.verticalCenter }
                MouseArea { id: om; anchors.fill: parent; hoverEnabled: true; onClicked: p.aileSecildi(o.modelData.ad) }
            }
        }
    }
}
