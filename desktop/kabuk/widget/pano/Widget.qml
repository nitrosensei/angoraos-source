import QtQuick
import Angora
import AngoraWidget

// Pano Geçmişi: son kopyalanan metinler (wl-paste ile toplanır; parola yöneticisi içeriği kaydedilmez).
// Dokununca metin yeniden panoya kopyalanır. Küçük: son öğe; orta/büyük: liste ve Temizle.
WidgetKutu {
    id: w
    dolgu: kucuk ? 14 : 16
    yenileme: 2000
    vurgu: "#30B0C7"
    readonly property var v: veri("pano", {})
    readonly property bool yuklendi: v.liste !== undefined
    readonly property var liste: v.liste || []
    property string kopyalanan: ""
    Timer { id: sil; interval: 1200; onTriggered: w.kopyalanan = "" }
    function kopyala(m) {
        if (onizleme) return
        Sistem.panoyaYaz(m)
        kopyalanan = m
        sil.restart()
    }
    // Satır sonlarını ve fazla boşluğu sadeleştir (önizleme)
    function tek(m) { return String(m).replace(/\s+/g, " ").trim() }

    WBaslik {
        id: ust
        simge: 0xF0A38; yazi: "Pano"; renk: "#30B0C7"
        sag: w.kucuk && w.liste.length ? w.onceYazi(w.liste[0].zaman) : ""
    }
    // Temizle
    Rectangle {
        visible: !w.kucuk && w.liste.length > 0
        anchors.right: parent.right; anchors.verticalCenter: ust.verticalCenter
        width: ty.implicitWidth + 16; height: 22; radius: 11
        color: ta.containsMouse ? Qt.darker(w.dolgu2, 1.4) : w.dolgu2
        WYazi { id: ty; anchors.centerIn: parent; text: "Temizle"; boyut: 11; kalinlik: Font.Medium; tur: 2 }
        MouseArea { id: ta; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                    onClicked: if (!w.onizleme) Sistem.widget.panoTemizle() }
    }

    // Küçük: son kopyalanan, birkaç satır
    Item {
        visible: w.kucuk && w.liste.length > 0
        y: ust.height + 8; width: parent.width; height: parent.height - y
        Rectangle { anchors.fill: parent; radius: 10; color: w.dolgu2 }
        WYazi {
            x: 10; y: 8; width: parent.width - 20; height: parent.height - 16
            text: w.liste.length ? w.liste[0].metin : ""
            boyut: 12; wrapMode: Text.Wrap; maximumLineCount: 5; lineHeight: 1.05
        }
        Isaret { visible: w.liste.length > 0 && w.kopyalanan === w.liste[0].metin }
        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: w.kopyala(w.liste[0].metin) }
    }

    // Orta / büyük: liste
    Column {
        visible: !w.kucuk && w.liste.length > 0
        y: ust.height + 8
        width: parent.width
        spacing: 4
        Repeater {
            model: w.liste.slice(0, w.orta ? 3 : 8)
            delegate: Rectangle {
                id: sat
                required property var modelData
                width: parent.width; height: w.orta ? 30 : 32; radius: 8
                color: sa.containsMouse ? Qt.darker(w.dolgu2, 1.4) : w.dolgu2
                WYazi { x: 10; anchors.verticalCenter: parent.verticalCenter; width: parent.width - x - 64
                        text: w.tek(sat.modelData.metin); boyut: 12 }
                WYazi { anchors.right: parent.right; anchors.rightMargin: 10; anchors.verticalCenter: parent.verticalCenter
                        visible: w.kopyalanan !== sat.modelData.metin
                        text: w.onceYazi(sat.modelData.zaman); tur: 2; boyut: 11 }
                Row {
                    visible: w.kopyalanan === sat.modelData.metin
                    anchors.right: parent.right; anchors.rightMargin: 10; anchors.verticalCenter: parent.verticalCenter
                    spacing: 3
                    WSimge { kod: 0xF012C; boyut: 13; color: "#30D158" }
                    WYazi { text: "Kopyalandı"; boyut: 11; color: "#30D158"; kalinlik: Font.Medium }
                }
                MouseArea { id: sa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                            onClicked: w.kopyala(sat.modelData.metin) }
            }
        }
    }

    component Isaret: Rectangle {
        anchors.fill: parent; radius: 10
        color: Qt.rgba(0.19, 0.82, 0.35, 0.92)
        Column {
            anchors.centerIn: parent; spacing: 2
            WSimge { anchors.horizontalCenter: parent.horizontalCenter; kod: 0xF012C; boyut: 22; color: "white" }
            WYazi { text: "Kopyalandı"; boyut: 12; kalinlik: Font.DemiBold; color: "white" }
        }
    }

    Bos {
        visible: w.liste.length === 0
        anchors.verticalCenterOffset: 8
        simge: 0xF0A38
        yazi: !w.yuklendi ? "Yükleniyor…" : w.v.var === false ? "Pano geçmişi için wl-clipboard paketi gerekli"
                                                              : "Kopyaladığınız metinler burada görünür"
    }
}
