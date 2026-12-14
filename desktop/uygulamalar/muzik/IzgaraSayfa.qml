import QtQuick
import QtQuick.Controls.Basic as C
import Angora

// Albüm ızgarası (Son Eklenenler, Albümler, tür albümleri). model: ListeModeli ya da dizi.
Item {
    id: s
    property var ana
    property var model
    property string baslik: ""
    property string altBaslik: ""
    property string tur: "album"                // album | tur
    readonly property int bosluk: 28
    readonly property int aralik: 22
    readonly property int kolon: Math.max(2, Math.floor((width - bosluk * 2 + aralik) / (176 + aralik)))
    readonly property real hucre: (width - bosluk * 2 + aralik) / kolon

    GridView {
        id: g
        anchors.fill: parent
        anchors.leftMargin: s.bosluk - s.aralik / 2; anchors.rightMargin: s.bosluk - s.aralik / 2
        cellWidth: s.hucre; cellHeight: s.hucre - s.aralik + (s.tur === "tur" ? 22 : 64)
        model: s.model
        clip: true
        reuseItems: true
        cacheBuffer: 800
        boundsBehavior: Flickable.StopAtBounds
        C.ScrollBar.vertical: C.ScrollBar { policy: g.contentHeight > g.height ? C.ScrollBar.AsNeeded : C.ScrollBar.AlwaysOff }
        header: Item {
            width: g.width; height: 92
            Column {
                x: s.aralik / 2; anchors.bottom: parent.bottom; anchors.bottomMargin: 18; spacing: 2
                Text { text: s.baslik; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 28; font.weight: Font.Bold }
                Text { visible: s.altBaslik !== ""; text: s.altBaslik; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 13 }
            }
        }
        footer: Item { width: 1; height: 28 }
        delegate: Item {
            id: h
            // ListeModeli "veri" rolünü, dizi modeli modelData'yı verir
            readonly property var v: model.veri !== undefined ? model.veri : (model.modelData || ({}))
            width: g.cellWidth; height: g.cellHeight
            AlbumKarti {
                visible: s.tur === "album"
                x: s.aralik / 2; width: parent.width - s.aralik
                ana: s.ana
                kaynak: h.v.kapakB || ""
                baslik: h.v.ad || ""
                altyazi: h.v.sanatci || ""
                onAcildi: s.ana.albumAc(h.v.anahtar)
                onCalindi: { var l = Muzik.albumSarkilari(h.v.anahtar).map(function (x) { return x.id }); Muzik.cal(l, 0) }
                onMenu: (x, y) => s.ana.albumMenusu(h.v.anahtar, x, y)
            }
            // Tür kartı: mozaik kapak üstünde ad
            Item {
                visible: s.tur === "tur"
                x: s.aralik / 2; width: parent.width - s.aralik; height: width
                Kapak { id: tk; anchors.fill: parent; yaricap: 10; golge: true; kaynaklar: h.v.kapaklar || []; simge: 0xF0832 }
                Rectangle {
                    anchors.fill: parent; radius: 10
                    gradient: Gradient {
                        GradientStop { position: 0.45; color: "transparent" }
                        GradientStop { position: 1; color: "#B0000000" }
                    }
                }
                Column {
                    anchors.left: parent.left; anchors.leftMargin: 14; anchors.bottom: parent.bottom; anchors.bottomMargin: 12
                    Text { text: h.v.ad || ""; color: "white"; font.family: Tema.yazi; font.pixelSize: 18; font.weight: Font.Bold }
                    Text { text: (h.v.sayi || 0) + " şarkı"; color: "#D9FFFFFF"; font.family: Tema.yazi; font.pixelSize: 12 }
                }
                scale: tma.pressed ? 0.97 : 1
                Behavior on scale { NumberAnimation { duration: 120 } }
                MouseArea { id: tma; anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: s.ana.turAc(h.v.ad) }
            }
        }
    }
}
