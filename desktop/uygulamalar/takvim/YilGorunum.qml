import QtQuick
import QtQuick.Controls.Basic as C
import Angora

// Yıl görünümü: 12 küçük ay; etkinliği olan günlerin altında nokta (yoğunluğa göre koyulaşır).
// Bir güne tıklayınca Gün görünümü, ay adına tıklayınca Ay görünümü açılır.
Flickable {
    id: yg
    readonly property int yil: uyg.odak.getFullYear()
    readonly property var yogunluk: { Takvim.surum; return Takvim.yilYogunlugu(yil) }
    readonly property int sutunSayi: width > 1000 ? 4 : 3
    readonly property real ayG: (width - 40 - (sutunSayi - 1) * 24) / sutunSayi
    contentWidth: width; contentHeight: izgara.height + 30
    clip: true; boundsBehavior: Flickable.StopAtBounds
    C.ScrollBar.vertical: C.ScrollBar {}

    Grid {
        id: izgara
        x: 20; y: 6
        columns: yg.sutunSayi; columnSpacing: 24; rowSpacing: 18
        Repeater {
            model: 12
            Column {
                id: ay
                required property int index
                readonly property date ilk: new Date(yg.yil, index, 1)
                readonly property date bas: new Date(yg.yil, index, 1 - ((ilk.getDay() + 6) % 7))
                width: yg.ayG; spacing: 4
                Text { text: uyg.aylar[ay.index]; color: (new Date(uyg.simdi)).getMonth() === ay.index && (new Date(uyg.simdi)).getFullYear() === yg.yil ? Tema.kirmizi : Tema.metin
                       font.family: Tema.yazi; font.pixelSize: 16; font.weight: Font.Bold
                       MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: { uyg.odak = ay.ilk; uyg.gorunum = 2 } } }
                Row {
                    Repeater { model: ["P", "S", "Ç", "P", "C", "C", "P"]
                        Text { required property var modelData; width: yg.ayG / 7; horizontalAlignment: Text.AlignHCenter; text: modelData
                               color: Tema.metin3; font.family: Tema.yazi; font.pixelSize: 10 } }
                }
                Grid {
                    columns: 7
                    Repeater {
                        model: 42
                        Item {
                            id: g
                            required property int index
                            readonly property date gun: new Date(ay.bas.getFullYear(), ay.bas.getMonth(), ay.bas.getDate() + index)
                            readonly property bool icinde: gun.getMonth() === ay.index
                            readonly property int sayi: icinde ? (yg.yogunluk[uyg.iki(gun.getMonth() + 1) + "-" + uyg.iki(gun.getDate())] || 0) : 0
                            width: yg.ayG / 7; height: 24
                            Rectangle { anchors.horizontalCenter: parent.horizontalCenter; y: 1; width: 20; height: 20; radius: 10
                                        color: g.icinde && uyg.bugunMu(g.gun) ? Tema.kirmizi : gm.containsMouse && g.icinde ? Tema.uzerinde : "transparent" }
                            Text { anchors.horizontalCenter: parent.horizontalCenter; y: 3; visible: g.icinde; text: g.gun.getDate()
                                   color: uyg.bugunMu(g.gun) ? "white" : (g.index % 7 >= 5 ? Tema.metin2 : Tema.metin)
                                   font.family: Tema.yazi; font.pixelSize: 11; font.weight: uyg.bugunMu(g.gun) ? Font.Bold : Font.Normal }
                            Rectangle { visible: g.sayi > 0; anchors.horizontalCenter: parent.horizontalCenter; y: 20; width: 4; height: 4; radius: 2
                                        color: Tema.vurgu; opacity: Math.min(1, 0.45 + g.sayi * 0.18) }
                            MouseArea { id: gm; anchors.fill: parent; enabled: g.icinde; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                        onClicked: uyg.gunuAc(g.gun) }
                        }
                    }
                }
            }
        }
    }
}
