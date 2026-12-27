import QtQuick
// Kaydırıcı: 0..1 arası değer; isteğe bağlı sol/sağ simge. kalin: Denetim Merkezi tarzı.
// Klavye: ←/→ (↑/↓) %5 adımla, Home/End uçlara. Sesli Anlatım değeri yüzde olarak okur.
Item {
    id: k
    property real deger: 0.5
    property int solSimge: 0
    property int sagSimge: 0
    property bool kalin: false
    property string ad: ""               // verilmezse içinde bulunduğu Satir'ın başlığı
    readonly property bool basili: fare.pressed      // sürüklenirken dışarıdan gelen değer yazılmasın diye
    signal surukleniyor(real deger)
    signal birakildi(real deger)
    implicitWidth: 200
    implicitHeight: kalin ? 28 : 22
    // Erişilebilirlik değer arayüzü (QAccessibleValueInterface bu adları okur)
    readonly property int value: Math.round(deger * 100)
    readonly property int minimumValue: 0
    readonly property int maximumValue: 100
    readonly property int stepSize: 5
    function adimla(f) {
        k.deger = Math.max(0, Math.min(1, Math.round((k.deger + f) * 100) / 100))
        k.surukleniyor(k.deger); k.birakildi(k.deger)
    }
    activeFocusOnTab: visible && enabled
    Accessible.role: Accessible.Slider
    Accessible.name: k.ad !== "" ? k.ad : (k.parent && k.parent.parent && k.parent.parent.baslik !== undefined ? k.parent.parent.baslik : "")
    Accessible.description: "%" + k.value
    Accessible.focusable: true
    Accessible.onIncreaseAction: k.adimla(0.05)
    Accessible.onDecreaseAction: k.adimla(-0.05)
    Keys.onRightPressed: k.adimla(0.05)
    Keys.onUpPressed: k.adimla(0.05)
    Keys.onLeftPressed: k.adimla(-0.05)
    Keys.onDownPressed: k.adimla(-0.05)
    Keys.onPressed: (e) => {
        if (e.key === Qt.Key_Home) { k.adimla(-1); e.accepted = true }
        else if (e.key === Qt.Key_End) { k.adimla(1); e.accepted = true }
        else if (e.key === Qt.Key_PageUp) { k.adimla(0.2); e.accepted = true }
        else if (e.key === Qt.Key_PageDown) { k.adimla(-0.2); e.accepted = true }
    }
    OdakHalkasi { radius: height / 2 }
    Simge { id: sol; kod: k.solSimge; visible: kod !== 0 && !k.kalin; boyut: 15; color: Tema.metin2; anchors.verticalCenter: parent.verticalCenter }
    Simge { id: sag; kod: k.sagSimge; visible: kod !== 0 && !k.kalin; boyut: 17; color: Tema.metin2; anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter }
    Item {
        id: yol
        anchors.left: sol.visible ? sol.right : parent.left; anchors.leftMargin: sol.visible ? 8 : 0
        anchors.right: sag.visible ? sag.left : parent.right; anchors.rightMargin: sag.visible ? 8 : 0
        anchors.verticalCenter: parent.verticalCenter
        height: k.kalin ? 26 : 4
        Rectangle { anchors.fill: parent; radius: height / 2; color: k.kalin ? (Tema.koyu ? "#55FFFFFF" : "#26000000") : (Tema.koyu ? "#48484A" : "#D1D1D6")
                    border.width: Tema.yuksekKarsitlik ? 1 : 0; border.color: Tema.metin2 }
        Rectangle {
            width: Math.max(k.kalin ? height : 0, parent.width * k.deger); height: parent.height; radius: height / 2
            color: k.kalin ? "white" : Tema.vurgu
        }
        Simge { visible: k.kalin && k.solSimge !== 0; kod: k.solSimge; boyut: 15; color: "#8E8E93"; x: 6; anchors.verticalCenter: parent.verticalCenter }
        Rectangle {
            visible: !k.kalin
            width: 18; height: 18; radius: 9; color: "white"; border.color: Tema.yuksekKarsitlik ? "#000000" : "#33000000"
            anchors.verticalCenter: parent.verticalCenter
            x: parent.width * k.deger - width / 2
        }
        MouseArea {
            id: fare
            anchors.fill: parent; anchors.margins: -8
            function hesapla(m) { return Math.max(0, Math.min(1, (m.x - 8) / yol.width)) }
            onPressed: (m) => { k.deger = hesapla(m); k.surukleniyor(k.deger) }
            onPositionChanged: (m) => { if (pressed) { k.deger = hesapla(m); k.surukleniyor(k.deger) } }
            onReleased: k.birakildi(k.deger)
            onWheel: (w) => { k.deger = Math.max(0, Math.min(1, k.deger + (w.angleDelta.y > 0 ? 0.05 : -0.05))); k.birakildi(k.deger) }
        }
    }
}
