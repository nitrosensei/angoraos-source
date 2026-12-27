import QtQuick
import QtQuick.Controls.Basic as C
import Angora

// Alıcı satırı: virgülle ayrılan adresler, daha önce yazışılanlardan otomatik tamamlama.
Item {
    id: a
    property string etiket
    property alias text: t.text
    property var oneriler: []
    default property alias sag: sagYer.data
    width: parent.width; height: Math.max(Tema.yz(38), t.height + 12)
    function odakla() { t.forceActiveFocus() }
    function _parca() { var s = t.text.slice(0, t.cursorPosition), i = Math.max(s.lastIndexOf(","), s.lastIndexOf(";")); return { bas: i + 1, metin: s.slice(i + 1).trim() } }
    function _ara() { var q = _parca().metin; oneriler = q.length >= 1 && q.indexOf(">") < 0 ? Posta.adresAra(q) : []; ol.currentIndex = 0 }
    function sec(i) {
        var x = oneriler[i], b = _parca().bas; if (!x) return
        var ad = x.ad ? (/[,;<>@]/.test(x.ad) ? '"' + x.ad.replace(/"/g, "") + '"' : x.ad) + " <" + x.eposta + ">" : x.eposta
        var once = t.text.slice(0, b) + (b ? " " : "") + ad + ", ", sonra = t.text.slice(t.cursorPosition)
        t.text = once + sonra; t.cursorPosition = once.length; oneriler = []
    }
    Text { id: e; x: 20; y: 11; text: a.etiket; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: Tema.yz(13) }
    TextEdit {
        id: t
        anchors.left: e.right; anchors.leftMargin: 8; anchors.right: sagYer.left; anchors.rightMargin: 8; y: 10
        wrapMode: TextEdit.Wrap; textFormat: TextEdit.PlainText; selectByMouse: true; color: Tema.metin; selectionColor: Tema.secim; selectedTextColor: "white"; font.family: Tema.yazi; font.pixelSize: Tema.yz(13)
        Accessible.name: a.etiket
        onTextChanged: { if (/\n/.test(text)) { var k = cursorPosition; text = text.replace(/\s*\n\s*/g, ", "); cursorPosition = Math.min(k, length) } if (activeFocus) oz.restart() }
        onActiveFocusChanged: if (!activeFocus) kapatZ.restart()
        Keys.priority: Keys.BeforeItem
        Keys.onPressed: (o) => {
            var acik = a.oneriler.length > 0
            if (acik && o.key === Qt.Key_Down) { ol.currentIndex = Math.min(ol.count - 1, ol.currentIndex + 1); o.accepted = true }
            else if (acik && o.key === Qt.Key_Up) { ol.currentIndex = Math.max(0, ol.currentIndex - 1); o.accepted = true }
            else if (acik && (o.key === Qt.Key_Return || o.key === Qt.Key_Enter || o.key === Qt.Key_Tab)) { a.sec(ol.currentIndex); o.accepted = true }
            else if (acik && o.key === Qt.Key_Escape) { a.oneriler = []; o.accepted = true }
            else if (o.key === Qt.Key_Return || o.key === Qt.Key_Enter) o.accepted = true
            else if (o.key === Qt.Key_Tab) { nextItemInFocusChain(true).forceActiveFocus(Qt.TabFocusReason); o.accepted = true }
            else if (o.key === Qt.Key_Backtab) { nextItemInFocusChain(false).forceActiveFocus(Qt.TabFocusReason); o.accepted = true }
        }
        Timer { id: oz; interval: 60; onTriggered: a._ara() }
        Timer { id: kapatZ; interval: 180; onTriggered: a.oneriler = [] }
    }
    Row { id: sagYer; anchors.right: parent.right; anchors.rightMargin: 14; y: (Tema.yz(38) - height) / 2; spacing: 4 }
    Rectangle { x: 20; width: parent.width - 40; height: 1; anchors.bottom: parent.bottom; color: Tema.cizgi; opacity: 0.7 }
    Rectangle {
        visible: a.oneriler.length > 0; z: 50
        x: t.x - 8; y: a.height - 2; width: Math.min(400, a.width - x - 20); height: ol.count * 44 + 10; radius: 10; color: Tema.koyu ? "#2C2C2E" : "#FFFFFF"; border.color: Tema.cizgi
        ListView {
            id: ol; anchors.fill: parent; anchors.margins: 5; model: a.oneriler; interactive: false
            delegate: Rectangle {
                required property var modelData; required property int index
                width: ol.width; height: 44; radius: 6; readonly property bool v: ol.currentIndex === index; color: v ? Tema.vurgu : "transparent"
                Column { x: 10; anchors.verticalCenter: parent.verticalCenter; width: parent.width - 20
                    Text { width: parent.width; elide: Text.ElideRight; textFormat: Text.PlainText; text: modelData.ad || modelData.eposta; color: v ? "white" : Tema.metin; font.family: Tema.yazi; font.pixelSize: 13; font.weight: Font.Medium }
                    Text { visible: modelData.ad !== ""; width: parent.width; elide: Text.ElideRight; text: modelData.eposta; color: v ? "#D9FFFFFF" : Tema.metin2; font.family: Tema.yazi; font.pixelSize: 11 } }
                MouseArea { anchors.fill: parent; hoverEnabled: true; onEntered: ol.currentIndex = index; onPressed: (m) => { kapatZ.stop(); a.sec(index); t.forceActiveFocus() } }
            }
        }
    }
}
