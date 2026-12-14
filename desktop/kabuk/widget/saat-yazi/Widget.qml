import QtQuick
import Angora
import AngoraWidget

// Yazıyla Saat: "dörde yirmi var", "on ikiyi çeyrek geçiyor". Sayılar kalın, bağlaçlar soluk.
WidgetKutu {
    id: w
    property date simdi: new Date()
    Timer { interval: 5000; running: w.gorunur; repeat: true; triggeredOnStart: true; onTriggered: w.simdi = new Date() }

    readonly property var sayilar: ["", "bir", "iki", "üç", "dört", "beş", "altı", "yedi", "sekiz", "dokuz", "on", "on bir", "on iki"]
    readonly property var belirtme: ["", "biri", "ikiyi", "üçü", "dördü", "beşi", "altıyı", "yediyi", "sekizi", "dokuzu", "onu", "on biri", "on ikiyi"]
    readonly property var yonelme: ["", "bire", "ikiye", "üçe", "dörde", "beşe", "altıya", "yediye", "sekize", "dokuza", "ona", "on bire", "on ikiye"]
    readonly property var onlar: ["", "on", "yirmi"]
    function dakikaYazi(d) {
        if (d === 15) return "çeyrek"
        var o = Math.floor(d / 10), b = d % 10
        return [onlar[o], sayilar[b]].filter(function (x) { return x }).join(" ")
    }
    function saat12(h) { h = h % 12; return h === 0 ? 12 : h }
    // Döner: [[metin, vurgulu], ...]
    readonly property var parcalar: {
        var h = simdi.getHours(), d = simdi.getMinutes()
        if (ayar.dakika === "bes") { d = Math.round(d / 5) * 5; if (d === 60) { d = 0; h++ } }
        var s = saat12(h), sonraki = saat12(h + 1)
        if (d === 0) return [["saat", false], [sayilar[s], true]]
        if (d === 30) return [[sayilar[s], true], ["buçuk", true]]
        if (d < 30) return [[belirtme[s], true], [dakikaYazi(d), true], ["geçiyor", false]]
        return [[yonelme[sonraki], true], [dakikaYazi(60 - d), true], ["var", false]]
    }
    readonly property string zamanDilimi: {
        var h = simdi.getHours()
        return h < 5 ? "gece" : h < 11 ? "sabah" : h < 13 ? "öğle" : h < 18 ? "öğleden sonra" : h < 22 ? "akşam" : "gece"
    }
    readonly property string soluk: koyu ? "#7C7C82" : "#A1A1A6"     // StyledText saydamlığı desteklemez: düz gri
    function html(c) { return String(c).replace(/[&<>]/g, function (x) { return { "&": "&amp;", "<": "&lt;", ">": "&gt;" }[x] }) }
    readonly property string zengin: parcalar.map(function (p) {
        return p[1] ? "<font color='" + (w.koyu ? "#FFFFFF" : "#1D1D1F") + "'>" + html(p[0]) + "</font>"
                    : "<font color='" + w.soluk + "'>" + html(p[0]) + "</font>"
    }).join(" ")

    WYazi {
        text: w.zamanDilimi.toLocaleUpperCase("tr"); color: "#FF9F0A"; boyut: 11; kalinlik: Font.Bold; font.letterSpacing: 0.5
    }
    Text {
        y: 20
        width: parent.width; height: parent.height - y - (w.kucuk ? 0 : 18)
        text: w.zengin
        textFormat: Text.StyledText
        wrapMode: Text.WordWrap
        verticalAlignment: Text.AlignBottom
        font.family: Tema.yazi; font.weight: Font.Bold
        font.pixelSize: w.kucuk ? 25 : 30
        lineHeight: 0.92
        fontSizeMode: Text.Fit; minimumPixelSize: 15
        color: w.metin
    }
    WYazi {
        visible: !w.kucuk
        anchors.bottom: parent.bottom
        text: w.simdi.toLocaleDateString(w.tr, "d MMMM dddd") + " · " + Qt.formatTime(w.simdi, "HH:mm")
        tur: 2; boyut: 12
    }
}
