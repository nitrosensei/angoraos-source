import QtQuick
import QtQuick.Window
import QtQuick.Controls.Basic as C
import Angora

// Aylar (ve Yıllar: yillar: true): her dönem için büyük bir kapak kartı. Kapak: o dönemin favorisi, yoksa kameradan
// çekilmiş bir fotoğrafı (ekran görüntüsü değil). Önce önbellekteki küçük resim, ardından ekran boyunda kapak.
GridView {
    id: gv
    property bool yillar: false
    property real ustBosluk: 0
    property real altBosluk: 0
    signal secildi(var donem)
    readonly property int sutun: yillar ? (width < 700 ? 1 : 2) : (width < 900 ? 1 : 2)
    readonly property real pay: width < 520 ? 10 : 18
    function yila(y) { for (var i = 0; i < count; i++) if (model[i].yil === y) { positionViewAtIndex(i, GridView.Beginning); return } }
    model: yillar ? Fotograflar.ozet.yillar : Fotograflar.ozet.aylar
    topMargin: ustBosluk + 6; bottomMargin: altBosluk
    leftMargin: pay; rightMargin: pay
    cellWidth: (width - 2 * pay) / sutun
    cellHeight: Math.min(cellWidth * (yillar ? 0.62 : 0.58), 460) + (yillar ? 14 : 14)
    cacheBuffer: Math.max(0, height)
    boundsBehavior: Flickable.DragOverBounds
    flickDeceleration: 2600
    C.ScrollBar.vertical: C.ScrollBar { policy: gv.contentHeight > gv.height * 1.5 ? C.ScrollBar.AsNeeded : C.ScrollBar.AlwaysOff }
    property bool _ilk: true
    onCountChanged: if (_ilk && count > 0) { _ilk = false; Qt.callLater(gv.positionViewAtEnd) }

    delegate: Item {
        id: kart
        required property var modelData
        width: gv.cellWidth; height: gv.cellHeight
        Rectangle {
            id: yuz
            anchors.fill: parent; anchors.margins: 7
            radius: 14
            color: Tema.koyu ? "#2A2A2D" : "#E4E4E8"
            clip: true
            layer.enabled: false
            scale: ka.pressed ? 0.97 : 1
            Behavior on scale { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }
            Image {
                id: kucukR
                anchors.fill: parent
                source: kart.modelData.kapakKucuk
                fillMode: Image.PreserveAspectCrop
                asynchronous: true
                sourceSize.width: 512; sourceSize.height: 512
                visible: buyukR.status !== Image.Ready
            }
            Image {
                id: buyukR
                anchors.fill: parent
                source: kart.modelData.kapakVideo ? "" : kart.modelData.kapak
                fillMode: Image.PreserveAspectCrop
                asynchronous: true
                // Ekranın fiziksel pikseli kadar: kart keskin, bellek az
                sourceSize.width: Math.round(width * Screen.devicePixelRatio)
                sourceSize.height: Math.round(height * Screen.devicePixelRatio)
                opacity: status === Image.Ready ? 1 : 0
                Behavior on opacity { NumberAnimation { duration: 180 } }
            }
            Rectangle {
                anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom
                height: parent.height * 0.5
                gradient: Gradient { GradientStop { position: 0; color: "#00000000" } GradientStop { position: 1; color: "#99000000" } }
            }
            Rectangle {
                anchors.left: parent.left; anchors.right: parent.right; anchors.top: parent.top
                height: 70; visible: kart.modelData.yil !== undefined
                gradient: Gradient { GradientStop { position: 0; color: "#55000000" } GradientStop { position: 1; color: "#00000000" } }
            }
            Column {
                x: 18; anchors.bottom: parent.bottom; anchors.bottomMargin: 16
                spacing: 2
                Text {
                    text: gv.yillar ? kart.modelData.baslik : kart.modelData.ay
                    color: "white"; font.family: Tema.yazi; font.weight: Font.Bold
                    font.pixelSize: gv.yillar ? 40 : 30
                }
                Text {
                    text: (gv.yillar ? "" : (kart.modelData.yil + "  ·  ")) + gv.sayiYazi(kart.modelData)
                    color: "#E6FFFFFF"; font.family: Tema.yazi; font.pixelSize: 14; font.weight: Font.DemiBold
                }
            }
            // Aylar: sağ altta o aydan birkaç küçük kare
            Row {
                visible: !gv.yillar && yuz.width > 420 && kart.modelData.seridi !== undefined
                anchors.right: parent.right; anchors.bottom: parent.bottom; anchors.margins: 14
                spacing: 6
                Repeater {
                    model: gv.yillar ? [] : kart.modelData.seridi
                    Rectangle {
                        required property string modelData
                        width: 46; height: 46; radius: 8; clip: true
                        color: "#40FFFFFF"; border.color: "#80FFFFFF"; border.width: 1.5
                        Image { anchors.fill: parent; anchors.margins: 1.5; source: parent.modelData; fillMode: Image.PreserveAspectCrop
                                asynchronous: true; sourceSize.width: 192; sourceSize.height: 192 }
                    }
                }
            }
            MouseArea { id: ka; anchors.fill: parent; onClicked: gv.secildi(kart.modelData) }
        }
    }
    function sayiYazi(d) {
        var l = []
        if (d.fotograf) l.push(d.fotograf + " fotoğraf")
        if (d.video) l.push(d.video + " video")
        return l.join(", ")
    }
}
