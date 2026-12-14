import QtQuick

// Kare zamanı ölçümü (geliştirme aracı, normalde kapalı): ayarlar.json'da "kare_olcum": true iken kabuk yüzeylerinin
// kare aralıkları (frameSwapped) toplanır. Qt yalnız bir şey değişince çizer: art arda gelen kareler bir canlandırma
// "patlaması"dır; patlama bitince (250 ms sessizlik) günlüğe yazılır (~/.cache/angora-kabuk.log):
//   kare <yüzey>: <kare> kare <süre> ms · <fps> fps · ort <ms> · p95 <ms> · en uzun <ms> · takılma(>25ms) <adet>
QtObject {
    id: o
    readonly property bool acik: kabuk.a.kare_olcum === true
    property var _bagli: ({})
    property var _veri: ({})
    function _bagla() {
        var l = [["kilit", kabuk.kilitEkrani], ["ana", kabuk.anaEkran], ["degistirici", kabuk.degistiriciKatmani],
                 ["merkez", kabuk.cekmeceKatmani], ["durum", kabuk.durumCubugu], ["ev", kabuk.evCubugu],
                 ["arama", kabuk.aramaKatmani]]
        l.forEach(function (x) {
            if (!x[1] || o._bagli[x[0]]) return
            o._bagli[x[0]] = true
            var ad = x[0]
            x[1].frameSwapped.connect(function () { if (o.acik) o._kare(ad) })
        })
    }
    function _kare(ad) {
        var t = Date.now(), d = _veri[ad]
        if (!d || t - d.son > 250) { if (d) _yaz(ad, d); d = _veri[ad] = { bas: t, son: t, a: [] } }
        else { d.a.push(t - d.son); d.son = t }
        _bitis.restart()
    }
    function _yaz(ad, d) {
        var n = d.a.length
        if (n < 5) return
        var s = d.a.slice().sort(function (x, y) { return x - y })
        var top = 0, tk = 0
        d.a.forEach(function (x) { top += x; if (x > 25) tk++ })
        console.log("kare " + ad + ": " + n + " kare " + (d.son - d.bas) + " ms · " + (n * 1000 / Math.max(1, d.son - d.bas)).toFixed(1)
                    + " fps · ort " + (top / n).toFixed(1) + " · p95 " + s[Math.min(n - 1, Math.floor(n * 0.95))]
                    + " · en uzun " + s[n - 1] + " · takılma " + tk)
    }
    property Timer _bitis: Timer {
        interval: 300
        onTriggered: {
            var t = Date.now()
            for (var ad in o._veri) { var d = o._veri[ad]; if (d && t - d.son > 250) { o._yaz(ad, d); delete o._veri[ad] } }
        }
    }
    property Timer _baglayici: Timer { interval: 2000; repeat: true; running: o.acik; triggeredOnStart: true; onTriggered: o._bagla() }
}
