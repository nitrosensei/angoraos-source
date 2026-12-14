import QtQuick
import Angora

// Aygıt karosu (Apple Ev tarzı): açıkken parlak, kapalıyken buzlu-saydam. Dokun: aç/kapa; basılı tut: ayrıntılar.
Rectangle {
    id: k
    property string kimlik
    property var d: ({})
    property bool odaGoster: false         // kategori / sık kullanılanlar sayfalarında oda adı da yazılsın
    signal dokunuldu(string kimlik)
    signal ayrintiIstendi(string kimlik)
    signal menuIstendi(string kimlik, Item oge)

    function tazele() { d = Ev.karo(kimlik) }
    onKimlikChanged: tazele()
    Component.onCompleted: tazele()
    Connections { target: Ev; function onKarolarDegisti(l) { if (l.length === 0 || l.indexOf(k.kimlik) >= 0) k.tazele() } }

    readonly property bool acik: !!d.acik
    readonly property bool yok: !!d.yanitYok
    readonly property color vurgu: d.renk || "#FFCC00"
    function parlakMi(c) { return 0.299 * c.r + 0.587 * c.g + 0.114 * c.b > 0.62 }

    implicitWidth: 176; implicitHeight: 70
    radius: 16
    color: acik ? (Tema.koyu ? "#ECECEF" : "#FFFFFF") : (Tema.koyu ? Qt.rgba(0.20, 0.20, 0.22, 0.72) : Qt.rgba(1, 1, 1, 0.58))
    border.color: acik ? "transparent" : (Tema.koyu ? "#14FFFFFF" : "#0F000000")
    opacity: yok ? 0.62 : 1
    scale: fa.pressed ? 0.965 : 1
    Behavior on scale { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }
    Behavior on color { ColorAnimation { duration: 180 } }

    Rectangle {
        id: daire
        x: 12; anchors.verticalCenter: parent.verticalCenter
        width: 38; height: 38; radius: 19
        color: k.acik ? k.vurgu : (Tema.koyu ? "#26FFFFFF" : "#12000000")
        Behavior on color { ColorAnimation { duration: 180 } }
        Simge {
            anchors.centerIn: parent
            visible: !k.d.buyuk
            kod: k.d.simge || 0; boyut: 21
            color: k.acik ? (k.parlakMi(k.vurgu) ? "#3D3000" : "white") : (Tema.koyu ? "#C7C7CC" : "#8E8E93")
        }
        Text {
            anchors.centerIn: parent
            visible: !!k.d.buyuk
            text: k.d.buyuk || ""
            width: parent.width - 4; horizontalAlignment: Text.AlignHCenter
            fontSizeMode: Text.HorizontalFit; minimumPixelSize: 9
            font.family: Tema.yazi; font.pixelSize: 13; font.weight: Font.Bold
            color: k.acik ? (k.parlakMi(k.vurgu) ? "#3D3000" : "white") : Tema.metin
        }
    }
    Column {
        anchors.left: daire.right; anchors.leftMargin: 10
        anchors.right: parent.right; anchors.rightMargin: 10
        anchors.verticalCenter: parent.verticalCenter
        spacing: 1
        Text {
            width: parent.width
            text: k.d.ad || ""
            maximumLineCount: 2; wrapMode: Text.Wrap; elide: Text.ElideRight
            color: k.acik ? "#1D1D1F" : Tema.metin
            font.family: Tema.yazi; font.pixelSize: 13; font.weight: Font.DemiBold
            lineHeight: 0.95
        }
        Text {
            width: parent.width
            text: (k.odaGoster && k.d.odaAd ? k.d.odaAd + " · " : "") + (k.d.durumYazi || "")
            elide: Text.ElideRight
            color: k.yok ? Tema.kirmizi : (k.acik ? "#6E6E73" : Tema.metin2)
            font.family: Tema.yazi; font.pixelSize: 12
        }
    }
    // Kısa geri bildirim: dokunuşta ince bir parıltı
    Rectangle { id: parilti; anchors.fill: parent; radius: parent.radius; color: "white"; opacity: 0 }
    NumberAnimation { id: parla; target: parilti; property: "opacity"; from: 0.35; to: 0; duration: 420; easing.type: Easing.OutCubic }

    MouseArea {
        id: fa
        anchors.fill: parent
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        pressAndHoldInterval: 420
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        property bool tutuldu: false
        onPressed: tutuldu = false
        onPressAndHold: { tutuldu = true; k.ayrintiIstendi(k.kimlik) }
        onClicked: (m) => {
            if (m.button === Qt.RightButton) { k.menuIstendi(k.kimlik, k); return }
            if (tutuldu) return
            if (k.d.dokun === "ayrinti" || k.yok) { k.ayrintiIstendi(k.kimlik); return }
            parla.restart()
            k.dokunuldu(k.kimlik)
        }
    }
    Rectangle { anchors.fill: parent; radius: parent.radius; color: Tema.koyu ? "white" : "black"; opacity: fa.containsMouse && !fa.pressed ? 0.04 : 0 }
}
