import QtQuick
import QtQuick.Shapes

// Halka gösterge (pil, CPU, zamanlayıcı): deger 0..1; ortaya istenen öğe konur.
Item {
    id: h
    property real deger: 0
    property real kalinlik: 6
    property color renk: "#30D158"
    property color iz: "#33FFFFFF"
    property real baslangic: -90
    property bool yuvarlak: true
    default property alias ic: orta.data
    width: 56; height: 56
    Shape {
        anchors.fill: parent
        preferredRendererType: Shape.CurveRenderer
        ShapePath {
            fillColor: "transparent"; strokeColor: h.iz; strokeWidth: h.kalinlik; capStyle: ShapePath.FlatCap
            PathAngleArc { centerX: h.width / 2; centerY: h.height / 2; radiusX: (h.width - h.kalinlik) / 2; radiusY: (h.width - h.kalinlik) / 2
                           startAngle: 0; sweepAngle: 360 }
        }
        ShapePath {
            fillColor: "transparent"; strokeColor: h.deger > 0.001 ? h.renk : "transparent"; strokeWidth: h.kalinlik
            capStyle: h.yuvarlak ? ShapePath.RoundCap : ShapePath.FlatCap
            PathAngleArc { centerX: h.width / 2; centerY: h.height / 2; radiusX: (h.width - h.kalinlik) / 2; radiusY: (h.width - h.kalinlik) / 2
                           startAngle: h.baslangic; sweepAngle: 360 * Math.max(0, Math.min(1, h.deger)) }
        }
    }
    Item { id: orta; anchors.fill: parent }
}
