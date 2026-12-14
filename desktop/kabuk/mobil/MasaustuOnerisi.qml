import QtQuick
import QtQuick.Window
import org.kde.layershell as LS
import Angora

// Klavye ya da fare takılınca (Bluetooth dahil) üstten inen öneri kartı: "Masaüstü Moduna geçilsin mi?"
// (Samsung DeX gibi). Geçişte uygulamalar kapanmaz; menü çubuğundaki "Tablet" düğmesi geri döndürür.
Window {
    id: w
    color: "transparent"
    title: "Angora Masaüstü Modu Önerisi"
    width: Math.min(kabuk.ekranEn - 32, 460); height: kabuk.ustYukseklik + 8 + 132
    visible: kart.y > -kart.height
    LS.Window.layer: LS.Window.LayerOverlay
    LS.Window.anchors: LS.Window.AnchorTop
    LS.Window.exclusionZone: -1
    LS.Window.keyboardInteractivity: LS.Window.KeyboardInteractivityNone
    LS.Window.scope: "angora-masaustu-onerisi"

    property string tur: "klavye"
    property bool acik: false
    function goster(t) { tur = t; acik = true; sure.restart(); kabuk.titret(10) }
    Timer { id: sure; interval: 15000; onTriggered: w.acik = false }

    Item {
        id: kart
        x: 0; width: parent.width; height: 132
        y: w.acik ? kabuk.ustYukseklik + 8 : -height - 4
        Behavior on y { SpringAnimation { spring: 3.2; damping: 0.34; epsilon: 0.25 } }
        Rectangle {
            anchors.fill: parent; radius: 22
            color: Tema.koyu ? "#F21C1C1E" : "#F7F7F7FA"
            border.width: 1; border.color: Tema.koyu ? "#26FFFFFF" : "#1A000000"
        }
        Row {
            x: 16; y: 16; spacing: 12
            Rectangle {
                width: 44; height: 44; radius: 12; color: Tema.vurgu
                Simge { anchors.centerIn: parent; boyut: 26; color: "white"; kod: w.tur === "fare" ? 0xF037D : 0xF030C }
            }
            Column {
                width: kart.width - 16 - 44 - 12 - 16; spacing: 2
                Text { width: parent.width; elide: Text.ElideRight
                       text: w.tur === "fare" ? "Fare bağlandı" : "Klavye bağlandı"
                       color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 15; font.weight: Font.DemiBold }
                Text { width: parent.width; wrapMode: Text.WordWrap; maximumLineCount: 2; elide: Text.ElideRight
                       text: "Masaüstü Moduna geçilsin mi? Menü çubuğu, Dock ve taşınabilir pencereler gelir; açık uygulamalar kapanmaz."
                       color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 13 }
            }
        }
        Row {
            anchors.right: parent.right; anchors.rightMargin: 14; anchors.bottom: parent.bottom; anchors.bottomMargin: 12
            spacing: 10
            Dugme { metin: "Şimdi Değil"; birincil: false; onTik: w.acik = false }
            Dugme { metin: "Masaüstü Modu"; birincil: true; onTik: { w.acik = false; kabuk.masaustuModunaGec() } }
        }
        // Yukarı itince kapanır
        MouseArea {
            anchors.fill: parent; z: -1
            property real basY: 0
            onPressed: (m) => { basY = m.y; sure.stop() }
            onReleased: (m) => { if (basY - m.y > 24) w.acik = false; else sure.restart() }
        }
    }

    component Dugme: Rectangle {
        id: d
        property string metin
        property bool birincil
        signal tik
        width: yz.implicitWidth + 28; height: 36; radius: 18
        color: birincil ? Tema.vurgu : (Tema.koyu ? "#33FFFFFF" : "#14000000")
        scale: ma.pressed ? 0.95 : 1
        Behavior on scale { SpringAnimation { spring: 5; damping: 0.4 } }
        Text { id: yz; anchors.centerIn: parent; text: d.metin; color: d.birincil ? "white" : Tema.metin
               font.family: Tema.yazi; font.pixelSize: 14; font.weight: Font.DemiBold }
        MouseArea { id: ma; anchors.fill: parent; onClicked: d.tik() }
    }
}
