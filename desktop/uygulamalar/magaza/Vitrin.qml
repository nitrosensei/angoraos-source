import QtQuick
import Angora

// Keşfet'in tepesindeki vitrin: seçilmiş uygulamaların bannerları (angora/vitrin.py). Kendi kendine ilerler; imleç
// üstündeyken, pencere arkadayken ve Hareketi Azalt açıkken durur. Oklar ve noktalarla elle de gezilir.
Item {
    id: v
    property var kartlar: []
    property bool oynasin: true
    property Component dugme                 // Mağaza'nın Al/Aç düğmesi (uyg özelliği verilir)
    property var simge: function (u) { return u.simge || "" }
    signal acildi(var uyg)
    property int sira: 0
    onKartlarChanged: sira = 0
    function git(yon) { if (kartlar.length) sira = (sira + yon + kartlar.length) % kartlar.length; zaman.restart() }

    height: 260
    HoverHandler { id: ust }
    Timer { id: zaman; interval: 7000; repeat: true; onTriggered: v.git(1)
            running: v.oynasin && v.visible && v.kartlar.length > 1 && !ust.hovered && !Tema.azHareket }

    Repeater {
        model: v.kartlar
        Rectangle {
            id: k
            required property var modelData
            required property int index
            readonly property bool aktif: index === v.sira
            readonly property bool genis: width > 620
            anchors.fill: parent; radius: 16
            opacity: aktif ? 1 : 0; visible: opacity > 0; z: aktif ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: Tema.sure(520); easing.type: Easing.InOutQuad } }
            gradient: Gradient { orientation: Gradient.Horizontal
                GradientStop { position: 0; color: k.modelData.renk1 } GradientStop { position: 1; color: k.modelData.renk2 } }
            MouseArea { anchors.fill: parent; enabled: k.aktif; cursorShape: Qt.PointingHandCursor; onClicked: v.acildi(k.modelData) }

            Column {
                id: yazilar
                x: 30; anchors.verticalCenter: parent.verticalCenter; anchors.verticalCenterOffset: -4; spacing: 8
                width: k.genis ? k.width * 0.40 : k.width - 60
                Image { width: 60; height: 60; sourceSize.width: 120; source: v.simge(k.modelData); fillMode: Image.PreserveAspectFit; asynchronous: true; smooth: true }
                Text { text: k.modelData.ust; color: "#C8FFFFFF"; font.family: Tema.yazi; font.pixelSize: 11; font.weight: Font.Bold; font.letterSpacing: 1 }
                Text { width: parent.width; text: k.modelData.ad; color: "white"; font.family: Tema.yazi; font.pixelSize: 30; font.weight: Font.Bold; elide: Text.ElideRight }
                Text { width: parent.width; text: k.modelData.ozet; color: "#EBFFFFFF"; font.family: Tema.yazi; font.pixelSize: 14; wrapMode: Text.WordWrap }
                Loader { id: dl; sourceComponent: v.dugme; enabled: k.aktif
                         Binding { target: dl.item; property: "uyg"; value: k.modelData; when: dl.item !== null } }
            }
            // Ekran görüntüsü: alttan taşan pencere; köşeleri kart kesmesin diye kendi kutusunda kırpılır
            Item {
                visible: k.genis && gorsel.status === Image.Ready
                anchors.right: parent.right; anchors.rightMargin: 34; anchors.bottom: parent.bottom
                width: Math.min(k.width * 0.50, 520); height: k.height - 30; clip: true
                Rectangle { x: 0; y: 0; width: parent.width; height: gorsel.height + 2; color: "#33000000"; border.color: "#40FFFFFF"; radius: 3
                    Image { id: gorsel; x: 1; y: 1; width: parent.width - 2; height: implicitWidth > 0 ? width * implicitHeight / implicitWidth : 0
                            source: k.modelData.gorsel || ""; sourceSize.width: 1040; asynchronous: true; smooth: true; mipmap: true }
                }
            }
            Image { visible: k.genis && gorsel.status !== Image.Ready; anchors.right: parent.right; anchors.rightMargin: 70; anchors.verticalCenter: parent.verticalCenter
                    width: 150; height: 150; sourceSize.width: 300; source: v.simge(k.modelData); fillMode: Image.PreserveAspectFit; asynchronous: true; smooth: true }
        }
    }

    component Ok: Rectangle {
        property int yon: 1
        width: 34; height: 34; radius: 17; z: 3; color: om.containsMouse ? "#A6000000" : "#73000000"
        anchors.verticalCenter: parent.verticalCenter
        opacity: ust.hovered && v.kartlar.length > 1 ? 1 : 0; visible: opacity > 0
        Behavior on opacity { NumberAnimation { duration: Tema.sure(150) } }
        Text { anchors.centerIn: parent; anchors.verticalCenterOffset: -2; text: parent.yon > 0 ? "›" : "‹"; color: "white"; font.family: Tema.yazi; font.pixelSize: 24 }
        MouseArea { id: om; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: v.git(parent.yon) }
    }
    Ok { yon: -1; anchors.left: parent.left; anchors.leftMargin: 8 }
    Ok { yon: 1; anchors.right: parent.right; anchors.rightMargin: 8 }

    Row {
        z: 3; spacing: 0; x: 24; anchors.bottom: parent.bottom; anchors.bottomMargin: 6; visible: v.kartlar.length > 1
        Repeater { model: v.kartlar.length
            Item { required property int index; width: 18; height: 18
                Rectangle { anchors.centerIn: parent; width: 7; height: 7; radius: 3.5; color: parent.index === v.sira ? "white" : "#66FFFFFF" }
                MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: { v.sira = parent.index; zaman.restart() } } } }
    }
}
