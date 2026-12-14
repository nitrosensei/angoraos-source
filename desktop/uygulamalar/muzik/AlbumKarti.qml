import QtQuick
import Angora

// Izgara öğesi: kare kapak, altında ad ve alt yazı. Üstüne gelince sol altta çal, sağ altta "⋯" düğmesi (Apple Music gibi).
Item {
    id: kart
    property var ana
    property string kaynak: ""
    property var kaynaklar: []
    property string baslik: ""
    property string altyazi: ""
    property bool yuvarlak: false
    property bool calinir: true
    property int simge: 0xF0387
    signal acildi
    signal calindi
    signal menu(real x, real y)
    implicitHeight: width + (yuvarlak ? 30 : 42)

    HoverHandler { id: uzerinde }
    Kapak {
        id: kp
        width: parent.width; height: width
        kaynak: kart.kaynak; kaynaklar: kart.kaynaklar; yuvarlak: kart.yuvarlak; yaricap: 8; golge: true; simge: kart.simge
        scale: tik.pressed ? 0.97 : 1
        Behavior on scale { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }
        Rectangle { anchors.fill: parent; radius: kp.r; color: "#000000"; opacity: uzerinde.hovered ? 0.18 : 0
                    Behavior on opacity { NumberAnimation { duration: 140 } } }
        MouseArea { id: tik; anchors.fill: parent; cursorShape: Qt.PointingHandCursor; acceptedButtons: Qt.LeftButton | Qt.RightButton
                    onClicked: (m) => { if (m.button === Qt.RightButton) { var q = mapToItem(null, m.x, m.y); kart.menu(q.x, q.y) } else kart.acildi() } }
        // Çal
        Rectangle {
            visible: kart.calinir && !kart.yuvarlak
            opacity: uzerinde.hovered ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: 140 } }
            x: 10; anchors.bottom: parent.bottom; anchors.bottomMargin: 10
            width: 34; height: 34; radius: 17
            color: cma.containsMouse ? kart.ana.tint : "#E6FFFFFF"
            Simge { anchors.centerIn: parent; anchors.horizontalCenterOffset: 1; kod: 0xF040A; boyut: 22; color: cma.containsMouse ? "white" : "#1D1D1F" }
            MouseArea { id: cma; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: kart.calindi() }
        }
        // ⋯
        Rectangle {
            visible: !kart.yuvarlak
            opacity: uzerinde.hovered ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: 140 } }
            anchors.right: parent.right; anchors.rightMargin: 10; anchors.bottom: parent.bottom; anchors.bottomMargin: 10
            width: 34; height: 34; radius: 17
            color: mma.containsMouse ? "#F2FFFFFF" : "#B3FFFFFF"
            Simge { anchors.centerIn: parent; kod: 0xF01D8; boyut: 20; color: "#1D1D1F" }
            MouseArea { id: mma; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                        onClicked: { var q = mapToItem(null, width / 2, height); kart.menu(q.x, q.y + 4) } }
        }
    }
    Column {
        anchors.top: kp.bottom; anchors.topMargin: 8
        width: parent.width; spacing: 1
        Text { width: parent.width; text: kart.baslik; elide: Text.ElideRight; horizontalAlignment: kart.yuvarlak ? Text.AlignHCenter : Text.AlignLeft
               color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 13; font.weight: Font.Medium }
        Text { visible: kart.altyazi !== ""; width: parent.width; text: kart.altyazi; elide: Text.ElideRight
               horizontalAlignment: kart.yuvarlak ? Text.AlignHCenter : Text.AlignLeft
               color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 12 }
    }
}
