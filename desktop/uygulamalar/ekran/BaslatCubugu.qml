import QtQuick
import Angora

// Video kipinde alan seçilince altında beliren çubuk: [● Başlat] [Mikrofon] [Sistem sesi] [×]
Rectangle {
    id: b
    property Item alan
    property real pencereEn: 0
    property real pencereBoy: 0
    readonly property bool mik: Ekran.ayar.mik === true
    readonly property bool sistem: Ekran.ayar.sistem !== false

    width: satir.implicitWidth + 14; height: 50; radius: 15
    color: Tema.koyu ? "#F2232326" : "#F7F9F9FB"
    border.width: 1; border.color: Tema.koyu ? "#30FFFFFF" : "#1F000000"
    x: alan ? Math.max(8, Math.min(alan.x + (alan.width - width) / 2, pencereEn - width - 8)) : 0
    // Alanın altında; yer yoksa üstünde; o da yoksa içinde altta
    y: !alan ? 0 : alan.y + alan.height + 40 + height < pencereBoy ? alan.y + alan.height + 40
       : alan.y - height - 14 > 70 ? alan.y - height - 14 : alan.y + alan.height - height - 20

    component Gecis: Rectangle {
        id: g
        property int acikKod
        property int kapaliKod
        property bool acik
        property string aciklama
        property bool noktali: true
        signal tik
        width: 38; height: 36; radius: 9
        color: ga.containsMouse ? (Tema.koyu ? "#1FFFFFFF" : "#14000000") : "transparent"
        anchors.verticalCenter: parent.verticalCenter
        Simge { anchors.centerIn: parent; kod: g.acik ? g.acikKod : g.kapaliKod; boyut: 19
                color: g.acik ? Tema.metin : Tema.metin3 }
        Rectangle {   // açıkken küçük yeşil nokta (kapalı simge zaten çizgili)
            visible: g.acik && g.noktali; width: 6; height: 6; radius: 3; color: Tema.yesil
            anchors.right: parent.right; anchors.top: parent.top; anchors.margins: 6
        }
        MouseArea { id: ga; anchors.fill: parent; hoverEnabled: true; onClicked: g.tik() }
        Rectangle {
            visible: ga.containsMouse
            y: -height - 8; anchors.horizontalCenter: parent.horizontalCenter
            width: ipY.implicitWidth + 16; height: 24; radius: 6; color: "#D8000000"
            Text { id: ipY; anchors.centerIn: parent; text: g.aciklama; color: "white"; font.family: Tema.yazi; font.pixelSize: 11 }
        }
    }

    MouseArea { anchors.fill: parent; hoverEnabled: true }

    Row {
        id: satir
        anchors.centerIn: parent
        spacing: 4
        Rectangle {
            width: baslaRow.implicitWidth + 26; height: 36; radius: 10
            color: ba.pressed ? "#D93A30" : (ba.containsMouse ? "#FF5A50" : Tema.kirmizi)
            anchors.verticalCenter: parent.verticalCenter
            Row {
                id: baslaRow
                anchors.centerIn: parent; spacing: 7
                Rectangle { width: 12; height: 12; radius: 6; color: "white"; anchors.verticalCenter: parent.verticalCenter }
                Text { text: "Kaydı Başlat"; color: "white"; font.family: Tema.yazi; font.pixelSize: 13; font.weight: Font.DemiBold
                       anchors.verticalCenter: parent.verticalCenter }
            }
            MouseArea { id: ba; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: ek.kayitBaslat() }
        }
        Item { width: 4; height: 1 }
        Gecis {
            visible: Sistem.durum.mikrofonVar === true      // mikrofon yoksa düğme yok
            acikKod: 0xF036C; kapaliKod: 0xF036D; acik: b.mik
            aciklama: b.mik ? "Mikrofon açık" : "Mikrofon kapalı"
            onTik: Ekran.ayarla("mik", !b.mik)
        }
        Gecis {
            acikKod: 0xF057E; kapaliKod: 0xF0581; acik: b.sistem
            aciklama: b.sistem ? "Sistem sesi kaydedilecek" : "Sistem sesi kapalı"
            onTik: Ekran.ayarla("sistem", !b.sistem)
        }
        Rectangle { width: 1; height: 22; color: Tema.koyu ? "#2EFFFFFF" : "#1F000000"; anchors.verticalCenter: parent.verticalCenter }
        Gecis { acikKod: 0xF0156; kapaliKod: 0xF0156; acik: true; noktali: false; aciklama: "Vazgeç"; onTik: ek.sifirla() }
    }
}
