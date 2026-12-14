import QtQuick
import Angora

// Uygulama simgesi; simge yoksa ya da yüklenemezse (ör. simge teması olmayan önizleme) baş harfli renkli kare.
// (uygulamalar/gorev/Ana.qml'deki Rozet ile aynı kalıp.)
Item {
    id: rz
    property string simge: ""
    property string ad: ""
    property string anahtar: ad
    property int boyut: 48
    width: boyut; height: boyut
    readonly property var renkler: ["#0A84FF", "#30B0C7", "#34C759", "#FF9F0A", "#FF6482", "#BF5AF2", "#5E5CE6", "#AC8E68", "#FF453A", "#64D2FF"]
    function renk(a) { var h = 0; for (var i = 0; i < a.length; i++) h = (h * 31 + a.charCodeAt(i)) >>> 0; return renkler[h % renkler.length] }
    readonly property bool resimVar: simge !== "" && img.status === Image.Ready && img.implicitWidth > 1
    UygSimge { id: img; anchors.fill: parent; boyut: rz.boyut; ad: rz.simge; visible: rz.resimVar }
    Rectangle {
        id: kare
        anchors.fill: parent; anchors.margins: Math.round(rz.boyut * 0.06)
        visible: !rz.resimVar
        radius: Math.round(width * 0.24)
        readonly property color taban: rz.renk(rz.anahtar || rz.ad || "?")
        gradient: Gradient {
            GradientStop { position: 0; color: Qt.lighter(kare.taban, 1.18) }
            GradientStop { position: 1; color: kare.taban }
        }
        Text {
            anchors.centerIn: parent
            text: (rz.ad || "?").replace(/^[^A-Za-z0-9ÇĞİÖŞÜçğıöşü]+/, "").charAt(0).toLocaleUpperCase(Qt.locale("tr_TR")) || "?"
            color: "white"; font.family: Tema.yazi; font.weight: Font.DemiBold
            font.pixelSize: Math.round(rz.boyut * 0.5)
        }
    }
}
