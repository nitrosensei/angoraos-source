import QtQuick
import QtQuick.Controls.Basic as C
// Araç çubuğu düğmesi: yalnız simge, üzerine gelince hafif zemin. ipucu verilirse üzerinde biraz durunca ne
// yaptığını söyleyen küçük bir etiket çıkar; Sesli Anlatım da düğmeyi bu adla okur (yoksa "ad").
Rectangle {
    id: d
    property int kod
    property int boyut: 18
    property bool secili: false
    property bool etkin: true
    property string ipucu: ""
    property string ad: ""
    signal tiklandi
    width: 30; height: 28; radius: 6
    color: secili || (fa.containsMouse && etkin) ? Tema.uzerinde : "transparent"
    opacity: etkin ? 1 : 0.35
    activeFocusOnTab: etkin && visible
    Accessible.role: Accessible.Button
    Accessible.name: d.ad !== "" ? d.ad : d.ipucu
    Accessible.focusable: true
    Accessible.checkable: d.secili
    Accessible.checked: d.secili
    Accessible.onPressAction: if (d.etkin) d.tiklandi()
    Keys.onSpacePressed: (e) => { if (d.etkin && !e.isAutoRepeat) d.tiklandi() }
    Keys.onReturnPressed: if (d.etkin) d.tiklandi()
    Keys.onEnterPressed: if (d.etkin) d.tiklandi()
    OdakHalkasi { }
    Simge { anchors.centerIn: parent; kod: d.kod; boyut: d.boyut; color: d.secili ? Tema.vurgu : Tema.metin2 }
    MouseArea { id: fa; anchors.fill: parent; hoverEnabled: true; enabled: d.etkin; onClicked: d.tiklandi() }
    Loader {
        active: d.ipucu !== ""
        sourceComponent: C.ToolTip {
            parent: d
            visible: (fa.containsMouse && !fa.pressed) || (d.activeFocus && d.focusReason !== Qt.MouseFocusReason)
            delay: 600; timeout: 5000
            text: d.ipucu
            y: d.height + 6
            padding: 0
            contentItem: Text { text: d.ipucu; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: Tema.yz(12)
                                leftPadding: 9; rightPadding: 9; topPadding: 4; bottomPadding: 5 }
            background: Rectangle { radius: 6; color: Tema.koyu ? "#EE2C2C2E" : "#F7FFFFFF"; border.color: Tema.cizgi }
        }
    }
}
