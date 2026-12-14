import QtQuick
import QtQuick.Window
import org.kde.layershell as LS
import Angora

// Ekran klavyesinin sağ üst köşesinde küçük "klavyeyi gizle" tutamağı (iPad'deki gizle tuşu gibi): dokununca ya da
// aşağı kaydırınca klavye iner. Fiziksel klavye bağlıyken ve ekran klavyesi kapalıyken aynı yerde "ekran klavyesini
// aç" tutamağı durur (iPad'in donanım klavyesi çubuğu gibi).
// Dışlama alanı 0: phoc tutamağı diğer yüzeylerin ayırdığı alanın (ekran klavyesi, ev çubuğu) hemen üstüne koyar.
Window {
    id: w
    readonly property var k: Mobil.klavye
    readonly property bool gizle: k !== null && k.acik
    readonly property bool ac: k !== null && !k.acik && k.fiziksel && kabuk.uygulamada && !kabuk.degistirici && kabuk.cekmece === ""
    visible: !kabuk.kilitli && (gizle || ac)
    color: "transparent"
    width: 62; height: 44
    title: "Angora Klavye Tutamağı"
    LS.Window.layer: LS.Window.LayerOverlay
    LS.Window.anchors: LS.Window.AnchorBottom | LS.Window.AnchorRight
    LS.Window.margins.right: 10
    LS.Window.margins.bottom: 0
    LS.Window.exclusionZone: 0
    LS.Window.keyboardInteractivity: LS.Window.KeyboardInteractivityNone
    LS.Window.scope: "angora-klavye-tutamagi"

    Rectangle {
        id: hap
        anchors.horizontalCenter: parent.horizontalCenter
        y: 6 + Math.max(0, Math.min(14, fa.surukle))
        width: 52; height: 32; radius: 16
        color: Tema.koyu ? "#E62C2C2E" : "#F2FFFFFF"
        border.color: Tema.koyu ? "#33FFFFFF" : "#22000000"
        scale: fa.pressed ? 0.92 : 1
        opacity: fa.surukle > 10 ? 0.6 : 1
        Behavior on scale { NumberAnimation { duration: 90 } }
        Row {
            anchors.centerIn: parent
            spacing: 1
            Simge { kod: Tema.i.klavye; boyut: 17; color: Tema.metin; anchors.verticalCenter: parent.verticalCenter }
            Simge { kod: w.gizle ? Tema.i.asagi : 0xF0143; boyut: 15; color: Tema.metin2; anchors.verticalCenter: parent.verticalCenter }
        }
    }
    MouseArea {
        id: fa
        anchors.fill: parent
        property real basY: 0
        property real surukle: 0
        onPressed: (m) => { basY = m.y; surukle = 0 }
        onPositionChanged: (m) => surukle = m.y - basY
        onReleased: {
            if (w.gizle || surukle > 12) { w.k.goster(false); kabuk.titret(6) }
            else if (w.ac) { w.k.goster(true); kabuk.titret(6) }
            surukle = 0
        }
        onCanceled: surukle = 0
    }
}
