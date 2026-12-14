import QtQuick
import Angora

// Veri yokken / yüklenirken: ortada soluk simge, kısa açıklama ve isteğe bağlı eylem düğmesi
// (ör. eylem: "Konum Seç"; onTik: duzenle()).
Column {
    id: b
    property int simge: 0
    property string yazi: "Yükleniyor…"
    property string eylem: ""
    signal tik
    readonly property var kutu: { var p = parent; while (p && p.widgetKutu !== true) p = p.parent; return p }
    anchors.centerIn: parent
    width: parent ? parent.width : 120
    spacing: 6
    WSimge { visible: b.simge !== 0; kod: b.simge; boyut: 26; anchors.horizontalCenter: parent.horizontalCenter; opacity: 0.45 }
    WYazi { width: b.width; text: b.yazi; tur: 2; boyut: 12; horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.Wrap; maximumLineCount: 3 }
    Item { visible: b.eylem !== ""; width: 1; height: 2 }
    Rectangle {
        visible: b.eylem !== ""
        anchors.horizontalCenter: parent.horizontalCenter
        width: Math.min(b.width, ey.implicitWidth + 24); height: 26; radius: 13
        color: ef.pressed ? Qt.darker(renk, 1.15) : renk
        readonly property color renk: b.kutu ? b.kutu.vurgu : Tema.vurgu
        WYazi { id: ey; anchors.centerIn: parent; width: Math.min(implicitWidth, b.width - 24); text: b.eylem; boyut: 12
                kalinlik: Font.DemiBold; color: "white" }
        MouseArea { id: ef; anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: b.tik() }
    }
}
