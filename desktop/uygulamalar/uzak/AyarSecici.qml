import QtQuick
import QtQuick.Controls.Basic as C
import Angora

Satir {
    id: ss
    property var secenekler: []
    property var deger
    property bool etkin: true
    property int genislik: 230
    signal degistir(var v)
    opacity: etkin ? 1 : 0.45
    Secici {
        width: ss.genislik; enabled: ss.etkin
        secenekler: ss.secenekler
        currentIndex: { for (var i = 0; i < ss.secenekler.length; i++) if (ss.secenekler[i].deger === ss.deger) return i; return 0 }
        onActivated: (i) => ss.degistir(ss.secenekler[i].deger)
    }
}
