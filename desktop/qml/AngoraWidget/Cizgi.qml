import QtQuick
import QtQuick.Shapes

// Küçük çizgi grafiği: degerler dizisi; altında yumuşak renk geçişi; isteğe bağlı kesikli referans çizgisi.
Item {
    id: c
    property var degerler: []
    property color renk: "#30D158"
    property real kalinlik: 1.6
    property bool dolgu: true
    property real enAz: NaN          // verilmezse veriden
    property real enCok: NaN
    property real referans: NaN      // ör. önceki kapanış
    readonly property var _l: (degerler || []).filter(function (x) { return x !== null && x !== undefined && !isNaN(x) })
    readonly property real _min: !isNaN(enAz) ? enAz : Math.min.apply(null, _l.concat(isNaN(referans) ? [] : [referans]))
    readonly property real _max: !isNaN(enCok) ? enCok : Math.max.apply(null, _l.concat(isNaN(referans) ? [] : [referans]))
    function _y(v) { var a = _max - _min; return a <= 0 || !isFinite(a) ? height / 2 : height - 1 - (v - _min) / a * (height - 2) }
    readonly property var noktalar: {
        var l = [], n = _l.length
        for (var i = 0; i < n; i++) l.push(Qt.point(n === 1 ? 0 : i * width / (n - 1), _y(_l[i])))
        return l
    }
    readonly property var alan: noktalar.length > 1 ? [Qt.point(0, height)].concat(noktalar).concat([Qt.point(width, height)]) : []
    Shape {
        anchors.fill: parent
        visible: c.noktalar.length > 1
        preferredRendererType: Shape.CurveRenderer
        ShapePath {
            strokeColor: "transparent"
            fillGradient: LinearGradient { x1: 0; y1: 0; x2: 0; y2: c.height
                GradientStop { position: 0; color: Qt.rgba(c.renk.r, c.renk.g, c.renk.b, c.dolgu ? 0.30 : 0) }
                GradientStop { position: 1; color: Qt.rgba(c.renk.r, c.renk.g, c.renk.b, 0) } }
            PathPolyline { path: c.alan }
        }
        ShapePath {
            fillColor: "transparent"; strokeColor: c.renk; strokeWidth: c.kalinlik
            joinStyle: ShapePath.RoundJoin; capStyle: ShapePath.RoundCap
            PathPolyline { path: c.noktalar }
        }
        ShapePath {
            fillColor: "transparent"; strokeColor: isNaN(c.referans) ? "transparent" : Qt.rgba(c.renk.r, c.renk.g, c.renk.b, 0.5)
            strokeWidth: 1; strokeStyle: ShapePath.DashLine; dashPattern: [2, 3]
            startX: 0; startY: isNaN(c.referans) ? 0 : c._y(c.referans)
            PathLine { x: c.width; y: isNaN(c.referans) ? 0 : c._y(c.referans) }
        }
    }
}
