import QtQuick
import Angora
import AngoraWidget

// Dijital Saat: büyük ince rakamlar (tabular), altında tarih; başka şehir seçildiyse adı ve farkı.
WidgetKutu {
    id: w
    readonly property var konum: ayar.konum || null
    readonly property var saatler: konum && konum.tz ? veri("saatler", { tzler: [konum.tz] }) : ({})
    readonly property real fark: konum && saatler.farklar && saatler.farklar[konum.tz] !== undefined ? saatler.farklar[konum.tz] - saatler.yerel : 0
    readonly property bool saniyeli: ayar.saniye === true
    property date simdi: new Date()
    Timer { interval: w.saniyeli ? 1000 : 5000; running: w.gorunur; repeat: true; triggeredOnStart: true; onTriggered: w.simdi = new Date() }
    readonly property date t: new Date(simdi.getTime() + fark * 60000)
    readonly property string farkYazi: {
        if (!konum) return ""
        var s = Math.round(fark / 60 * 10) / 10
        return s === 0 ? "Aynı saat" : (s > 0 ? "+" : "−") + Math.abs(s).toLocaleString(tr, "f", s % 1 ? 1 : 0) + " SA"
    }

    WYazi {
        id: ust
        width: parent.width
        text: (w.konum ? w.konum.ad : w.t.toLocaleDateString(w.tr, "dddd")).toLocaleUpperCase("tr")
        color: "#FF9F0A"; boyut: 11; kalinlik: Font.Bold; font.letterSpacing: 0.5
    }
    Row {
        id: rakam
        anchors.verticalCenter: parent.verticalCenter
        anchors.verticalCenterOffset: w.kucuk ? 0 : -4
        spacing: 2
        WYazi { id: hm; text: Qt.formatTime(w.t, "HH:mm"); boyut: w.kucuk ? (w.saniyeli ? 40 : 46) : 74; kalinlik: Font.Light
                font.letterSpacing: w.kucuk ? -1 : -2 }
        WYazi { visible: w.saniyeli; anchors.baseline: hm.baseline; text: Qt.formatTime(w.t, "ss"); tur: 2
                boyut: w.kucuk ? 16 : 26; kalinlik: Font.Normal }
    }
    WYazi {
        anchors.bottom: parent.bottom
        width: parent.width
        text: w.konum ? w.t.toLocaleDateString(w.tr, w.kucuk ? "d MMM ddd" : "d MMMM dddd") + " · " + w.farkYazi
                      : w.t.toLocaleDateString(w.tr, w.kucuk ? "d MMMM" : "d MMMM yyyy")
        tur: 2; boyut: w.kucuk ? 12 : 13
    }
}
