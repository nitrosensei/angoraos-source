import QtQuick
import Angora
import AngoraWidget

// Saat: küçükte yalnızca kadran (Apple'daki gibi tüm widget saat); ortada kadran + şehir, saat, tarih.
WidgetKutu {
    id: w
    readonly property var konum: ayar.konum || null
    readonly property var saatler: konum && konum.tz ? veri("saatler", { tzler: [konum.tz] }) : ({})
    readonly property real fark: konum && saatler.farklar && saatler.farklar[konum.tz] !== undefined ? saatler.farklar[konum.tz] - saatler.yerel : 0
    property date simdi: new Date()
    Timer { interval: w.ayar.saniye === false ? 10000 : 1000; running: w.gorunur; repeat: true; triggeredOnStart: true; onTriggered: w.simdi = new Date() }
    readonly property date yerelSaat: new Date(simdi.getTime() + fark * 60000)
    readonly property bool koyuKadran: ayar.kadran === "koyu" || (ayar.kadran !== "acik" && Tema.koyu)

    dolgu: kucuk ? 10 : 16
    zemin: kucuk ? (koyuKadran ? "#1C1C1E" : "#FFFFFF") : "transparent"
    koyuZemin: kucuk && koyuKadran
    acikZemin: kucuk && !koyuKadran

    AnalogSaat {
        id: kadran
        width: w.kucuk ? parent.width : parent.height; height: width
        anchors.verticalCenter: parent.verticalCenter
        simdi: w.simdi; farkDk: w.fark; koyuKadran: w.koyuKadran; saniyeli: w.ayar.saniye !== false
    }
    Column {
        visible: !w.kucuk
        anchors.left: kadran.right; anchors.leftMargin: 18; anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        spacing: 2
        WYazi { width: parent.width; text: w.konum ? w.konum.ad : "Yerel Saat"; boyut: 13; kalinlik: Font.DemiBold; color: "#FF9F0A" }
        WYazi { width: parent.width; text: Qt.formatTime(w.yerelSaat, "HH:mm"); boyut: 44; kalinlik: Font.Light }
        WYazi { width: parent.width; tur: 2; boyut: 13
                text: w.yerelSaat.toLocaleDateString(w.tr, "d MMMM dddd") }
        WYazi { visible: w.konum !== null; width: parent.width; tur: 2; boyut: 12
                text: { var d = Math.round(w.fark / 60 * 10) / 10; return d === 0 ? "Aynı saat" : (d > 0 ? "+" : "−") + Math.abs(d).toLocaleString(w.tr, "f", d % 1 ? 1 : 0) + " SA" } }
    }
}
