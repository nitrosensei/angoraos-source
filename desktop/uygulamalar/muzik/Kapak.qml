import QtQuick
import QtQuick.Effects
import Angora

// Albüm kapağı: yuvarlatılmış köşe (MultiEffect maskesi), ince kenar, isteğe bağlı yumuşak gölge.
// Kapak yoksa notalı degrade. kaynaklar: 4 kapak verilirse çalma listesi mozaiği çizilir.
Item {
    id: k
    property string kaynak: ""
    property var kaynaklar: []
    property real yaricap: 6
    property bool golge: false
    property bool yuvarlak: false
    property int simge: 0xF0387                 // music-note
    property color renk1: Tema.koyu ? "#4A4A4E" : "#E4E4E9"
    property color renk2: Tema.koyu ? "#363639" : "#D2D2D8"
    readonly property bool mozaik: !!kaynaklar && kaynaklar.length >= 4
    readonly property bool tek: !mozaik && !!kaynaklar && kaynaklar.length > 0
    readonly property real r: yuvarlak ? width / 2 : yaricap
    readonly property bool hazir: mozaik || im.status === Image.Ready

    MultiEffect {
        visible: k.golge
        source: golgeKaynak
        anchors.fill: golgeKaynak
        shadowEnabled: true; shadowBlur: 0.9; shadowVerticalOffset: 6
        shadowColor: Tema.koyu ? "#B0000000" : "#40000000"
        shadowScale: 0.96
    }
    Rectangle { id: golgeKaynak; anchors.fill: parent; radius: k.r; color: "black"; visible: false; layer.enabled: k.golge }

    Item {
        id: icerik
        anchors.fill: parent
        visible: false
        layer.enabled: true
        Rectangle {
            anchors.fill: parent
            gradient: Gradient {
                GradientStop { position: 0; color: k.renk1 }
                GradientStop { position: 1; color: k.renk2 }
            }
            Simge { anchors.centerIn: parent; kod: k.simge; boyut: Math.max(12, k.width * 0.36); color: Tema.koyu ? "#8E8E93" : "#9A9AA0"
                    visible: !k.hazir }
        }
        Image {
            id: im
            visible: !k.mozaik
            anchors.fill: parent
            source: k.mozaik ? "" : (k.tek ? k.kaynaklar[0] : k.kaynak)
            sourceSize: Qt.size(Math.min(1024, Math.ceil(k.width * 2)), Math.min(1024, Math.ceil(k.width * 2)))
            fillMode: Image.PreserveAspectCrop
            asynchronous: true; smooth: true; mipmap: true
            opacity: status === Image.Ready ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: 160 } }
        }
        Grid {
            visible: k.mozaik
            anchors.fill: parent; columns: 2
            Repeater {
                model: k.mozaik ? k.kaynaklar.slice(0, 4) : []
                Image { required property var modelData
                        width: k.width / 2; height: k.height / 2; source: modelData; fillMode: Image.PreserveAspectCrop
                        sourceSize: Qt.size(Math.ceil(k.width), Math.ceil(k.width)); asynchronous: true; smooth: true }
            }
        }
    }
    Rectangle { id: maske; anchors.fill: parent; radius: k.r; visible: false; layer.enabled: true; layer.smooth: true }
    MultiEffect {
        anchors.fill: parent
        source: icerik
        maskEnabled: true
        maskSource: maske
        maskThresholdMin: 0.5
        maskSpreadAtMin: 1.0
    }
    Rectangle { anchors.fill: parent; radius: k.r; color: "transparent"; border.color: Tema.koyu ? "#1FFFFFFF" : "#14000000" }
}
