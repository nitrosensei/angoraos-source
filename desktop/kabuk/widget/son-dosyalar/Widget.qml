import QtQuick
import Angora
import AngoraWidget

// Son Dosyalar (recently-used.xbel): görsellerde küçük resim, diğerlerinde dosya türü simgesi.
// Küçük: 2×2 kutucuk, orta: 4 kutucuk + ad, büyük: zamanlı liste. Dokununca dosya açılır.
WidgetKutu {
    id: w
    dolgu: kucuk ? 14 : 16
    yenileme: 20000
    readonly property var dosyalar: veri("sonDosyalar", { adet: 12 }).dosyalar || []
    readonly property bool yuklendi: veri("sonDosyalar", { adet: 12 }).dosyalar !== undefined

    WBaslik { id: ust; simge: 0xF12E2; yazi: "Son Dosyalar"; renk: "#0A84FF"; visible: !w.kucuk }

    component Kutucuk: Item {
        id: kt
        property var dosya
        property int boyut: 52
        width: boyut; height: boyut
        Rectangle {
            anchors.fill: parent; radius: 10
            color: w.dolgu2
            visible: !kt.dosya.resim || !kucukResim.hazir
        }
        Kucuk { id: kucukResim; anchors.fill: parent; radius: 10; yol: kt.dosya.resim ? kt.dosya.yol : ""; visible: kt.dosya.resim }
        Rozet {
            visible: !kt.dosya.resim || !kucukResim.hazir
            anchors.centerIn: parent
            boyut: Math.round(kt.boyut * 0.66)
            simge: kt.dosya.simge || "text-x-generic"
            ad: (kt.dosya.ad || "").split(".").pop() || kt.dosya.ad
            anahtar: kt.dosya.mime || kt.dosya.ad
        }
    }

    // Küçük / orta: kutucuk ızgarası
    Grid {
        visible: !w.buyuk && w.dosyalar.length > 0
        y: w.kucuk ? 0 : ust.height + 12
        columns: w.kucuk ? 2 : 4
        columnSpacing: w.kucuk ? 10 : (parent.width - 4 * 64) / 3
        rowSpacing: 10
        Repeater {
            model: w.dosyalar.slice(0, 4)
            delegate: Item {
                id: oge
                required property var modelData
                width: w.kucuk ? 60 : 64; height: sut.height
                Column {
                id: sut
                spacing: 4
                width: parent.width
                Kutucuk { anchors.horizontalCenter: parent.horizontalCenter; dosya: oge.modelData; boyut: w.kucuk ? 60 : 56
                          scale: fa.pressed ? 0.93 : 1; Behavior on scale { NumberAnimation { duration: 100 } } }
                WYazi { visible: !w.kucuk; width: parent.width; horizontalAlignment: Text.AlignHCenter; text: oge.modelData.ad
                        boyut: 11; elide: Text.ElideMiddle }
                WYazi { visible: !w.kucuk; width: parent.width; horizontalAlignment: Text.AlignHCenter; text: w.onceYazi(oge.modelData.zaman)
                        boyut: 10; tur: 2 }
                }
                MouseArea { id: fa; anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: w.ac(oge.modelData.yol) }
            }
        }
    }

    // Büyük: liste
    Column {
        visible: w.buyuk && w.dosyalar.length > 0
        y: ust.height + 10
        width: parent.width
        Repeater {
            model: w.dosyalar.slice(0, w.cokBuyuk ? 8 : 7)
            delegate: Item {
                id: sat
                required property var modelData
                required property int index
                width: parent.width; height: 40
                Rectangle { anchors.fill: parent; anchors.margins: -4; radius: 8; color: w.dolgu2; visible: sa.containsMouse }
                Kutucuk { anchors.verticalCenter: parent.verticalCenter; dosya: sat.modelData; boyut: 32 }
                WYazi { x: 44; y: 4; width: parent.width - x - 70; text: sat.modelData.ad; boyut: 13; elide: Text.ElideMiddle }
                WYazi { x: 44; anchors.bottom: parent.bottom; anchors.bottomMargin: 4; width: parent.width - x
                        text: { var y = sat.modelData.yol.split("/"); y.pop(); return y.slice(-2).join(" › ") }
                        tur: 2; boyut: 11; elide: Text.ElideLeft }
                WYazi { anchors.right: parent.right; y: 4; text: w.onceYazi(sat.modelData.zaman); tur: 2; boyut: 11 }
                Rectangle { visible: sat.index < 6; x: 44; anchors.bottom: parent.bottom; width: parent.width - 44; height: 1; color: w.ayrac; opacity: 0.6 }
                MouseArea { id: sa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: w.ac(sat.modelData.yol) }
            }
        }
    }

    // Boş
    Bos {
        visible: w.dosyalar.length === 0
        anchors.verticalCenterOffset: w.kucuk ? 0 : 10
        simge: 0xF12E2
        yazi: w.yuklendi ? "Son kullanılan dosya yok" : "Yükleniyor…"
        eylem: w.yuklendi ? "Dosyalar'ı Aç" : ""
        onTik: w.ac("angora-dosyalar")
    }
}
