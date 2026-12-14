import QtQuick
import Angora
import AngoraWidget

// Uygulama Kısayolları: seçilen uygulamaların gerçek simgeleri (yüklenemezse baş harfli renkli kare).
// Küçük: 2×2, orta: 4×2 (adlarıyla). Uygulamalar "Widget'ı Düzenle"den seçilir.
WidgetKutu {
    id: w
    dolgu: kucuk ? 14 : 16
    readonly property var liste: (ayar.uygulamalar || []).map(function (id) { var u = Sistem.uygulama(id); return u && u.id ? u : null })
                                                          .filter(function (u) { return u !== null })
    readonly property int sutun: kucuk ? 2 : 4
    readonly property int adet: kucuk ? 4 : 8
    readonly property bool adlar: !kucuk && ayar.adlar !== false
    readonly property real hucreG: (width - 2 * dolgu) / sutun
    readonly property real hucreY: (height - 2 * dolgu) / 2
    readonly property int simgeBoyut: kucuk ? 54 : (adlar ? 44 : 52)

    Grid {
        visible: w.liste.length > 0
        columns: w.sutun
        Repeater {
            model: w.liste.slice(0, w.adet)
            delegate: Item {
                id: h
                required property var modelData
                width: w.hucreG; height: w.hucreY
                Column {
                    anchors.centerIn: parent
                    spacing: 4
                    Rozet {
                        anchors.horizontalCenter: parent.horizontalCenter
                        boyut: w.simgeBoyut
                        simge: h.modelData.simge || ""; ad: h.modelData.ad || ""; anahtar: h.modelData.id
                        scale: fa.pressed ? 0.9 : 1
                        Behavior on scale { NumberAnimation { duration: 100 } }
                    }
                    WYazi { visible: w.adlar; width: w.hucreG - 4; horizontalAlignment: Text.AlignHCenter
                            text: h.modelData.ad; boyut: 11 }
                }
                MouseArea { id: fa; anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: w.ac(h.modelData.id) }
            }
        }
    }

    // Henüz uygulama seçilmedi
    Column {
        visible: w.liste.length === 0
        anchors.centerIn: parent
        width: parent.width
        spacing: 8
        Rectangle {
            anchors.horizontalCenter: parent.horizontalCenter
            width: 44; height: 44; radius: 11
            color: "#5E5CE6"
            WSimge { anchors.centerIn: parent; kod: 0xF003B; boyut: 26; color: "white" }
        }
        WYazi { visible: !w.kucuk; width: parent.width; horizontalAlignment: Text.AlignHCenter; text: "Sık kullandığınız uygulamaları buraya ekleyin"
                tur: 2; boyut: 12 }
        Rectangle {
            anchors.horizontalCenter: parent.horizontalCenter
            width: ey.implicitWidth + 24; height: 28; radius: 14
            color: Qt.rgba(0.37, 0.36, 0.90, ea.containsMouse ? 0.32 : 0.22)
            WYazi { id: ey; anchors.centerIn: parent; text: "Uygulama Ekle"; boyut: 12; kalinlik: Font.DemiBold; color: w.koyu ? "#A5A4FF" : "#5E5CE6" }
            MouseArea { id: ea; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: w.duzenle() }
        }
    }
}
