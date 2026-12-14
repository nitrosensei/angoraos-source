import QtQuick
import Angora

// Seçim katmanının üstündeki araç çubuğu (Windows 11 Ekran Alıntısı gibi):
// [Dikdörtgen | Pencere | Tam ekran | Serbest]  [Fotoğraf | Video]  [Gecikme]  [×]
Item {
    id: c
    width: zemin.width
    height: zemin.height + ipucuKutu.height + 8

    readonly property color yazi: Tema.metin
    readonly property color yazi2: Tema.metin2
    property string ipucu: ""
    property bool menuAcik: false

    component AracDugme: Rectangle {
        id: d
        property int kod
        property string ad: ""
        property string aciklama: ""
        property bool secili: false
        property bool etkin: true
        signal tik
        width: ad ? icerik.implicitWidth + 22 : 38
        height: 36; radius: 9
        opacity: etkin ? 1 : 0.35
        color: secili ? (Tema.koyu ? "#3DFFFFFF" : "#FFFFFFFF")
                      : (ma.containsMouse && etkin ? (Tema.koyu ? "#1FFFFFFF" : "#14000000") : "transparent")
        border.width: secili && !Tema.koyu ? 1 : 0
        border.color: "#1A000000"
        Behavior on color { ColorAnimation { duration: 90 } }
        Row {
            id: icerik
            anchors.centerIn: parent
            spacing: 6
            Simge { kod: d.kod; boyut: 19; color: d.secili ? (Tema.koyu ? "white" : Tema.vurgu) : c.yazi; anchors.verticalCenter: parent.verticalCenter }
            Text {
                visible: d.ad !== ""
                text: d.ad
                anchors.verticalCenter: parent.verticalCenter
                color: d.secili ? (Tema.koyu ? "white" : Tema.vurgu) : c.yazi
                font.family: Tema.yazi; font.pixelSize: 13; font.weight: d.secili ? Font.DemiBold : Font.Medium
            }
        }
        MouseArea {
            id: ma
            anchors.fill: parent
            hoverEnabled: true
            enabled: d.etkin
            onContainsMouseChanged: c.ipucu = containsMouse ? d.aciklama : (c.ipucu === d.aciklama ? "" : c.ipucu)
            onClicked: d.tik()
        }
    }
    component Ayrac: Rectangle { width: 1; height: 22; color: Tema.koyu ? "#2EFFFFFF" : "#1F000000"; anchors.verticalCenter: parent.verticalCenter }
    component Kanal: Rectangle {
        default property alias ogeler: kRow.data
        width: kRow.implicitWidth + 6; height: 42; radius: 12
        color: Tema.koyu ? "#14FFFFFF" : "#0D000000"
        anchors.verticalCenter: parent.verticalCenter
        Row { id: kRow; anchors.centerIn: parent; spacing: 2 }
    }

    Rectangle {
        id: zemin
        width: satir.implicitWidth + 16
        height: 54
        radius: 16
        color: Tema.koyu ? "#F2232326" : "#F7F9F9FB"
        border.width: 1
        border.color: Tema.koyu ? "#30FFFFFF" : "#1F000000"
        // Gölge
        Rectangle {
            z: -1; anchors.fill: parent; anchors.margins: -1; anchors.topMargin: 2; anchors.bottomMargin: -5
            radius: parent.radius + 2; color: "#38000000"
        }
        MouseArea { anchors.fill: parent; hoverEnabled: true }     // altındaki seçim alanına geçmesin

        Row {
            id: satir
            anchors.centerIn: parent
            spacing: 8
            Kanal {
                AracDugme { kod: 0xF0A6D; aciklama: "Dikdörtgen alan"; secili: ek.sekil === "dikdortgen"; onTik: ek.sekilSec("dikdortgen") }
                AracDugme { kod: 0xF0614; aciklama: "Pencere"; secili: ek.sekil === "pencere"; onTik: ek.sekilSec("pencere") }
                AracDugme { kod: 0xF0293; aciklama: "Tam ekran"; secili: ek.sekil === "tam"; onTik: ek.sekilSec("tam") }
                AracDugme { kod: 0xF0F03; aciklama: ek.kip === "video" ? "Serbest biçim (yalnız fotoğraf)" : "Serbest biçim"
                            etkin: ek.kip === "foto"; secili: ek.sekil === "serbest"; onTik: ek.sekilSec("serbest") }
            }
            Kanal {
                AracDugme { kod: 0xF0D5D; ad: "Fotoğraf"; aciklama: "Ekran görüntüsü"; secili: ek.kip === "foto"; onTik: ek.kipSec("foto") }
                AracDugme { kod: 0xF0BDC; ad: "Video"; aciklama: "Ekran kaydı"; secili: ek.kip === "video"; onTik: ek.kipSec("video") }
            }
            AracDugme {
                visible: ek.kip === "foto"
                anchors.verticalCenter: parent.verticalCenter
                kod: 0xF051B; ad: "Gecikme"; aciklama: "Zamanlayıcı: 3, 5 ya da 10 saniye sonra"
                secili: c.menuAcik
                onTik: c.menuAcik = !c.menuAcik
            }
            Ayrac { }
            AracDugme { anchors.verticalCenter: parent.verticalCenter; kod: 0xF0156; aciklama: "Kapat (Esc)"; onTik: ek.kapat() }
        }
    }

    // İpucu / yönerge
    Rectangle {
        id: ipucuKutu
        anchors.horizontalCenter: zemin.horizontalCenter
        y: zemin.height + 8
        visible: !c.menuAcik
        width: ipucuYazi.implicitWidth + 20; height: 26; radius: 13
        color: "#C0000000"
        Text {
            id: ipucuYazi
            anchors.centerIn: parent
            color: "white"; font.family: Tema.yazi; font.pixelSize: 12
            text: c.ipucu !== "" ? c.ipucu
                : ek.kip === "video" ? (ek.videoSecildi ? "Alanı sürükleyerek ayarlayın · Enter ile kaydı başlatın"
                                                         : ek.sekil === "dikdortgen" ? "Kaydedilecek alanı sürükleyerek seçin"
                                                         : ek.sekil === "pencere" ? "Kaydedilecek pencereye tıklayın" : "Kaydedilecek ekrana tıklayın")
                : ek.sekil === "dikdortgen" ? "Alan seçmek için sürükleyin · Enter: tüm ekran · Esc: vazgeç"
                : ek.sekil === "pencere" ? "Bir pencereye tıklayın"
                : ek.sekil === "tam" ? "Ekrana tıklayın" : "Serbestçe çizerek bir alan seçin"
        }
    }

    // Gecikme menüsü
    Rectangle {
        id: menu
        visible: c.menuAcik
        x: zemin.width - width - 54; y: zemin.height + 6
        width: 190; height: menuSutun.height + 12; radius: 12
        color: Tema.koyu ? "#F2232326" : "#FBFFFFFF"
        border.width: 1; border.color: Tema.koyu ? "#30FFFFFF" : "#1F000000"
        Column {
            id: menuSutun
            x: 6; y: 6; width: parent.width - 12
            Repeater {
                model: [[3, "3 saniye"], [5, "5 saniye"], [10, "10 saniye"]]
                Rectangle {
                    required property var modelData
                    width: menuSutun.width; height: 34; radius: 7
                    color: mm.containsMouse ? Tema.vurgu : "transparent"
                    Row {
                        x: 10; anchors.verticalCenter: parent.verticalCenter; spacing: 10
                        Simge { kod: 0xF051B; boyut: 16; color: mm.containsMouse ? "white" : c.yazi2; anchors.verticalCenter: parent.verticalCenter }
                        Text { text: modelData[1]; color: mm.containsMouse ? "white" : c.yazi; font.family: Tema.yazi; font.pixelSize: 13
                               anchors.verticalCenter: parent.verticalCenter }
                    }
                    MouseArea { id: mm; anchors.fill: parent; hoverEnabled: true
                                onClicked: { c.menuAcik = false; ek.gecikmeli(modelData[0]) } }
                }
            }
        }
    }
    Connections { target: ek; function onAcikChanged() { c.menuAcik = false; c.ipucu = "" } }
}
