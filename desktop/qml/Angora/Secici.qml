import QtQuick
import QtQuick.Controls.Basic as C
// Açılır seçim kutusu: secenekler = ["A","B"] ya da [{ad, deger}]
C.ComboBox {
    id: c
    property var secenekler: []
    property string bosYazi: ""      // hiçbir seçenek seçili değilken (değer okunamadı) gösterilir
    property string ad: ""           // Sesli Anlatım adı; verilmezse içinde bulunduğu Satir'ın başlığı
    Accessible.name: c.ad !== "" ? c.ad : (c.parent && c.parent.parent && c.parent.parent.baslik !== undefined ? c.parent.parent.baslik : c.displayText)
    Accessible.description: c.displayText
    model: secenekler
    textRole: secenekler.length && typeof secenekler[0] === "object" ? "ad" : ""
    valueRole: secenekler.length && typeof secenekler[0] === "object" ? "deger" : ""
    implicitWidth: 200; implicitHeight: Math.max(28, Tema.yz(13) + 14)
    font.family: Tema.yazi; font.pixelSize: Tema.yz(13)
    contentItem: Text { leftPadding: 10; rightPadding: 24; text: c.currentIndex < 0 && c.bosYazi ? c.bosYazi : c.displayText; color: c.currentIndex < 0 && c.bosYazi ? Tema.metin2 : Tema.metin; font: c.font; verticalAlignment: Text.AlignVCenter; elide: Text.ElideRight }
    indicator: Simge { kod: 0xF0140; boyut: 16; color: Tema.metin2; x: c.width - width - 8; anchors.verticalCenter: parent.verticalCenter }
    background: Rectangle { radius: 6; color: Tema.dugme; border.color: c.visualFocus ? Tema.vurgu : Tema.kenar; border.width: c.visualFocus ? (Tema.odakVurgu ? 3 : 2) : 1 }
    delegate: C.ItemDelegate {
        required property var modelData
        required property int index
        width: c.popup.width - 8; x: 4; height: Math.max(28, Tema.yz(13) + 14)
        highlighted: c.highlightedIndex === index
        contentItem: Text { text: typeof modelData === "object" ? modelData.ad : modelData; color: highlighted ? "white" : Tema.metin; font: c.font; verticalAlignment: Text.AlignVCenter }
        background: Rectangle { radius: 5; color: highlighted ? Tema.vurgu : "transparent" }
    }
    popup: C.Popup {
        y: c.height + 4; width: Math.max(c.width, 180); padding: 4
        implicitHeight: Math.min(contentItem.implicitHeight + 8, 360)
        contentItem: ListView { clip: true; implicitHeight: contentHeight; model: c.popup.visible ? c.delegateModel : null; currentIndex: c.highlightedIndex
                                C.ScrollIndicator.vertical: C.ScrollIndicator {} }
        background: Rectangle { radius: 9; color: Tema.koyu ? "#2C2C2E" : "#FAFAFA"; border.color: Tema.cizgi }
    }
}
