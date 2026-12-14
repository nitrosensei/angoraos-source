import QtQuick
import Angora

// iPadOS biçiminde rakam kodu tuş takımı: başlık, nokta göstergesi, 3×4 yuvarlak tuşlar. Kod tamamlanınca
// girildi(kod) yayınlanır. yanlis() noktaları iki yana sallar ve cihazı titretir. Fiziksel klavyeden rakam,
// geri silme ve Esc de çalışır.
Item {
    id: t
    property string baslik: "Kodu Girin"
    property string altBaslik: ""
    property int uzunluk: 4
    property bool kilitli: false               // bekleme süresince tuşlar kapalı
    property string kod: ""
    signal girildi(string kod)
    signal vazgec
    width: 300; height: kol.height
    focus: true

    function temizle() { kod = "" }
    function yanlis() { sallaAnim.restart(); Mobil.titret(60); kod = "" }
    function bas(r) {
        if (kilitli || kod.length >= uzunluk) return
        kod += r
        Mobil.titret(6)
        if (kod.length === uzunluk) tamam.restart()
    }
    function sil() { if (kod.length) kod = kod.slice(0, -1) }
    Timer { id: tamam; interval: 120; onTriggered: t.girildi(t.kod) }

    Keys.onPressed: (e) => {
        if (e.key >= Qt.Key_0 && e.key <= Qt.Key_9) { bas(String(e.key - Qt.Key_0)); e.accepted = true }
        else if (e.key === Qt.Key_Backspace) { sil(); e.accepted = true }
        else if (e.key === Qt.Key_Escape) { vazgec(); e.accepted = true }
    }

    Column {
        id: kol
        width: parent.width
        spacing: 0
        Text { width: parent.width; horizontalAlignment: Text.AlignHCenter; text: t.baslik; color: "white"
               font.family: Tema.yazi; font.pixelSize: 20; font.weight: Font.Medium }
        Item { width: 1; height: 6 }
        Text { width: parent.width; height: 18; horizontalAlignment: Text.AlignHCenter; text: t.altBaslik; color: "#D9FFFFFF"
               font.family: Tema.yazi; font.pixelSize: 13 }
        Item { width: 1; height: 18 }
        // Noktalar
        Item {
            id: noktaKutu
            width: parent.width; height: 16
            property real salla: 0
            Row {
                x: (parent.width - width) / 2 + noktaKutu.salla
                spacing: 22
                Repeater {
                    model: t.uzunluk
                    Rectangle {
                        required property int index
                        width: 14; height: 14; radius: 7
                        color: index < t.kod.length ? "white" : "transparent"
                        border.width: 1.5; border.color: "white"
                        Behavior on color { ColorAnimation { duration: 90 } }
                    }
                }
            }
            SequentialAnimation {
                id: sallaAnim
                NumberAnimation { target: noktaKutu; property: "salla"; to: 22; duration: 55 }
                NumberAnimation { target: noktaKutu; property: "salla"; to: -18; duration: 75 }
                NumberAnimation { target: noktaKutu; property: "salla"; to: 12; duration: 65 }
                NumberAnimation { target: noktaKutu; property: "salla"; to: -6; duration: 55 }
                NumberAnimation { target: noktaKutu; property: "salla"; to: 0; duration: 50 }
            }
        }
        Item { width: 1; height: 34 }
        Grid {
            anchors.horizontalCenter: parent.horizontalCenter
            columns: 3; columnSpacing: 26; rowSpacing: 16
            opacity: t.kilitli ? 0.4 : 1
            Repeater {
                model: [["1", ""], ["2", "ABC"], ["3", "DEF"], ["4", "GHI"], ["5", "JKL"], ["6", "MNO"],
                        ["7", "PQRS"], ["8", "TUV"], ["9", "WXYZ"], ["", ""], ["0", ""], ["sil", ""]]
                Item {
                    required property var modelData
                    width: 78; height: 78
                    readonly property bool rakam: modelData[0] !== "" && modelData[0] !== "sil"
                    Rectangle {
                        visible: parent.rakam
                        anchors.fill: parent; radius: 39
                        color: tm.pressed ? "#99FFFFFF" : "#33FFFFFF"
                        Behavior on color { ColorAnimation { duration: tm.pressed ? 0 : 260 } }
                        Column {
                            anchors.centerIn: parent
                            Text { anchors.horizontalCenter: parent.horizontalCenter; text: modelData[0]; color: "white"
                                   font.family: Tema.yazi; font.pixelSize: 34; font.weight: Font.Normal }
                            Text { anchors.horizontalCenter: parent.horizontalCenter; visible: text !== ""; text: modelData[1]
                                   color: "white"; font.family: Tema.yazi; font.pixelSize: 9; font.weight: Font.DemiBold; font.letterSpacing: 2 }
                        }
                    }
                    Text {
                        visible: modelData[0] === "sil"
                        anchors.centerIn: parent
                        text: t.kod.length ? "Sil" : "Vazgeç"; color: "white"; font.family: Tema.yazi; font.pixelSize: 17
                    }
                    MouseArea {
                        id: tm
                        anchors.fill: parent
                        enabled: modelData[0] !== ""
                        onClicked: {
                            if (modelData[0] === "sil") { if (t.kod.length) t.sil(); else t.vazgec() }
                            else t.bas(modelData[0])
                        }
                    }
                }
            }
        }
    }
}
