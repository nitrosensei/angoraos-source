import QtQuick
Rectangle {
    id: d
    property string yazi
    property bool birincil: false
    property bool tehlike: false
    property bool etkin: true
    property int simge: 0
    property string erisimAdi: ""        // yazısız (yalnız simgeli) düğmede Sesli Anlatım'ın okuyacağı ad
    signal tiklandi
    implicitWidth: Math.max(72, icerik.implicitWidth + 28)
    implicitHeight: Math.max(30, t.implicitHeight + 12)
    radius: 7
    opacity: etkin ? 1 : 0.45
    color: birincil ? (fa.pressed ? Qt.darker(Tema.vurgu, 1.15) : Tema.vurgu)
                    : (fa.pressed ? Tema.cizgi : Tema.dugme)
    border.width: birincil ? (Tema.yuksekKarsitlik ? 2 : 0) : 1
    border.color: birincil ? Tema.metin : Tema.kenar
    // Klavye ve Sesli Anlatım: Tab ile gelinir, Boşluk/Enter basar
    activeFocusOnTab: etkin && visible
    Accessible.role: Accessible.Button
    Accessible.name: d.yazi !== "" ? d.yazi : d.erisimAdi
    Accessible.focusable: true
    Accessible.onPressAction: if (d.etkin) d.tiklandi()
    Keys.onSpacePressed: (e) => { if (d.etkin && !e.isAutoRepeat) d.tiklandi() }
    Keys.onReturnPressed: if (d.etkin) d.tiklandi()
    Keys.onEnterPressed: if (d.etkin) d.tiklandi()
    OdakHalkasi { }
    Row {
        id: icerik
        anchors.centerIn: parent
        spacing: 6
        Simge { kod: d.simge; visible: d.simge !== 0; boyut: Tema.yz(15); color: t.color; anchors.verticalCenter: parent.verticalCenter }
        Text {
            id: t
            text: d.yazi
            color: d.birincil ? "white" : (d.tehlike ? Tema.kirmizi : Tema.metin)
            font.family: Tema.yazi; font.pixelSize: Tema.yz(13); font.weight: Font.Medium
            anchors.verticalCenter: parent.verticalCenter
        }
    }
    MouseArea { id: fa; anchors.fill: parent; enabled: d.etkin; cursorShape: Qt.PointingHandCursor; onClicked: d.tiklandi() }
}
