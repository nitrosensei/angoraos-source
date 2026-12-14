import QtQuick
import QtQuick.Effects

// Yüz Tanıma kaydı / hesap resmi çekimi için yuvarlak kamera önizlemesi (iPadOS Face ID kurulumu gibi):
// dairede ön kameranın ayna görüntüsü, çevresinde ilerledikçe yeşile dönen çentikler. Görüntü Yuz.onizleme'den
// (yardımcı sürecin yazdığı küçük JPEG) gelir; kare yokken yüz simgesi görünür.
Item {
    id: c
    property real boyut: 220
    property string kaynak: ""            // file://…jpg?n  (her karede değişir)
    property real ilerleme: 0             // 0..1: yeşil çentikler
    property bool cetvel: true            // çevredeki çentikler
    property bool tamam: false            // kayıt bitti: yeşil daire + onay işareti
    property color renk: "#30D158"
    property color sonuk: "#4D8E8E93"
    width: boyut; height: boyut

    // Çentikler (72 adet; ilerleme kadarı yeşil)
    Repeater {
        model: c.cetvel ? 72 : 0
        Item {
            required property int index
            anchors.fill: parent
            rotation: index * 5
            Rectangle {
                anchors.horizontalCenter: parent.horizontalCenter
                width: Math.max(2, c.boyut * 0.012); radius: width / 2
                height: c.tamam || index / 72 < c.ilerleme ? c.boyut * 0.085 : c.boyut * 0.06
                color: c.tamam || index / 72 < c.ilerleme ? c.renk : c.sonuk
                Behavior on height { NumberAnimation { duration: 180 } }
                Behavior on color { ColorAnimation { duration: 180 } }
            }
        }
    }

    // Önizleme dairesi
    Item {
        id: daire
        anchors.centerIn: parent
        width: c.cetvel ? c.boyut * 0.78 : c.boyut; height: width
        Rectangle { anchors.fill: parent; radius: width / 2; color: "#1C1C1E" }
        Simge {
            anchors.centerIn: parent
            visible: resim.status !== Image.Ready || c.kaynak === ""
            kod: 0xF0C7B                       // face-recognition
            boyut: daire.width * 0.42
            color: c.tamam ? c.renk : "#8E8E93"
        }
        Image {
            id: resim
            anchors.fill: parent
            visible: false
            source: c.kaynak
            cache: false
            asynchronous: false
            fillMode: Image.PreserveAspectCrop
            sourceSize.width: 360
            layer.enabled: true
        }
        Rectangle { id: maske; anchors.fill: parent; radius: width / 2; visible: false; layer.enabled: true }
        MultiEffect {
            anchors.fill: parent
            visible: c.kaynak !== "" && resim.status === Image.Ready
            source: resim
            maskEnabled: true
            maskSource: maske
            maskThresholdMin: 0.5
            maskSpreadAtMin: 1.0
        }
        // Bitti: onay işareti
        Rectangle {
            anchors.fill: parent; radius: width / 2
            color: "#CC000000"; visible: opacity > 0; opacity: c.tamam ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: 300 } }
            Simge { anchors.centerIn: parent; kod: 0xF012C; boyut: daire.width * 0.4; color: c.renk }
        }
    }
}
