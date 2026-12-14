import QtQuick
import Angora

// Widget üst satırı: renkli simge + başlık (Apple widget'larındaki gibi); sağda isteğe bağlı ek yazı.
Item {
    id: b
    property int simge: 0
    property string yazi
    property string sag
    property color renk: "#0A84FF"
    property int boyut: 13
    width: parent ? parent.width : 100
    height: Math.max(sy.implicitHeight, 16)
    WSimge { id: ss; visible: b.simge !== 0; kod: b.simge; boyut: b.boyut + 2; color: b.renk; anchors.verticalCenter: parent.verticalCenter }
    WYazi { id: sy; x: ss.visible ? ss.width + 4 : 0; anchors.verticalCenter: parent.verticalCenter
            width: parent.width - x - (sagY.visible ? sagY.implicitWidth + 6 : 0)
            text: b.yazi; color: b.renk; boyut: b.boyut; kalinlik: Font.DemiBold }
    WYazi { id: sagY; visible: b.sag !== ""; anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
            text: b.sag; tur: 2; boyut: b.boyut - 1 }
}
