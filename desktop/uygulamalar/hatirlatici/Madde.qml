import QtQuick
import QtQuick.Controls.Basic as C
import Angora

// Tek anımsatıcı satırı: yuvarlak onay, başlık (yerinde düzenlenir), not, tarih (gecikmişse kırmızı),
// öncelik ünlemleri, bayrak; üzerine gelince bilgi (ⓘ) düğmesi.
Item {
    id: s
    required property var modelData
    required property int index
    readonly property var m: modelData
    readonly property bool bekliyor: !!uyg.bekleyen[m.kimlik]
    readonly property bool dolu: m.tamam || bekliyor
    readonly property bool sec: uyg.secili === m.kimlik
    height: Math.max(44, ic.height + 16)

    Rectangle { anchors.fill: parent; anchors.leftMargin: 12; anchors.rightMargin: 12; radius: 8
                color: s.sec ? Tema.secimSoluk : "transparent" }
    MouseArea { anchors.fill: parent; hoverEnabled: true; id: ust
                onClicked: uyg.secili = s.m.kimlik
                onDoubleClicked: uyg.ayrintiAc(s.m) }

    // Onay dairesi
    Rectangle {
        id: daire
        x: 26; y: 12; width: 20; height: 20; radius: 10
        color: "transparent"; border.width: 1.5; border.color: s.dolu ? s.m.renk : Tema.metin3
        Rectangle { anchors.centerIn: parent; width: s.dolu ? 12 : 0; height: width; radius: width / 2; color: s.m.renk
                    Behavior on width { NumberAnimation { duration: 160; easing.type: Easing.OutBack } } }
        MouseArea { anchors.fill: parent; anchors.margins: -6; cursorShape: Qt.PointingHandCursor; enabled: !s.m.saltOkunur
                    onClicked: uyg.tamamla(s.m) }
    }

    Column {
        id: ic
        x: 58; y: 8; width: parent.width - x - 80; spacing: 2
        Row {
            width: parent.width; spacing: 4
            Text { visible: s.m.oncelik > 0; text: "!".repeat(s.m.oncelik); color: s.m.renk; font.family: Tema.yazi; font.pixelSize: 14; font.weight: Font.Bold
                   anchors.verticalCenter: parent.verticalCenter }
            C.TextField {
                id: baslikAlan
                width: parent.width - (s.m.oncelik > 0 ? 24 : 0)
                text: s.m.baslik; readOnly: s.m.saltOkunur
                color: s.dolu ? Tema.metin3 : Tema.metin; font.family: Tema.yazi; font.pixelSize: 14
                background: Item {}
                        leftPadding: 0; topPadding: 2; bottomPadding: 2
                onEditingFinished: if (text.trim() !== s.m.baslik && text.trim() !== "") Hatirlatici.guncelle(s.m.kimlik, { baslik: text })
                onActiveFocusChanged: if (activeFocus) uyg.secili = s.m.kimlik
                Keys.onReturnPressed: focus = false
            }
        }
        Text { visible: s.m.not !== ""; width: parent.width; text: s.m.not; elide: Text.ElideRight; maximumLineCount: 2; wrapMode: Text.WordWrap
               color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 12 }
        Row {
            visible: s.m.tarih > 0 || (uyg.akilliMi && uyg.liste !== "bugun") || !!uyg.arama || s.m.tekrar !== ""
            spacing: 6
            Text { visible: s.m.tarih > 0; text: uyg.tarihYazi(s.m); color: s.m.gecikmis ? Tema.kirmizi : Tema.metin2; font.family: Tema.yazi; font.pixelSize: 12 }
            Simge { visible: s.m.tekrar !== ""; kod: 0xF0456; boyut: 12; color: Tema.metin2; anchors.verticalCenter: parent.verticalCenter }
            Text { visible: uyg.akilliMi || !!uyg.arama; text: (s.m.tarih > 0 ? "· " : "") + s.m.listeAd; color: Tema.metin3; font.family: Tema.yazi; font.pixelSize: 12 }
        }
    }

    Row {
        anchors.right: parent.right; anchors.rightMargin: 26; y: 12; spacing: 8
        SimgeDugme { width: 22; height: 22; boyut: 17; kod: 0xF02FD; visible: ust.containsMouse || s.sec; onTiklandi: uyg.ayrintiAc(s.m) }
        Simge { visible: s.m.bayrak; kod: 0xF023B; boyut: 16; color: Tema.turuncu; anchors.verticalCenter: parent.verticalCenter }
    }
    Rectangle { anchors.bottom: parent.bottom; x: 58; width: parent.width - 84; height: 1; color: Tema.cizgi; opacity: 0.7 }
}
