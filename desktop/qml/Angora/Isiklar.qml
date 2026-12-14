import QtQuick
// Kırmızı / sarı / yeşil pencere düğmeleri
Row {
    id: r
    property bool aktif: true
    signal kapat
    signal kucult
    signal buyut
    spacing: 8
    Repeater {
        model: [["#FF5F57", "#E0443E", 0xF0156], ["#FEBC2E", "#DEA123", 0xF0374], ["#28C840", "#1AAB29", 0xF0415]]
        Rectangle {
            required property var modelData
            required property int index
            width: 12; height: 12; radius: 6
            color: r.aktif || hov.hovered ? modelData[0] : (Tema.koyu ? "#4A4A4D" : "#CDCDD0")
            border.color: r.aktif || hov.hovered ? modelData[1] : "transparent"
            // × − + çizgilerle (simge yazı tipine bağlı değil: her platformda görünür)
            Item {
                anchors.centerIn: parent; width: 6; height: 6; visible: hov.hovered
                Rectangle { anchors.centerIn: parent; width: 7; height: 1.4; radius: 0.7; color: "#90000000"; rotation: index === 0 ? 45 : 0 }
                Rectangle { anchors.centerIn: parent; width: 1.4; height: 7; radius: 0.7; color: "#90000000"; visible: index !== 1; rotation: index === 0 ? 45 : 0 }
            }
            MouseArea { anchors.fill: parent; onClicked: index === 0 ? r.kapat() : index === 1 ? r.kucult() : r.buyut() }
        }
    }
    HoverHandler { id: hov }
}
