import QtQuick
import QtQuick.Controls.Basic as C

// Erişilebilirlik düğmesi (kurulum ekranı ve Kurulum Yardımcısı'nın her adımında, macOS'taki gibi köşede küçük
// insan simgesi): tıklayınca Erişilebilirlik Kısayolları (ErisimMenusu) açılır. Klavyeyle de ulaşılır.
Rectangle {
    id: d
    property var ceviri: function (s) { return s }
    property Item panelEbeveyni: parent
    width: 30; height: 30; radius: 15
    color: fa.containsMouse || pano.opened ? Tema.uzerinde : "transparent"
    border.width: Tema.yuksekKarsitlik ? 1.5 : 0
    border.color: Tema.metin
    function ac() { pano.opened ? pano.close() : pano.open() }
    activeFocusOnTab: visible
    Accessible.role: Accessible.Button
    Accessible.name: d.ceviri("Erişilebilirlik seçenekleri")
    Accessible.focusable: true
    Accessible.onPressAction: d.ac()
    Keys.onSpacePressed: d.ac()
    Keys.onReturnPressed: d.ac()
    Keys.onEnterPressed: d.ac()
    OdakHalkasi { }
    Simge { anchors.centerIn: parent; kod: 0xF02E6; boyut: 20; color: pano.opened ? Tema.vurgu : Tema.metin2 }
    MouseArea { id: fa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: d.ac() }

    C.Popup {
        id: pano
        parent: d.panelEbeveyni
        modal: false
        focus: true
        padding: 16
        closePolicy: C.Popup.CloseOnEscape | C.Popup.CloseOnPressOutside
        x: parent ? Math.max(8, parent.width - width - 12) : 0
        y: 46
        width: icerik.width + 32
        height: Math.min(parent ? parent.height - y - 12 : 600, kay.contentHeight + 32)
        // Açılınca odak ilk seçenekte (Sesli Anlatım): Tab ile gezilir, Boşluk açar/kapar, Esc kapatır
        onOpened: { ilk.forceActiveFocus(); var o = ilk.nextItemInFocusChain(true); if (o) o.forceActiveFocus(Qt.TabFocusReason) }
        background: Cam { radius: 14 }
        contentItem: Flickable {
            id: kay
            contentWidth: icerik.width; contentHeight: icerik.height
            clip: true; boundsBehavior: Flickable.StopAtBounds
            C.ScrollBar.vertical: C.ScrollBar { policy: kay.contentHeight > kay.height ? C.ScrollBar.AsNeeded : C.ScrollBar.AlwaysOff }
            Item { id: ilk; width: 1; height: 1; activeFocusOnTab: false
                   Accessible.role: Accessible.Pane; Accessible.name: d.ceviri("Erişilebilirlik") }
            ErisimMenusu { id: icerik; ceviri: d.ceviri }
        }
    }
}
