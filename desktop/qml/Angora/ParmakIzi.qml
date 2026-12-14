import QtQuick

// Parmak izi kaydı görseli (macOS Touch ID kurulumu gibi): büyük parmak izi, her dokunuşta alttan renklenen
// çizgiler ve dolan halka. Bitince yeşil onay işaretine döner. ParmakIzi { ilerleme: 0.4; bekliyor: true }
Item {
    id: k
    property real ilerleme: 0          // 0…1 (kaç dokunuş tamamlandı)
    property bool tamam: false
    property bool bekliyor: false      // okuyucu parmak bekliyor: hafif nabız
    property bool belirsiz: false      // okuyucu kaç dokunuş istediğini bildirmedi: halka döner
    property color renk: Tema.vurgu
    property int boyut: 200
    width: boyut; height: boyut

    function salla() { sallaAnim.restart() }
    function dokundu() { dokunAnim.restart() }

    property real gorunen: tamam ? 1 : ilerleme
    Behavior on gorunen { NumberAnimation { duration: 420; easing.type: Easing.OutCubic } }

    // Halka
    Canvas {
        id: halka
        anchors.fill: parent
        property real deger: k.gorunen
        property real don: 0
        onDegerChanged: requestPaint()
        onDonChanged: requestPaint()
        Connections { target: Tema; function onVurguChanged() { halka.requestPaint() } function onKoyuChanged() { halka.requestPaint() } }
        RotationAnimation on don { running: k.belirsiz && !k.tamam && k.visible; from: 0; to: 360; duration: 1400; loops: Animation.Infinite }
        onPaint: {
            var c = getContext("2d"); c.reset()
            var r = width / 2 - 5
            c.lineWidth = 6; c.lineCap = "round"
            c.strokeStyle = Tema.cizgi
            c.beginPath(); c.arc(width / 2, height / 2, r, 0, Math.PI * 2); c.stroke()
            c.strokeStyle = k.tamam ? Tema.yesil : k.renk
            c.beginPath()
            if (k.belirsiz && !k.tamam) {
                var b = don * Math.PI / 180
                c.arc(width / 2, height / 2, r, b, b + Math.PI * 0.5)
            } else if (deger > 0) {
                c.arc(width / 2, height / 2, r, -Math.PI / 2, -Math.PI / 2 + Math.PI * 2 * Math.min(1, deger))
            }
            c.stroke()
        }
    }

    Item {
        id: govde
        anchors.centerIn: parent
        width: k.boyut * 0.62; height: width
        opacity: k.tamam ? 0 : 1
        Behavior on opacity { NumberAnimation { duration: 300 } }

        // Soluk taban
        Simge { id: taban; anchors.fill: parent; kod: Tema.i.parmakIzi; boyut: govde.width; color: Tema.metin3; opacity: 0.55 }
        // Alttan yukarı renklenen çizgiler
        Item {
            anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom
            height: parent.height * k.gorunen
            clip: true
            Simge { anchors.horizontalCenter: parent.horizontalCenter; anchors.bottom: parent.bottom
                    width: govde.width; height: govde.height; kod: Tema.i.parmakIzi; boyut: govde.width; color: k.renk }
        }
        SequentialAnimation on scale {
            running: k.bekliyor && !k.tamam && k.visible; loops: Animation.Infinite
            NumberAnimation { to: 1.04; duration: 900; easing.type: Easing.InOutSine }
            NumberAnimation { to: 1.0; duration: 900; easing.type: Easing.InOutSine }
        }
    }

    // Bitti: onay işareti
    Rectangle {
        anchors.centerIn: parent
        width: k.boyut * 0.5; height: width; radius: width / 2; color: Tema.yesil
        scale: k.tamam ? 1 : 0.4; opacity: k.tamam ? 1 : 0
        Behavior on scale { NumberAnimation { duration: 380; easing.type: Easing.OutBack } }
        Behavior on opacity { NumberAnimation { duration: 250 } }
        Simge { anchors.centerIn: parent; kod: Tema.i.tik; boyut: parent.width * 0.62; color: "white" }
    }

    SequentialAnimation {
        id: sallaAnim
        NumberAnimation { target: govde; property: "anchors.horizontalCenterOffset"; to: -12; duration: 50 }
        NumberAnimation { target: govde; property: "anchors.horizontalCenterOffset"; to: 12; duration: 70 }
        NumberAnimation { target: govde; property: "anchors.horizontalCenterOffset"; to: -8; duration: 60 }
        NumberAnimation { target: govde; property: "anchors.horizontalCenterOffset"; to: 4; duration: 50 }
        NumberAnimation { target: govde; property: "anchors.horizontalCenterOffset"; to: 0; duration: 40 }
    }
    SequentialAnimation {
        id: dokunAnim
        NumberAnimation { target: govde; property: "scale"; to: 0.93; duration: 90; easing.type: Easing.OutQuad }
        NumberAnimation { target: govde; property: "scale"; to: 1.0; duration: 260; easing.type: Easing.OutBack }
    }
}
