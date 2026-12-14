import QtQuick
// macOS tarzı açma/kapama anahtarı. Ayar satırındaysa (Satir) Sesli Anlatım satırın başlığını okur.
Rectangle {
    id: a
    property bool acik: false
    property bool etkin: true
    property string ad: ""               // verilmezse içinde bulunduğu Satir'ın başlığı
    signal degisti(bool acik)
    function degistir() { if (!a.etkin) return; a.acik = !a.acik; a.degisti(a.acik) }
    width: 38; height: 22; radius: 11
    opacity: etkin ? 1 : 0.4
    color: acik ? Tema.vurgu : (Tema.koyu ? "#48484A" : "#D1D1D6")
    border.width: Tema.yuksekKarsitlik ? 1.5 : 0
    border.color: Tema.metin
    Behavior on color { ColorAnimation { duration: Tema.sure(150) } }
    activeFocusOnTab: etkin && visible
    Accessible.role: Accessible.CheckBox
    Accessible.name: a.ad !== "" ? a.ad : (a.parent && a.parent.parent && a.parent.parent.baslik !== undefined ? a.parent.parent.baslik : "")
    Accessible.description: a.parent && a.parent.parent && a.parent.parent.aciklama !== undefined ? a.parent.parent.aciklama : ""
    Accessible.checkable: true
    Accessible.checked: a.acik
    Accessible.focusable: true
    Accessible.onPressAction: a.degistir()
    Accessible.onToggleAction: a.degistir()
    Keys.onSpacePressed: (e) => { if (!e.isAutoRepeat) a.degistir() }
    Keys.onReturnPressed: a.degistir()
    Keys.onEnterPressed: a.degistir()
    OdakHalkasi { }
    Rectangle {
        width: 18; height: 18; radius: 9; y: 2
        x: a.acik ? a.width - width - 2 : 2
        color: "white"
        Behavior on x { NumberAnimation { duration: Tema.sure(160); easing.type: Easing.OutCubic } }
    }
    MouseArea { anchors.fill: parent; enabled: a.etkin; cursorShape: Qt.PointingHandCursor; onClicked: a.degistir() }
}
