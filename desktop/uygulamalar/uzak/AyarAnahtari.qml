import QtQuick
import QtQuick.Controls.Basic as C
import Angora

Satir {
    id: as_
    property bool deger: false
    property bool etkin: true
    signal degistir(bool v)
    opacity: etkin ? 1 : 0.45
    Anahtar { id: an; etkin: as_.etkin; onDegisti: (v) => as_.degistir(v)
              Binding { target: an; property: "acik"; value: as_.deger } }
}
