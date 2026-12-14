import QtQuick
import Angora
import AngoraWidget

// Dünya Saatleri (Apple Dünya Saati widget'ı gibi): her şehir için küçük analog kadran, şehir adı ve fark.
// Kadran o şehirde gündüzse açık, geceyse koyu çizilir.
WidgetKutu {
    id: w
    readonly property var sehirler: (ayar.sehirler || []).filter(function (s) { return s && s.tz }).slice(0, 4)
    readonly property var saatler: sehirler.length ? veri("saatler", { tzler: sehirler.map(function (s) { return s.tz }) }) : ({})
    property date simdi: new Date()
    Timer { interval: 1000; running: w.gorunur; repeat: true; triggeredOnStart: true; onTriggered: w.simdi = new Date() }
    function fark(tz) { return saatler.farklar && saatler.farklar[tz] !== undefined ? saatler.farklar[tz] - saatler.yerel : 0 }
    function farkYazi(tz) {
        var dk = fark(tz), t = new Date(simdi.getTime() + dk * 60000)
        var gun = t.getDate() !== simdi.getDate() ? (t > simdi ? "Yarın" : "Dün") : "Bugün"
        if (dk === 0) return gun
        var s = Math.abs(dk) / 60
        return gun + ", " + (dk > 0 ? "+" : "−") + (s % 1 ? s.toLocaleString(tr, "f", 1) : s) + " SA"
    }
    function gece(tz) { var h = new Date(simdi.getTime() + fark(tz) * 60000).getHours(); return h < 6 || h >= 18 }
    dolgu: kucuk ? 12 : 16

    Bos { visible: w.sehirler.length === 0; simge: 0xF01E7; yazi: "Şehir ekleyin" }
    MouseArea { visible: w.sehirler.length === 0; anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: w.duzenle() }

    Grid {
        visible: w.sehirler.length > 0
        anchors.centerIn: parent
        columns: w.kucuk ? 2 : 4
        columnSpacing: w.kucuk ? 10 : (parent.width - 4 * 64) / 3
        rowSpacing: 6
        Repeater {
            model: w.sehirler
            delegate: Column {
                required property var modelData
                width: w.kucuk ? 54 : 64
                spacing: w.kucuk ? 2 : 4
                AnalogSaat {
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: w.kucuk ? 44 : 60; height: width
                    simdi: w.simdi; farkDk: w.fark(modelData.tz)
                    koyuKadran: w.gece(modelData.tz); rakamlar: false; saniyeli: !w.kucuk
                }
                WYazi { width: parent.width; horizontalAlignment: Text.AlignHCenter; text: modelData.ad
                        boyut: w.kucuk ? 10 : 12; kalinlik: Font.DemiBold }
                WYazi { visible: !w.kucuk; width: parent.width; horizontalAlignment: Text.AlignHCenter; tur: 2; boyut: 10
                        text: w.farkYazi(modelData.tz) }
            }
        }
    }
}
