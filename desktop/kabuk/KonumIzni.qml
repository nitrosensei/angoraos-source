import QtQuick
import QtQuick.Window
import org.kde.layershell as LS
import Angora

// Konum izni penceresi (macOS gibi): bir uygulama konumunuzu ilk istediğinde ekranın ortasında sorulur.
// Kaynak: Konum (konum_arka.py) — GeoClue izin ajanı. Karar Ayarlar → Gizlilik ve Güvenlik → Konum Servisleri'nde
// görünür ve oradan değiştirilir. Yanıtlanmazsa GeoClue ~25 sn sonra isteği reddeder; pencere seçim yapılana dek kalır.
Window {
    id: w
    readonly property var istek: typeof Konum !== "undefined" ? Konum.istek : ({})
    visible: !!istek.kimlik
    screen: kabuk.ekran(kabuk.etkinEkranAd)
    color: "transparent"
    title: "Angora Konum İzni"
    width: 380; height: kart.height + 40
    LS.Window.layer: LS.Window.LayerOverlay
    LS.Window.exclusionZone: -1
    LS.Window.keyboardInteractivity: LS.Window.KeyboardInteractivityOnDemand
    LS.Window.scope: "angora-konum-izni"
    onVisibleChanged: if (visible) { Sistem.sesCal("uyari"); kart.forceActiveFocus() }

    Rectangle {
        id: kart
        anchors.centerIn: parent
        width: 340; height: icerik.implicitHeight + 36; radius: 14
        color: Tema.koyu ? "#2C2C2E" : "#F7F7F9"
        border.width: 1; border.color: Tema.koyu ? "#40FFFFFF" : "#26000000"
        focus: true
        Keys.onEscapePressed: Konum.yanitla("red")
        Column {
            id: icerik
            x: 18; y: 18; width: parent.width - 36; spacing: 12
            Item {
                anchors.horizontalCenter: parent.horizontalCenter; width: 64; height: 64
                UygSimge { anchors.centerIn: parent; visible: !!w.istek.simge; ad: w.istek.simge || ""; boyut: 56 }
                Rectangle { anchors.right: parent.right; anchors.bottom: parent.bottom; width: 26; height: 26; radius: 13; color: Tema.vurgu
                            Simge { anchors.centerIn: parent; kod: 0xF0390; boyut: 16; color: "white" } }
            }
            Text {
                width: parent.width; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.WordWrap
                text: "“" + (w.istek.ad || "") + "” konumunuzu kullanmak istiyor"
                color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 15; font.weight: Font.DemiBold
            }
            Text {
                width: parent.width; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.WordWrap
                text: "İzin verirseniz bu uygulama bulunduğunuz yeri öğrenebilir. Kararınızı Sistem Ayarları → Gizlilik ve Güvenlik → "
                      + "Konum Servisleri'nden istediğiniz an değiştirebilirsiniz."
                color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 12
            }
            Column {
                width: parent.width; spacing: 8
                Dugme { width: parent.width; yazi: "Bir Kez İzin Ver"; onTiklandi: Konum.yanitla("birKez") }
                Dugme { width: parent.width; yazi: "Her Zaman İzin Ver"; onTiklandi: Konum.yanitla("izin") }
                Dugme { width: parent.width; yazi: "İzin Verme"; onTiklandi: Konum.yanitla("red") }
            }
        }
    }
}
