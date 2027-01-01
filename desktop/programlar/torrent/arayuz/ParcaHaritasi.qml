import QtQuick
import Angora
import "bicim.js" as B
// Parça haritası: her kare bir (ya da çok parçalıysa birkaç) parça. Dolu: var, turuncu: iniyor, kırmızı çerçeve: hiçbir eşte yok.
Canvas {
    id: c
    property var veri: ({})
    readonly property int adet: veri.kutular ? veri.kutular.length : 0
    readonly property int kare: { for (var k = 14; k > 5; k--) if (Math.ceil(adet / Math.floor(width / k)) * k <= 130) return k; return 5 }
    readonly property int sutun: Math.max(1, Math.floor(width / kare))
    implicitHeight: Math.max(kare, Math.ceil(adet / sutun) * kare)
    property string _son: ""
    onVeriChanged: { var s = JSON.stringify(veri); if (s !== _son) { _son = s; requestPaint() } }
    onWidthChanged: requestPaint()
    Connections { target: Tema; function onKoyuChanged() { c.requestPaint() } }
    Accessible.role: Accessible.Graphic
    Accessible.name: "Parça haritası: " + (veri.sayi || 0) + " parçanın " + (veri["var"] || 0) + " tanesi var"
    onPaint: {
        var x = getContext("2d"); x.reset()
        var bos = Tema.koyu ? "#14FFFFFF" : "#12000000", b = kare - 1
        for (var i = 0; i < adet; i++) {
            var px = (i % sutun) * kare, py = Math.floor(i / sutun) * kare, d = veri.kutular[i]
            x.fillStyle = bos; x.fillRect(px, py, b, b)
            if (d > 0) { x.fillStyle = Qt.alpha(B.IND, 0.25 + 0.0065 * d); x.fillRect(px, py, b, b) }
            if (d < 100 && veri.inen[i]) { x.fillStyle = Tema.turuncu; x.fillRect(px, py, b, b) }
            else if (d < 100 && !veri.bulunur[i]) { x.strokeStyle = Qt.alpha(Tema.kirmizi, 0.55); x.lineWidth = 1; x.strokeRect(px + 0.5, py + 0.5, b - 1, b - 1) }
        }
    }
}
