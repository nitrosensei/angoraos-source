import QtQuick
import QtQuick.Window
import QtQuick.Controls.Basic as C
import Angora

// Albümler: Anılar (yalnız gerçek tarihlerden; varsa), Albümlerim (kullanıcı albümleri + Yeni Albüm), Ortam Türleri
// (otomatik albümler; boş olanlar görünmez), Diğer (Son Silinenler).
Flickable {
    id: s
    property var p: null
    contentHeight: sutun.height + 40
    boundsBehavior: Flickable.DragOverBounds
    flickDeceleration: 2600
    C.ScrollBar.vertical: C.ScrollBar { }
    readonly property real pay: width < 520 ? 14 : 22
    readonly property int sutunSayisi: Math.max(2, Math.floor((width - 2 * pay) / 190))
    readonly property real kartG: (width - 2 * pay - (sutunSayisi - 1) * 14) / sutunSayisi
    readonly property var kullanici: Fotograflar.albumler.filter(function (a) { return !a.otomatik })
    readonly property var otomatik: Fotograflar.albumler.filter(function (a) { return a.otomatik })

    component Bolum: Text { x: s.pay; topPadding: 22; bottomPadding: 10; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 22; font.weight: Font.Bold }

    Column {
        id: sutun
        width: s.width

        // ── Anılar ──
        Bolum { visible: Fotograflar.anilar.length > 0; text: "Anılar" }
        ListView {
            visible: Fotograflar.anilar.length > 0
            width: parent.width; height: Math.min(260, s.width * 0.42)
            orientation: ListView.Horizontal
            leftMargin: s.pay; rightMargin: s.pay; spacing: 14
            model: Fotograflar.anilar
            clip: false
            boundsBehavior: Flickable.StopAtBounds
            delegate: Rectangle {
                id: ak
                required property var modelData
                width: height * 0.78; height: ListView.view.height
                radius: 16; clip: true
                color: Tema.koyu ? "#2A2A2D" : "#E4E4E8"
                scale: am.pressed ? 0.97 : 1
                Behavior on scale { NumberAnimation { duration: 140 } }
                Image { anchors.fill: parent; source: ak.modelData.kapakKucuk; fillMode: Image.PreserveAspectCrop; asynchronous: true
                        sourceSize.width: 512; sourceSize.height: 512 }
                Image { anchors.fill: parent; source: ak.modelData.kapak; fillMode: Image.PreserveAspectCrop; asynchronous: true
                        sourceSize.width: Math.round(width * Screen.devicePixelRatio); sourceSize.height: Math.round(height * Screen.devicePixelRatio) }
                Rectangle { anchors.fill: parent
                    gradient: Gradient { GradientStop { position: 0.45; color: "#00000000" } GradientStop { position: 1; color: "#B0000000" } } }
                Column {
                    x: 16; width: parent.width - 32; anchors.bottom: parent.bottom; anchors.bottomMargin: 16; spacing: 2
                    Text { width: parent.width; wrapMode: Text.WordWrap; text: ak.modelData.ad; color: "white"; font.family: Tema.yazi; font.pixelSize: 20; font.weight: Font.Bold }
                    Text { text: ak.modelData.alt + "  ·  " + ak.modelData.sayi + " öğe"; color: "#E0FFFFFF"; font.family: Tema.yazi; font.pixelSize: 12 }
                }
                MouseArea { id: am; anchors.fill: parent; onClicked: s.p.secimAc(ak.modelData.kimlik) }
            }
        }

        // ── Albümlerim ──
        Item {
            width: parent.width; height: ab.height
            Bolum { id: ab; text: "Albümlerim" }
            Text { anchors.right: parent.right; anchors.rightMargin: s.pay; anchors.baseline: ab.baseline
                   text: "Yeni Albüm"; color: Tema.vurgu; font.family: Tema.yazi; font.pixelSize: 15
                   MouseArea { anchors.fill: parent; anchors.margins: -8; onClicked: s.p.yeniAlbum([]) } }
        }
        Flow {
            x: s.pay; width: parent.width - 2 * s.pay; spacing: 14
            Repeater {
                model: s.kullanici
                Column {
                    id: ka
                    required property var modelData
                    width: s.kartG; spacing: 4
                    Rectangle {
                        width: parent.width; height: width; radius: 12; clip: true
                        color: Tema.koyu ? "#2A2A2D" : "#E4E4E8"
                        scale: kam.pressed ? 0.97 : 1
                        Behavior on scale { NumberAnimation { duration: 140 } }
                        Simge { anchors.centerIn: parent; visible: !ka.modelData.kucuk; kod: 0xF02F9; boyut: 44; color: Tema.metin3 }
                        Image { anchors.fill: parent; source: ka.modelData.kucuk; fillMode: Image.PreserveAspectCrop; asynchronous: true
                                sourceSize.width: 512; sourceSize.height: 512 }
                        MouseArea {
                            id: kam; anchors.fill: parent; acceptedButtons: Qt.LeftButton | Qt.RightButton
                            onClicked: (m) => { if (m.button === Qt.RightButton) { var q = mapToItem(null, m.x, m.y); s.p.albumMenusu(ka.modelData, q.x, q.y) }
                                                else s.p.secimAc(ka.modelData.kimlik) }
                            onPressAndHold: (m) => { var q = mapToItem(null, m.x, m.y); s.p.albumMenusu(ka.modelData, q.x, q.y) }
                        }
                    }
                    Text { width: parent.width; elide: Text.ElideRight; text: ka.modelData.ad; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 14; font.weight: Font.DemiBold }
                    Text { text: ka.modelData.sayi; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 13 }
                }
            }
            // Yeni albüm kartı
            Column {
                width: s.kartG; spacing: 4
                Rectangle {
                    width: parent.width; height: width; radius: 12
                    color: "transparent"; border.color: Tema.cizgi; border.width: 2
                    Simge { anchors.centerIn: parent; kod: Tema.i.arti; boyut: 40; color: Tema.vurgu }
                    MouseArea { anchors.fill: parent; onClicked: s.p.yeniAlbum([]) }
                }
                Text { text: "Yeni Albüm"; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 14 }
            }
        }

        // ── Ortam türleri ve diğer ──
        Bolum { text: "Ortam Türleri" }
        component Satir_: Rectangle {
            id: st
            property int kod; property string yazi; property int sayi; property string kimlik
            x: s.pay; width: s.width - 2 * s.pay; height: 48
            color: sm.pressed ? Tema.uzerinde : "transparent"
            Simge { x: 4; anchors.verticalCenter: parent.verticalCenter; kod: st.kod; boyut: 22; color: Tema.vurgu }
            Text { x: 42; anchors.verticalCenter: parent.verticalCenter; text: st.yazi; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 16 }
            Text { anchors.right: ok.left; anchors.rightMargin: 6; anchors.verticalCenter: parent.verticalCenter; text: st.sayi; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 15 }
            Simge { id: ok; anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; kod: 0xF0142; boyut: 20; color: Tema.metin3 }
            Rectangle { x: 42; width: parent.width - 42; height: 1; anchors.bottom: parent.bottom; color: Tema.cizgi; opacity: 0.7 }
            MouseArea { id: sm; anchors.fill: parent; onClicked: s.p.secimAc(st.kimlik) }
        }
        Repeater {
            model: s.otomatik.filter(function (a) { return a.kimlik !== "favoriler" && a.kimlik !== "son" })
            Satir_ { required property var modelData; kod: modelData.simge; yazi: modelData.ad; sayi: modelData.sayi; kimlik: modelData.kimlik }
        }
        Bolum { text: "Diğer" }
        Satir_ { kod: Tema.i.cop; yazi: "Son Silinenler"; sayi: Fotograflar.silinenSayi; kimlik: "silinenler" }
    }
}
