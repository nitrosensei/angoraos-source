import QtQuick
import Angora

// Sayısal kaydırıcı: başlık, değer ve fabrika değeri işareti. deger 0 ise fabrika değeri (varsayilan) geçerlidir.
Item {
    id: s
    property string baslik
    property string aciklama
    property string birim: ""
    property real en: 0
    property real cok: 100
    property real varsayilan: 0
    property real deger: 0
    property real adim: 1
    property bool isaretli: false          // artı işareti göster (ofsetler)
    property color renk: Tema.vurgu
    signal degisti(real deger)
    readonly property real gecerli: surukle ? _gecici : deger !== 0 ? deger : varsayilan
    readonly property bool surukle: f.pressed
    property real _gecici: 0
    width: parent ? parent.width : 300
    height: 58 + (aciklama !== "" ? ac.height + 2 : 0)
    function _ver(v) { v = Math.max(en, Math.min(cok, Math.round(v / adim) * adim)); s.degisti(v === varsayilan ? 0 : v) }
    activeFocusOnTab: visible && enabled
    Accessible.role: Accessible.Slider
    Accessible.name: baslik
    Accessible.description: gecerli + " " + birim
    Keys.onRightPressed: _ver(gecerli + adim)
    Keys.onUpPressed: _ver(gecerli + adim)
    Keys.onLeftPressed: _ver(gecerli - adim)
    Keys.onDownPressed: _ver(gecerli - adim)
    OdakHalkasi { }
    Text { x: 14; y: 10; text: s.baslik; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: Tema.yz(13); Accessible.ignored: true }
    Text { anchors.right: parent.right; anchors.rightMargin: 14; y: 9; color: s.gecerli !== s.varsayilan ? s.renk : Tema.metin2; font.family: Tema.yazi; font.pixelSize: Tema.yz(13); font.weight: Font.DemiBold
           text: (s.isaretli && s.gecerli > 0 ? "+" : "") + s.gecerli + " " + s.birim; Accessible.ignored: true }
    Item {
        id: yol
        x: 14; y: 38; width: parent.width - 28; height: 4
        readonly property real oran: s.cok > s.en ? (s.gecerli - s.en) / (s.cok - s.en) : 0
        Rectangle { anchors.fill: parent; radius: 2; color: Tema.koyu ? "#48484A" : "#D1D1D6" }
        Rectangle { width: parent.width * yol.oran; height: 4; radius: 2; color: s.renk }
        Rectangle { x: s.cok > s.en ? parent.width * (s.varsayilan - s.en) / (s.cok - s.en) - 1 : 0; y: -3; width: 2; height: 10; radius: 1; color: Tema.metin3 }
        Rectangle { x: parent.width * yol.oran - 9; anchors.verticalCenter: parent.verticalCenter; width: 18; height: 18; radius: 9; color: "white"; border.color: "#33000000" }
        MouseArea {
            id: f
            anchors.fill: parent; anchors.margins: -9; preventStealing: true
            function v(m) { return Math.round((s.en + Math.max(0, Math.min(1, (m.x - 9) / yol.width)) * (s.cok - s.en)) / s.adim) * s.adim }
            onPressed: (m) => s._gecici = v(m)
            onPositionChanged: (m) => s._gecici = v(m)
            onReleased: s._ver(s._gecici)
            onDoubleClicked: s.degisti(0)
        }
    }
    Text { id: ac; visible: s.aciklama !== ""; x: 14; y: 54; width: parent.width - 28; wrapMode: Text.WordWrap; text: s.aciklama; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: Tema.yz(11) }
}
