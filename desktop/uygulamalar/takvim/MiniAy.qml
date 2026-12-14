import QtQuick
import Angora

// Küçük ay takvimi (kenar çubuğu ve tarih seçici). Haftalar pazartesi başlar; bugün kırmızı daire,
// seçili gün vurgu rengiyle. Ay oklarla değişir; seçince secildi(date) yayınlanır.
Column {
    id: m
    property date secili: new Date()
    property date gosterilen: new Date(secili.getFullYear(), secili.getMonth(), 1)
    property bool kompakt: false
    signal secildi(date gun)
    onSeciliChanged: if (secili.getMonth() !== gosterilen.getMonth() || secili.getFullYear() !== gosterilen.getFullYear())
                         gosterilen = new Date(secili.getFullYear(), secili.getMonth(), 1)
    readonly property var aylar: ["Ocak", "Şubat", "Mart", "Nisan", "Mayıs", "Haziran", "Temmuz", "Ağustos", "Eylül", "Ekim", "Kasım", "Aralık"]
    readonly property date bas: { var g = new Date(gosterilen.getFullYear(), gosterilen.getMonth(), 1); return new Date(g.getFullYear(), g.getMonth(), 1 - ((g.getDay() + 6) % 7)) }
    readonly property real hucre: Math.floor(width / 7)
    spacing: 2

    Item {
        width: parent.width; height: 26
        Text { x: 4; anchors.verticalCenter: parent.verticalCenter; text: m.aylar[m.gosterilen.getMonth()] + " " + m.gosterilen.getFullYear()
               color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 12; font.weight: Font.DemiBold }
        Row { anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
            SimgeDugme { width: 22; height: 22; boyut: 16; kod: 0xF0141; onTiklandi: m.gosterilen = new Date(m.gosterilen.getFullYear(), m.gosterilen.getMonth() - 1, 1) }
            SimgeDugme { width: 22; height: 22; boyut: 14; kod: 0xF00F6   // calendar-today: bugüne dön
                         onTiklandi: { var b = new Date(); m.gosterilen = new Date(b.getFullYear(), b.getMonth(), 1); m.secildi(b) } }
            SimgeDugme { width: 22; height: 22; boyut: 16; kod: 0xF0142; onTiklandi: m.gosterilen = new Date(m.gosterilen.getFullYear(), m.gosterilen.getMonth() + 1, 1) } }
    }
    Row {
        Repeater {
            model: ["P", "S", "Ç", "P", "C", "C", "P"]
            Text { required property var modelData; width: m.hucre; horizontalAlignment: Text.AlignHCenter; text: modelData
                   color: Tema.metin3; font.family: Tema.yazi; font.pixelSize: 10; font.weight: Font.DemiBold }
        }
    }
    Grid {
        columns: 7
        Repeater {
            model: 42
            Item {
                id: g
                required property int index
                readonly property date gun: new Date(m.bas.getFullYear(), m.bas.getMonth(), m.bas.getDate() + index)
                readonly property bool buAy: gun.getMonth() === m.gosterilen.getMonth()
                readonly property bool bugun: { var b = new Date(); return gun.getFullYear() === b.getFullYear() && gun.getMonth() === b.getMonth() && gun.getDate() === b.getDate() }
                readonly property bool sec: gun.getFullYear() === m.secili.getFullYear() && gun.getMonth() === m.secili.getMonth() && gun.getDate() === m.secili.getDate()
                width: m.hucre; height: m.kompakt ? 22 : 24
                Rectangle { anchors.centerIn: parent; width: 22; height: 22; radius: 11
                            color: g.bugun ? Tema.kirmizi : g.sec ? Tema.saydam(Tema.vurgu, 0.28) : gm.containsMouse ? Tema.uzerinde : "transparent" }
                Text { anchors.centerIn: parent; text: g.gun.getDate(); font.family: Tema.yazi; font.pixelSize: 11
                       font.weight: g.bugun || g.sec ? Font.Bold : Font.Normal
                       color: g.bugun ? "white" : g.buAy ? Tema.metin : Tema.metin3 }
                MouseArea { id: gm; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: m.secildi(g.gun) }
            }
        }
    }
}
