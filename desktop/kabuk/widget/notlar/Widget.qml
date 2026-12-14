import QtQuick
import Angora
import AngoraWidget

// Notlar (Apple Notlar widget'ı gibi): renkli başlık şeridi, ilk satır kalın başlık; doğrudan widget'a yazılır.
// Metin bu widget örneğinin ayarında (widget_ayar[kimlik].metin) saklanır; yazmayı bırakınca kaydedilir.
WidgetKutu {
    id: w
    dolgu: 0
    readonly property color renk: ayar.renk || "#FFB800"
    readonly property string kayitli: ayar.metin || ""
    readonly property real zaman: ayar.zaman || 0

    // Yazarken ayar değişikliği metni ezmesin: yalnız odak dışındayken kayıttan al
    onKayitliChanged: if (!yazi.activeFocus && yazi.text !== kayitli) yazi.text = kayitli
    Component.onCompleted: yazi.text = kayitli
    function kaydet() {
        if (yazi.text === w.kayitli) return
        w.ayarla("metin", yazi.text)
        w.ayarla("zaman", Date.now())
    }
    Timer { id: bekle; interval: 700; onTriggered: w.kaydet() }

    // Başlık şeridi
    Rectangle {
        id: serit
        width: parent.width; height: w.kucuk ? 34 : 38
        gradient: Gradient {
            GradientStop { position: 0; color: Qt.lighter(w.renk, 1.08) }
            GradientStop { position: 1; color: w.renk }
        }
        WSimge { x: 14; anchors.verticalCenter: parent.verticalCenter; kod: 0xF11D7; boyut: 17; color: "white" }
        WYazi { x: 36; anchors.verticalCenter: parent.verticalCenter; width: parent.width - x - 60
                text: "Notlar"; boyut: 14; kalinlik: Font.Bold; color: "white" }
        WYazi { anchors.right: parent.right; anchors.rightMargin: 14; anchors.verticalCenter: parent.verticalCenter
                visible: w.zaman > 0 && w.kayitli !== ""; text: w.onceYazi(w.zaman); boyut: 11; color: "#E6FFFFFF"
                kalinlik: Font.Medium }
    }

    Flickable {
        id: kay
        x: 14; y: serit.height + 8
        width: parent.width - 28; height: parent.height - y - 10
        contentHeight: yazi.contentHeight
        clip: true
        interactive: contentHeight > height
        boundsBehavior: Flickable.StopAtBounds
        TextEdit {
            id: yazi
            width: kay.width
            opacity: activeFocus ? 1 : 0
            readOnly: w.onizleme
            wrapMode: TextEdit.Wrap
            textFormat: TextEdit.PlainText
            color: w.metin
            selectionColor: Qt.rgba(w.renk.r, w.renk.g, w.renk.b, 0.45)
            selectedTextColor: w.metin
            font.family: w.yazi
            font.pixelSize: w.kucuk ? 13 : 14
            onTextChanged: if (activeFocus) bekle.restart()
            onActiveFocusChanged: if (!activeFocus) { bekle.stop(); w.kaydet() }
            onCursorRectangleChanged: {
                if (cursorRectangle.y < kay.contentY) kay.contentY = cursorRectangle.y
                else if (cursorRectangle.y + cursorRectangle.height > kay.contentY + kay.height)
                    kay.contentY = cursorRectangle.y + cursorRectangle.height - kay.height
            }
        }
    }
    // Okuma görünümü: ilk satır kalın başlık (Apple Notlar), gerisi gövde
    Column {
        visible: !yazi.activeFocus && yazi.text !== ""
        x: kay.x; y: kay.y; width: kay.width; height: kay.height
        clip: true
        spacing: 2
        readonly property var satirlar: yazi.text.replace(/^\s+/, "").split("\n")
        WYazi { width: parent.width; text: parent.satirlar[0]; boyut: w.kucuk ? 14 : 15; kalinlik: Font.Bold }
        WYazi { width: parent.width; height: parent.height - y; text: parent.satirlar.slice(1).join("\n").replace(/^\s+/, "")
                tur: 1; opacity: 0.8; boyut: yazi.font.pixelSize; wrapMode: Text.Wrap; maximumLineCount: 40
                elide: Text.ElideRight; lineHeight: 1.08 }
    }
    // Boş not
    Column {
        visible: yazi.text === "" && !yazi.activeFocus
        anchors.horizontalCenter: parent.horizontalCenter
        y: serit.height + (parent.height - serit.height - height) / 2
        width: parent.width - 28
        spacing: 6
        WSimge { anchors.horizontalCenter: parent.horizontalCenter; kod: 0xF03EB; boyut: 22; color: w.renk }
        WYazi { width: parent.width; horizontalAlignment: Text.AlignHCenter; text: "Not yazmak için dokunun"; tur: 2; boyut: 12
                wrapMode: Text.Wrap; maximumLineCount: 2 }
    }
    MouseArea {
        anchors.fill: kay
        visible: !yazi.activeFocus && !w.onizleme
        cursorShape: Qt.IBeamCursor
        onClicked: (m) => {
            yazi.forceActiveFocus()
            var p = mapToItem(yazi, m.x, m.y)
            yazi.cursorPosition = yazi.text === "" ? 0 : yazi.positionAt(p.x, p.y)
        }
    }
}
