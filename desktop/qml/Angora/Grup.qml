import QtQuick
// Ayar grubu: yuvarlak köşeli kart; içine Satir'lar konur.
Column {
    id: g
    property string baslik
    property string altyazi
    default property alias icerik: kutu.data
    spacing: 6
    width: parent ? parent.width : 400
    Accessible.role: Accessible.Grouping
    Accessible.name: g.baslik
    Text { visible: g.baslik !== ""; text: g.baslik; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: Tema.yz(13); font.weight: Font.DemiBold; leftPadding: 4
           Accessible.role: Accessible.Heading; Accessible.name: text }
    Rectangle {
        width: parent.width
        height: kutu.height
        radius: 10
        color: Tema.yuzey
        border.color: Tema.cizgi
        Column { id: kutu; width: parent.width }
    }
    Text { visible: g.altyazi !== ""; text: g.altyazi; width: parent.width; wrapMode: Text.WordWrap; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: Tema.yz(11); leftPadding: 4 }
}
