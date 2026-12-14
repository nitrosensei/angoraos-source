import QtQuick
import Angora
import AngoraWidget

// Ay Evresi: ağdan veri almaz; yeni ay / dolunay anları Meeus (Astronomical Algorithms, bölüm 49) ile
// birkaç dakika hassasiyetle hesaplanır. Ay, kuzey yarımkürede görüldüğü gibi çizilir.
WidgetKutu {
    id: w
    property date simdi: new Date()
    Timer { interval: 10 * 60000; running: w.gorunur; repeat: true; triggeredOnStart: true; onTriggered: w.simdi = new Date() }
    readonly property real sinodik: 29.530588861

    // k tam sayı → yeni ay, k + 0.5 → dolunay. Döner: Unix ms (UT ≈ TT)
    function evreAni(k) {
        var r = Math.PI / 180, T = k / 1236.85, T2 = T * T
        var jde = 2451550.09766 + 29.530588861 * k + 0.00015437 * T2
        var E = 1 - 0.002516 * T
        var M = (2.5534 + 29.1053567 * k - 0.0000014 * T2) * r
        var Mp = (201.5643 + 385.81693528 * k + 0.0107582 * T2) * r
        var F = (160.7108 + 390.67050284 * k - 0.0016118 * T2) * r
        var O = (124.7746 - 1.56375588 * k + 0.0020672 * T2) * r
        var dolu = Math.abs(k % 1) > 0.25
        var d = (dolu ? -0.40614 : -0.40720) * Math.sin(Mp) + (dolu ? 0.17302 : 0.17241) * E * Math.sin(M)
              + (dolu ? 0.01614 : 0.01608) * Math.sin(2 * Mp) + (dolu ? 0.01043 : 0.01039) * Math.sin(2 * F)
              + (dolu ? 0.00734 : 0.00739) * E * Math.sin(Mp - M) - (dolu ? 0.00515 : 0.00514) * E * Math.sin(Mp + M)
              + (dolu ? 0.00209 : 0.00208) * E * E * Math.sin(2 * M) - 0.00111 * Math.sin(Mp - 2 * F)
              - 0.00057 * Math.sin(Mp + 2 * F) + 0.00056 * E * Math.sin(2 * Mp + M) - 0.00042 * Math.sin(3 * Mp)
              + 0.00042 * E * Math.sin(M + 2 * F) + 0.00038 * E * Math.sin(M - 2 * F) - 0.00024 * E * Math.sin(2 * Mp - M)
              - 0.00017 * Math.sin(O)
        return (jde + d - 2440587.5) * 86400000
    }
    readonly property var evre: {
        var t = simdi.getTime()
        var yil = 1970 + t / 31556952000
        var k = Math.floor((yil - 2000) * 12.3685) - 2
        var sonYeni = 0, sonrakiYeni = 0, sonrakiDolu = 0
        for (var i = 0; i < 6 && !(sonrakiYeni && sonrakiDolu); i++, k++) {
            var y = evreAni(k), d = evreAni(k + 0.5)
            if (y <= t) sonYeni = y
            else if (!sonrakiYeni) sonrakiYeni = y
            if (d > t && !sonrakiDolu) sonrakiDolu = d
        }
        var yas = (t - sonYeni) / 86400000
        var p = Math.max(0, Math.min(1, yas / ((sonrakiYeni - sonYeni) / 86400000)))
        return { p: p, yas: yas, aydinlik: (1 - Math.cos(2 * Math.PI * p)) / 2,
                 dolunay: new Date(sonrakiDolu), yeniAy: new Date(sonrakiYeni) }
    }
    readonly property string ad: {
        var p = evre.p
        if (p < 0.0339 || p > 0.9661) return "Yeni Ay"
        if (Math.abs(p - 0.5) < 0.0339) return "Dolunay"
        if (Math.abs(p - 0.25) < 0.0339) return "İlk Dördün"
        if (Math.abs(p - 0.75) < 0.0339) return "Son Dördün"
        return p < 0.25 ? "Büyüyen Hilal" : p < 0.5 ? "Büyüyen Şişkin Ay" : p < 0.75 ? "Küçülen Şişkin Ay" : "Küçülen Hilal"
    }
    function gunYazi(d) {
        var bugun = new Date(simdi.getFullYear(), simdi.getMonth(), simdi.getDate())
        var f = Math.round((new Date(d.getFullYear(), d.getMonth(), d.getDate()) - bugun) / 86400000)
        return f === 0 ? "Bugün " + Qt.formatTime(d, "HH:mm") : f === 1 ? "Yarın " + Qt.formatTime(d, "HH:mm")
             : d.toLocaleDateString(tr, f < 7 ? "dddd" : "d MMM ddd")
    }

    zeminGradyan: Gradient {
        GradientStop { position: 0; color: "#0A0F24" }
        GradientStop { position: 1; color: "#1E2447" }
    }
    koyuZemin: true

    Canvas {
        id: ay
        width: w.kucuk ? 74 : 112; height: width
        x: w.kucuk ? parent.width - width + 4 : 0
        y: w.kucuk ? -4 : (parent.height - height) / 2
        onPaint: {
            var c = getContext("2d"), r = width / 2 - 2, cx = width / 2, cy = height / 2, p = w.evre.p
            c.reset()
            // Karanlık yüz (dünya ışığı)
            c.beginPath(); c.arc(cx, cy, r, 0, Math.PI * 2)
            c.fillStyle = "#262B45"; c.fill()
            c.lineWidth = 1; c.strokeStyle = "rgba(255,255,255,0.14)"; c.stroke()
            // Aydınlık bölge: aydınlık yarım daire + terminatör (elips yayı)
            var buyuyen = p <= 0.5, kc = Math.cos(2 * Math.PI * p)
            c.beginPath()
            c.moveTo(cx, cy - r)
            c.arc(cx, cy, r, -Math.PI / 2, Math.PI / 2, !buyuyen)
            for (var i = 0; i <= 48; i++) {
                var yy = r - 2 * r * i / 48
                var gen = Math.sqrt(Math.max(0, 1 - (yy / r) * (yy / r))) * r * kc
                c.lineTo(buyuyen ? cx + gen : cx - gen, cy + yy)
            }
            c.closePath()
            var g = c.createRadialGradient(cx - r * 0.3, cy - r * 0.3, r * 0.1, cx, cy, r)
            g.addColorStop(0, "#FFFDF2"); g.addColorStop(1, "#D9D3BD")
            c.fillStyle = g; c.fill()
            // Denizler (maria): hafif gölgeler, aydınlık bölgede görünür
            c.save(); c.clip()
            c.fillStyle = "rgba(120,112,90,0.22)"
            ;[[-0.25, -0.3, 0.22], [0.12, -0.1, 0.18], [-0.05, 0.25, 0.14], [0.3, 0.3, 0.1], [-0.42, 0.1, 0.12]].forEach(function (m) {
                c.beginPath(); c.arc(cx + m[0] * r, cy + m[1] * r, m[2] * r, 0, Math.PI * 2); c.fill()
            })
            c.restore()
        }
        Connections { target: w; function onEvreChanged() { ay.requestPaint() } }
        onWidthChanged: requestPaint()
    }

    Column {
        visible: w.kucuk
        anchors.bottom: parent.bottom
        width: parent.width
        WYazi { text: "%" + Math.round(w.evre.aydinlik * 100); boyut: 26; kalinlik: Font.Normal }
        WYazi { width: parent.width; text: w.ad; boyut: 13; kalinlik: Font.DemiBold }
        WYazi { width: parent.width; text: "Dolunay: " + w.evre.dolunay.toLocaleDateString(w.tr, "d MMM"); tur: 2; boyut: 11 }
    }
    Column {
        visible: !w.kucuk
        x: ay.width + 20; anchors.verticalCenter: parent.verticalCenter
        width: parent.width - x
        spacing: 2
        WYazi { text: "AY"; color: "#B9B7FF"; boyut: 11; kalinlik: Font.Bold; font.letterSpacing: 0.5 }
        WYazi { width: parent.width; text: w.ad; boyut: 18; kalinlik: Font.DemiBold }
        WYazi { width: parent.width; text: "%" + Math.round(w.evre.aydinlik * 100) + " aydınlık · " + Math.floor(w.evre.yas) + " günlük"; tur: 2; boyut: 12 }
        Item { width: 1; height: 8 }
        Satir { simge: 0xF0F62; baslik: "Dolunay"; deger: w.gunYazi(w.evre.dolunay) }
        Satir { simge: 0xF0F64; baslik: "Yeni Ay"; deger: w.gunYazi(w.evre.yeniAy) }
    }
    component Satir: Item {
        property int simge
        property string baslik
        property string deger
        width: parent.width; height: 20
        WSimge { kod: parent.simge; boyut: 14; anchors.verticalCenter: parent.verticalCenter; color: "#D9D3BD" }
        WYazi { x: 20; anchors.verticalCenter: parent.verticalCenter; text: parent.baslik; boyut: 12; kalinlik: Font.DemiBold }
        WYazi { anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; text: parent.deger; tur: 2; boyut: 12 }
    }
}
