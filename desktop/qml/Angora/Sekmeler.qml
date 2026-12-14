import QtQuick
// Bölümlü seçici (segmented control): Sekmeler { secenekler: ["Açık","Koyu"]; secili: 0 }
// Klavye: Tab ile gelinir, ←/→ seçer. Sesli Anlatım seçili bölümü okur.
Rectangle {
    id: s
    property var secenekler: []
    property int secili: 0
    property string ad: ""
    signal secildi(int index)
    function sec(i) { if (i < 0 || i >= s.secenekler.length || i === s.secili) return; s.secili = i; s.secildi(i) }
    implicitWidth: r.implicitWidth + 4
    implicitHeight: Math.max(28, Tema.yz(12) + 16)
    radius: 7
    color: Tema.koyu ? "#1C1C1E" : "#E3E3E8"
    border.width: Tema.yuksekKarsitlik ? 1 : 0
    border.color: Tema.kenar
    activeFocusOnTab: visible
    Accessible.role: Accessible.PageTabList
    Accessible.name: (s.ad !== "" ? s.ad : (s.parent && s.parent.parent && s.parent.parent.baslik !== undefined ? s.parent.parent.baslik : ""))
    Accessible.description: s.secenekler.length > s.secili && s.secili >= 0 ? s.secenekler[s.secili] + " seçili" : ""
    Accessible.focusable: true
    Keys.onLeftPressed: s.sec(s.secili - 1)
    Keys.onRightPressed: s.sec(s.secili + 1)
    OdakHalkasi { }
    Rectangle {
        y: 2; height: parent.height - 4; radius: 6
        visible: s.secili >= 0            // -1: hiçbiri seçili değil (ör. değer başka bir araçla ayarlanmış)
        width: s.secili >= 0 && r.children.length > s.secili ? r.children[s.secili].width : 0
        x: 2 + (s.secili >= 0 && r.children.length > s.secili ? r.children[s.secili].x : 0)
        color: Tema.koyu ? "#5A5A5E" : "#FFFFFF"
        Behavior on x { NumberAnimation { duration: Tema.sure(150); easing.type: Easing.OutCubic } }
    }
    Row {
        id: r
        x: 2; anchors.verticalCenter: parent.verticalCenter
        Repeater {
            model: s.secenekler
            Item {
                required property var modelData
                required property int index
                width: Math.max(64, t.implicitWidth + 24); height: s.height - 4
                Accessible.role: Accessible.PageTab
                Accessible.name: modelData
                Accessible.selected: s.secili === index
                Accessible.onPressAction: s.sec(index)
                Text { id: t; anchors.centerIn: parent; text: modelData; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: Tema.yz(12)
                       font.weight: s.secili === index ? Font.DemiBold : Font.Normal }
                MouseArea { anchors.fill: parent; onClicked: { s.secili = index; s.secildi(index) } }
            }
        }
    }
}
