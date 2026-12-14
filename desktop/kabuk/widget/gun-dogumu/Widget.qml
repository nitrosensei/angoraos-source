import QtQuick
import Angora
import AngoraWidget

// Gün Doğumu / Batımı (Apple Hava'daki güneş kartı gibi): sıradaki olay, güneşin gün içindeki yolu
// (ufkun altı soluk), gün uzunluğu ve yarına göre değişim. Saatler seçilen konumun yerel saatidir.
WidgetKutu {
    id: w
    readonly property var konum: ayar.konum && ayar.konum.enlem !== undefined ? ayar.konum : null
    readonly property var sec: konum ? { enlem: konum.enlem, boylam: konum.boylam } : null
    readonly property var h: sec ? veri("hava", sec) : ({})
    readonly property var g0: (h.gunluk || [])[0] || null
    readonly property var g1: (h.gunluk || [])[1] || null
    readonly property bool var_: !!g0 && !!g0.dogus && !!g0.batis
    property date simdi: new Date()
    Timer { interval: 30000; running: w.gorunur; repeat: true; triggeredOnStart: true; onTriggered: w.simdi = new Date() }
    // Konumun yerel saatinde günün dakikası
    readonly property real yerelDk: {
        var utc = simdi.getTime() + simdi.getTimezoneOffset() * 60000 + (h.utcFark || 0) * 1000
        var d = new Date(utc)
        return d.getHours() * 60 + d.getMinutes() + d.getSeconds() / 60
    }
    function dk(s) { var p = (s || "0:0").split(":"); return +p[0] * 60 + +p[1] }
    readonly property real dogus: var_ ? dk(g0.dogus) : 360
    readonly property real batis: var_ ? dk(g0.batis) : 1080
    readonly property bool gunduz: yerelDk >= dogus && yerelDk < batis
    // Sıradaki olay
    readonly property string olay: yerelDk < dogus ? "dogus" : yerelDk < batis ? "batis" : "yarinDogus"
    readonly property string olaySaat: !var_ ? "" : olay === "dogus" ? g0.dogus : olay === "batis" ? g0.batis : (g1 ? g1.dogus : g0.dogus)
    readonly property string digerYazi: !var_ ? "" : olay === "batis" ? "Gün doğumu: " + g0.dogus : "Gün batımı: " + (olay === "dogus" ? g0.batis : (g1 ? g1.batis : g0.batis))
    function sure(sn) { var m = Math.round(sn / 60); return Math.floor(m / 60) + " sa " + (m % 60) + " dk" }
    readonly property string degisim: {
        if (!g0 || !g1 || !g0.gunSuresi || !g1.gunSuresi) return ""
        var f = Math.round((g1.gunSuresi - g0.gunSuresi) / 60)
        return f === 0 ? "Yarın aynı uzunlukta" : "Yarın " + Math.abs(f) + " dk " + (f > 0 ? "daha uzun" : "daha kısa")
    }

    zeminGradyan: Gradient {
        GradientStop { position: 0; color: w.gunduz ? "#3B82D6" : "#141B33" }
        GradientStop { position: 1; color: w.gunduz ? "#F2A65A" : "#3A2E5C" }
    }
    koyuZemin: true

    Bos { visible: !w.var_; simge: 0xF059C; eylem: w.konum ? "" : "Konum Seç"; onTik: w.duzenle()
          yazi: !w.konum ? "Güneş saatleri için bir konum seçin" : w.hataVar("hava", w.sec) ? "Güneş saatleri alınamadı" : "Yükleniyor…" }

    Column {
        id: bilgi
        visible: w.var_
        width: w.kucuk ? parent.width : 132
        spacing: 0
        WBaslik { simge: w.olay === "batis" ? 0xF059B : 0xF059C; yazi: w.olay === "batis" ? "GÜN BATIMI" : "GÜN DOĞUMU"; renk: "#E6FFFFFF"; boyut: 11 }
        WYazi { text: w.olaySaat || ""; boyut: w.kucuk ? 32 : 36; kalinlik: Font.Normal; topPadding: 2 }
        WYazi { visible: !w.kucuk; width: parent.width; text: (w.konum ? w.konum.ad : "") + (w.olay === "yarinDogus" ? " · yarın" : ""); tur: 2; boyut: 12 }
    }
    Column {
        visible: w.var_
        anchors.bottom: parent.bottom
        width: w.kucuk ? parent.width : 132
        spacing: 1
        WYazi { visible: !w.kucuk; width: parent.width; text: "Gün: " + w.sure(w.g0 ? w.g0.gunSuresi : 0); boyut: 12; tur: 2 }
        WYazi { visible: !w.kucuk && w.degisim !== ""; width: parent.width; text: w.degisim; boyut: 12; tur: 2 }
        WYazi { width: parent.width; text: w.digerYazi; boyut: w.kucuk ? 11 : 12; tur: w.kucuk ? 2 : 1 }
    }

    // Güneşin yolu: gece yarısından gece yarısına kosinüs eğrisi; ufuk çizgisi doğuş/batış seviyesinde
    Canvas {
        id: egri
        visible: w.var_
        x: w.kucuk ? 0 : bilgi.width + 12
        y: w.kucuk ? 54 : 4
        width: parent.width - x
        height: w.kucuk ? 44 : parent.height - 8
        readonly property real ufuk: Math.cos(Math.PI * (w.dogus - (w.dogus + w.batis) / 2) / 720)    // ufkun eğri üzerindeki değeri
        function yNokta(m) {
            var c = Math.cos(Math.PI * (m - (w.dogus + w.batis) / 2) / 720)            // öğlede 1
            return height * 0.5 - (c - ufuk) / (1 + Math.abs(ufuk)) * height * 0.44
        }
        onPaint: {
            var c = getContext("2d")
            c.reset()
            var uy = yNokta(w.dogus)
            c.lineWidth = 2
            // Ufkun altı (soluk)
            c.beginPath()
            for (var i = 0; i <= 96; i++) { var m = i * 15; var x = m / 1440 * width; var y = yNokta(m); if (i === 0) c.moveTo(x, y); else c.lineTo(x, y) }
            c.strokeStyle = "rgba(255,255,255,0.28)"
            c.stroke()
            // Ufkun üstü (gündüz yayı)
            c.save()
            c.beginPath(); c.rect(0, 0, width, uy); c.clip()
            c.beginPath()
            for (var j = 0; j <= 96; j++) { var m2 = j * 15; var x2 = m2 / 1440 * width; var y2 = yNokta(m2); if (j === 0) c.moveTo(x2, y2); else c.lineTo(x2, y2) }
            c.strokeStyle = "rgba(255,255,255,0.95)"
            c.stroke()
            c.restore()
            // Ufuk
            c.beginPath(); c.moveTo(0, uy); c.lineTo(width, uy)
            c.lineWidth = 1; c.strokeStyle = "rgba(255,255,255,0.45)"; c.stroke()
            // Güneş
            var gx = w.yerelDk / 1440 * width, gy = yNokta(w.yerelDk)
            if (w.gunduz) {
                var gr = c.createRadialGradient(gx, gy, 0, gx, gy, 12)
                gr.addColorStop(0, "rgba(255,230,140,0.9)"); gr.addColorStop(1, "rgba(255,230,140,0)")
                c.fillStyle = gr; c.beginPath(); c.arc(gx, gy, 12, 0, Math.PI * 2); c.fill()
            }
            c.beginPath(); c.arc(gx, gy, 5, 0, Math.PI * 2)
            c.fillStyle = w.gunduz ? "#FFFFFF" : "rgba(255,255,255,0.55)"; c.fill()
        }
        Connections { target: w; function onYerelDkChanged() { egri.requestPaint() } function onDogusChanged() { egri.requestPaint() } function onBatisChanged() { egri.requestPaint() } }
        onWidthChanged: requestPaint()
        onHeightChanged: requestPaint()
    }
}
