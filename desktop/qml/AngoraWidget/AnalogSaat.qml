import QtQuick
import Angora

// Apple tarzı analog saat kadranı. farkDk: yerel saate göre dakika farkı (dünya saatleri).
Item {
    id: s
    property date simdi: new Date()
    property real farkDk: 0
    property bool koyuKadran: Tema.koyu
    property bool rakamlar: true
    property bool saniyeli: true
    property color ibreRengi: "#FF9F0A"
    width: 120; height: 120
    readonly property real r: width / 2
    readonly property date t: new Date(simdi.getTime() + farkDk * 60000)
    readonly property real sn: t.getSeconds() + (saniyeli ? 0 : 0)
    readonly property real dk: t.getMinutes() + t.getSeconds() / 60
    readonly property real sa: (t.getHours() % 12) + dk / 60
    readonly property color yuz: koyuKadran ? "#1C1C1E" : "#FFFFFF"
    readonly property color yazi: koyuKadran ? "#FFFFFF" : "#1D1D1F"

    Rectangle { anchors.fill: parent; radius: width / 2; color: s.yuz
                border.width: s.koyuKadran ? 0 : 0.5; border.color: "#1A000000" }
    // Dakika çentikleri
    Repeater {
        model: 60
        delegate: Rectangle {
            required property int index
            readonly property bool buyuk: index % 5 === 0
            visible: !s.rakamlar || !buyuk
            width: buyuk ? s.r * 0.035 : s.r * 0.018; height: buyuk ? s.r * 0.12 : s.r * 0.06
            radius: width / 2
            color: buyuk ? s.yazi : Qt.rgba(s.yazi.r, s.yazi.g, s.yazi.b, 0.35)
            x: s.r - width / 2; y: s.r * 0.04
            transform: Rotation { origin.x: width / 2; origin.y: s.r - s.r * 0.04; angle: index * 6 }
        }
    }
    Repeater {
        model: s.rakamlar ? 12 : 0
        delegate: Text {
            required property int index
            readonly property real a: (index + 1) * Math.PI / 6
            text: index + 1
            x: s.r + Math.sin(a) * s.r * 0.76 - width / 2
            y: s.r - Math.cos(a) * s.r * 0.76 - height / 2
            color: s.yazi; font.family: Tema.yazi; font.pixelSize: Math.max(7, s.r * 0.22); font.weight: Font.DemiBold
        }
    }
    component Ibre: Rectangle {
        property real aci
        property real boy
        property real kalin
        property real kuyruk: 0
        width: kalin; height: boy + kuyruk; radius: kalin / 2
        x: s.r - kalin / 2; y: s.r - boy
        transform: Rotation { origin.x: width / 2; origin.y: boy; angle: aci }
        antialiasing: true
    }
    Ibre { aci: s.sa * 30; boy: s.r * 0.5; kalin: Math.max(2, s.r * 0.07); color: s.yazi }
    Ibre { aci: s.dk * 6; boy: s.r * 0.78; kalin: Math.max(1.6, s.r * 0.05); color: s.yazi }
    Rectangle { width: s.r * 0.11; height: width; radius: width / 2; anchors.centerIn: parent; color: s.yazi }
    Ibre { visible: s.saniyeli; aci: s.sn * 6; boy: s.r * 0.84; kalin: Math.max(1, s.r * 0.022); kuyruk: s.r * 0.18; color: s.ibreRengi }
    Rectangle { visible: s.saniyeli; width: s.r * 0.07; height: width; radius: width / 2; anchors.centerIn: parent; color: s.ibreRengi
                Rectangle { width: parent.width * 0.45; height: width; radius: width / 2; anchors.centerIn: parent; color: s.yuz } }
}
