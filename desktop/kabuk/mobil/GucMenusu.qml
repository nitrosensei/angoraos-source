import QtQuick
import QtQuick.Window
import org.kde.layershell as LS
import Angora

// Güç menüsü (iPadOS): güç düğmesi basılı tutulunca ekran buzlanır, üstte "kapatmak için kaydır" sürgüsü belirir.
// Kazara kapanmasın diye her eylem sürgüyle onaylanır; altta Vazgeç. Kapatma/yeniden başlatma logind ile
// (polkit kuralı cihaz sahibine parola sormaz).
Window {
    id: w
    color: "transparent"
    title: "Angora Güç Menüsü"
    visible: kabuk.gucMenusu || ic.opacity > 0.01
    LS.Window.layer: LS.Window.LayerOverlay
    LS.Window.anchors: LS.Window.AnchorTop | LS.Window.AnchorBottom | LS.Window.AnchorLeft | LS.Window.AnchorRight
    LS.Window.exclusionZone: -1
    LS.Window.keyboardInteractivity: LS.Window.KeyboardInteractivityOnDemand
    LS.Window.scope: "angora-guc-menusu"

    property string kapaniyor: ""          // "kapat" | "yeniden": eylem başladı, ekran kararır

    Item {
        id: ic
        anchors.fill: parent
        opacity: kabuk.gucMenusu ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: Tema.sure(kabuk.gucMenusu ? 240 : 180); easing.type: Easing.OutCubic } }
        BuzluCam { anchors.fill: parent; radius: 0; kenar: false; renk: "#A6000000" }
        MouseArea { anchors.fill: parent; onClicked: kabuk.gucMenusu = false }

        Column {
            id: surguler
            anchors.horizontalCenter: parent.horizontalCenter
            y: kabuk.ustYukseklik + (kabuk.genis ? 48 : 60) - (kabuk.gucMenusu ? 0 : 24)
            Behavior on y { SpringAnimation { spring: 3.5; damping: 0.36; epsilon: 0.2 } }
            spacing: 18
            Surgu { metin: "kapatmak için kaydır"; renk: "#FF3B30"; kod: Tema.i.guc; eylem: "kapat" }
            Surgu { metin: "yeniden başlatmak için kaydır"; renk: "#0A84FF"; kod: Tema.i.yenidenBaslat; eylem: "yeniden" }
        }

        // Vazgeç
        Column {
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.bottom: parent.bottom; anchors.bottomMargin: kabuk.genis ? 70 : 90
            spacing: 8
            Rectangle {
                anchors.horizontalCenter: parent.horizontalCenter
                width: 64; height: 64; radius: 32; color: vz.pressed ? "#59FFFFFF" : "#33FFFFFF"
                scale: vz.pressed ? 0.92 : 1
                Behavior on scale { SpringAnimation { spring: 5; damping: 0.4 } }
                Simge { anchors.centerIn: parent; kod: Tema.i.kapat; boyut: 30; color: "white" }
                MouseArea { id: vz; anchors.fill: parent; onClicked: kabuk.gucMenusu = false }
            }
            Text { anchors.horizontalCenter: parent.horizontalCenter; text: "Vazgeç"; color: "white"
                   font.family: Tema.yazi; font.pixelSize: 15; font.weight: Font.Medium }
        }
    }
    // Eylem başlayınca ekran yumuşakça kararır (sistem kapanırken yarım kalmış arayüz görünmesin)
    Rectangle { anchors.fill: parent; color: "black"; opacity: w.kapaniyor ? 1 : 0
                Behavior on opacity { NumberAnimation { duration: 450 } } }

    Item { focus: true; Keys.onEscapePressed: kabuk.gucMenusu = false }

    component Surgu: Item {
        id: s
        property string metin
        property color renk
        property int kod
        property string eylem
        width: Math.min(w.width - 48, 380); height: 68
        Rectangle { anchors.fill: parent; radius: height / 2; color: "#40FFFFFF"; border.width: 1; border.color: "#26FFFFFF" }
        // Parlak şerit soldan sağa akar (iOS "kaydır" yazısı)
        Text {
            id: yazi
            anchors.verticalCenter: parent.verticalCenter
            x: 68 + (parent.width - 68 - width) / 2
            text: s.metin; color: "white"; font.family: Tema.yazi; font.pixelSize: 17; font.weight: Font.Medium
            opacity: Math.max(0, 1 - (dugme.x - 6) / 120) * parlak.deger
            QtObject {
                id: parlak
                property real deger: 1
                SequentialAnimation on deger {
                    running: w.visible && !Tema.azHareket; loops: Animation.Infinite
                    NumberAnimation { to: 0.55; duration: 900; easing.type: Easing.InOutSine }
                    NumberAnimation { to: 1; duration: 900; easing.type: Easing.InOutSine }
                }
            }
        }
        Rectangle {
            id: dugme
            x: 6; anchors.verticalCenter: parent.verticalCenter
            width: 56; height: 56; radius: 28; color: "white"
            Simge { anchors.centerIn: parent; kod: s.kod; boyut: 26; color: s.renk }
            Behavior on x { enabled: !ma.drag.active; SpringAnimation { spring: 4; damping: 0.38; epsilon: 0.5 } }
            MouseArea {
                id: ma
                anchors.fill: parent
                drag.target: dugme; drag.axis: Drag.XAxis; drag.minimumX: 6; drag.maximumX: s.width - dugme.width - 6
                onReleased: {
                    if (dugme.x >= s.width - dugme.width - 14) {
                        kabuk.titret(20)
                        w.kapaniyor = s.eylem
                        Mobil.guc(s.eylem)
                    } else dugme.x = 6
                }
            }
        }
    }
    onVisibleChanged: if (!visible) kapaniyor = ""
}
