import QtQuick
import Angora

// Müzik'e özgü eylem düğmesi (Apple Music'teki "Çal" / "Karıştır"): birincil = uygulama renginde dolu.
Rectangle {
    id: d
    property var ana
    property string yazi: ""
    property int simge: 0
    property bool birincil: false
    property bool genis: true
    property bool etkin: true
    property color renk: ana ? ana.tint : Tema.vurgu
    signal tiklandi
    implicitWidth: genis ? Math.max(112, r.implicitWidth + 32) : 32
    implicitHeight: 32
    radius: 8
    opacity: etkin ? 1 : 0.4
    color: birincil ? (ma.pressed ? Qt.darker(renk, 1.15) : ma.containsMouse ? Qt.lighter(renk, 1.06) : renk)
                    : (ma.pressed ? (Tema.koyu ? "#48484B" : "#DCDCE0") : ma.containsMouse ? (Tema.koyu ? "#424245" : "#E3E3E7")
                                  : (Tema.koyu ? "#38383B" : "#ECECEF"))
    Behavior on color { ColorAnimation { duration: 100 } }
    Row {
        id: r
        anchors.centerIn: parent
        spacing: 6
        Simge { visible: d.simge !== 0; kod: d.simge; boyut: d.genis ? 17 : 19; color: d.birincil ? "white" : d.renk; anchors.verticalCenter: parent.verticalCenter }
        Text { visible: d.yazi !== ""; text: d.yazi; color: d.birincil ? "white" : d.renk; font.family: Tema.yazi; font.pixelSize: 13
               font.weight: Font.DemiBold; anchors.verticalCenter: parent.verticalCenter }
    }
    MouseArea { id: ma; anchors.fill: parent; hoverEnabled: true; enabled: d.etkin; cursorShape: Qt.PointingHandCursor; onClicked: d.tiklandi() }
}
