import QtQuick

// Fiziksel yay (sönümlü salınım; iOS UISpringTimingParameters ile aynı model). Kare başına bir kez "deger" yazılır,
// hesap alt adımlarla yapılır (kare süresi oynasa da kararlı). Parmakla sürüklenen bir değer bırakılınca parmağın
// hızıyla devam eder: git(hedef, hiz). Yarıda yeni hedef verilirse hız korunur (geçiş kesilmez, kırılmaz).
//   Yay { id: y; tur: "varsayilan" }   oge.scale: y.deger
//   y.koy(0.4)          → parmak izlerken (canlandırma durur)
//   y.git(1, hiz)       → bırakınca (hiz: birim/sn)
FrameAnimation {
    id: y
    property real deger: 0
    property real hiz: 0                 // birim/sn
    property real hedef: 0
    property string tur: "varsayilan"
    property real tepki: Hareket.yay(tur)[0]
    property real sonum: Hareket.yay(tur)[1]
    property real esik: 0.001            // bu kadar yakın ve yavaşsa durur (pikselde ~0.5 verin)
    signal bitti()

    function git(h, v) {
        hedef = h
        if (v !== undefined && !isNaN(v)) hiz = v
        if (Math.abs(deger - hedef) < esik && Math.abs(hiz) < esik * 8) { deger = hedef; hiz = 0; stop(); bitti(); return }
        if (!running) start()
    }
    function koy(d) { if (running) stop(); deger = d; hedef = d; hiz = 0 }
    function dur() { if (running) stop(); hiz = 0 }

    onTriggered: {
        var dt = Math.max(0.001, Math.min(frameTime, 0.05))
        var w0 = 2 * Math.PI / Math.max(0.05, tepki)
        var k = w0 * w0, c = 2 * sonum * w0
        var x = deger, v = hiz, n = Math.ceil(dt / 0.004), h = dt / n
        for (var i = 0; i < n; i++) {               // yarı örtük Euler
            v += (-k * (x - hedef) - c * v) * h
            x += v * h
        }
        if (Math.abs(x - hedef) < esik && Math.abs(v) < esik * 8) {
            hiz = 0; deger = hedef; stop(); bitti(); return
        }
        hiz = v; deger = x
    }
}
