import QtQuick
import QtQuick.Effects

// Yuvarlatılmış köşeli küçük resim (görsel dosyalar için).
Item {
    id: k
    property string yol
    property real radius: 8
    readonly property bool hazir: img.status === Image.Ready
    Image {
        id: img
        anchors.fill: parent
        source: k.yol ? "file:///" + k.yol.replace(/^\/+/, "") : ""
        sourceSize: Qt.size(k.width * 2, k.height * 2)
        fillMode: Image.PreserveAspectCrop
        asynchronous: true; autoTransform: true; smooth: true; mipmap: true
        visible: false
    }
    MultiEffect {
        anchors.fill: parent
        source: img
        visible: k.hazir
        maskEnabled: true; maskSource: maske; maskThresholdMin: 0.5; maskSpreadAtMin: 1.0
    }
    Rectangle { id: maske; anchors.fill: parent; radius: k.radius; visible: false; layer.enabled: true; antialiasing: true }
}
