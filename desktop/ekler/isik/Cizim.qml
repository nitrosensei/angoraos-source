import QtQuick
import Angora

// Anakart çizimi: ışıklı yerler kendi renginde parlar, tıklanan bölge seçilir. Yerleşim temsilîdir.
Item {
    id: c
    property string secili: "*"
    property var bolgeler: []            // [{ad, deger}]
    property var renkOf: function (b, faz) { return "white" }
    property real faz: 0
    signal secildi(string bolge)
    readonly property real o: Math.min(width / 400, height / 330)
    // x, y, en, boy: 400 × 330 ızgarada
    readonly property var yerler: ({
        RAM: [270, 40, 74, 122], ONBOARD: [262, 222, 84, 68], JPIPE1: [58, 30, 32, 96], JPIPE2: [262, 188, 84, 26], JPIPE3: [92, 212, 150, 18],
        JCORSAIR: [58, 172, 40, 14], JAF: [58, 194, 26, 14],
        JRGB1: [58, 294, 40, 14], JRAINBOW1: [106, 294, 40, 14], JRAINBOW2: [154, 294, 40, 14], JRAINBOW3: [202, 294, 40, 14], JRGB2: [150, 18, 40, 12],
        JARGB1: [106, 294, 40, 14], JARGB2: [154, 294, 40, 14], JARGB3: [202, 294, 40, 14] })

    Item {
        width: 400; height: 330; scale: c.o; anchors.centerIn: parent
        Rectangle { x: 46; y: 8; width: 308; height: 314; radius: 10; color: "#17181C"; border.color: "#33353C"; border.width: 1.5 }
        Repeater { model: 5; Rectangle { required property int index; x: 60; y: 22 + index * 30; width: 12; height: 22; radius: 2; color: "#2B2D33"; visible: index > 3 } }
        // İşlemci yuvası
        Rectangle { x: 140; y: 58; width: 84; height: 84; radius: 6; color: "#24262C"; border.color: "#3D4048"
            Rectangle { anchors.centerIn: parent; width: 54; height: 54; radius: 4; color: "#33363E"; border.color: "#4A4E58" } }
        Rectangle { x: 106; y: 48; width: 22; height: 104; radius: 4; color: "#23252A" }
        Rectangle { x: 140; y: 34; width: 84; height: 15; radius: 4; color: "#23252A" }
        // RAM yuvaları
        Repeater { model: 4; Rectangle { required property int index; x: 276 + index * 17; y: 44; width: 9; height: 114; radius: 2; color: "#2B2D33" } }
        // PCIe yuvaları ve M.2
        Repeater { model: [186, 240, 266]
                   Rectangle { required property int modelData; required property int index; x: 106; y: modelData; width: index === 1 ? 60 : 138; height: 11; radius: 2; color: index === 0 ? "#3A3D45" : "#2B2D33" } }
        Rectangle { x: 100; y: 212; width: 142; height: 18; radius: 4; color: "#202227" }
        // Yonga seti soğutucusu
        Rectangle { x: 266; y: 226; width: 76; height: 60; radius: 6; color: "#23252A"; border.color: "#3D4048" }
        Text { x: 266; y: 226; width: 76; height: 60; text: "MSI"; color: "#5A5E69"; font.family: Tema.yazi; font.pixelSize: 17; font.weight: Font.Bold
               horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter; Accessible.ignored: true }

        Repeater {
            model: c.bolgeler
            Item {
                id: b
                required property var modelData
                required property int index
                readonly property var yer: c.yerler[modelData.deger] || [0, 0, 0, 0]
                readonly property bool secili: c.secili === modelData.deger || c.secili === "*"
                readonly property color renk: c.renkOf(modelData.deger, (c.faz + index * 0.13) % 1)
                x: yer[0]; y: yer[1]; width: yer[2]; height: yer[3]; visible: yer[2] > 0
                activeFocusOnTab: true
                Accessible.role: Accessible.Button
                Accessible.name: modelData.ad
                Accessible.onPressAction: c.secildi(modelData.deger)
                Keys.onSpacePressed: c.secildi(modelData.deger)
                // Parıltı: iç içe saydam katmanlar (gölgelendirici gerektirmez)
                Repeater { model: 5; Rectangle { required property int index; anchors.fill: parent; anchors.margins: -3 * (index + 1); radius: 6 + 3 * index
                                                 color: Qt.alpha(b.renk, b.renk.a * 0.09) } }
                // RAM: her modülün üstünde ışık şeridi; öbürleri tek parça
                Repeater { model: b.modelData.deger === "RAM" ? 4 : 0
                           Rectangle { required property int index; x: 6 + index * 17; y: 4; width: 9; height: b.height - 8; radius: 2; color: b.renk } }
                Rectangle { visible: b.modelData.deger !== "RAM" && b.modelData.deger !== "ONBOARD"; anchors.fill: parent; radius: 3; color: b.renk }
                Rectangle { visible: b.modelData.deger === "ONBOARD"; anchors.fill: parent; anchors.margins: 1; radius: 8; color: "transparent"; border.color: b.renk; border.width: 4 }
                Rectangle { anchors.fill: parent; anchors.margins: -5; radius: 8; color: "transparent"
                            border.width: b.secili ? 1.5 : fa.containsMouse ? 1 : 0; border.color: b.secili ? "#D8FFFFFF" : "#70FFFFFF" }
                OdakHalkasi { radius: 9 }
                MouseArea { id: fa; anchors.fill: parent; anchors.margins: -5; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: c.secildi(b.modelData.deger) }
            }
        }
    }
}
