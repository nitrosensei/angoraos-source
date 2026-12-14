import QtQuick
import QtQuick.Window
import org.kde.layershell as LS
import Angora

// Bluetooth eşleştirme kartı (iOS/macOS gibi): bir cihaz eşleşirken kod gerekince ekranın ortasında çıkar.
// Kaynak: Sistem.bt (bt_arka.py) — kabuktaki BlueZ eşleştirme ajanı. Masaüstü ve tablet kabuğunda ortaktır.
//   onay           : "Eşleştirme kodu 123 456 — telefonda da aynı mı?"           [İptal] [Eşleştir]
//   anahtar-goster : "Klavyede 123456 yazıp Enter'a basın" (yazılan rakamlar canlı) [İptal]
//   pin-goster     : "Cihazda bu PIN kodunu girin"                                  [İptal]
//   pin-iste / anahtar-iste : kod girişi                                            [İptal] [Eşleştir]
//   yetki          : dışarıdan gelen eşleşme isteği                                 [Reddet] [Eşleştir]
// Eşleşme tamamlanınca kart kısa bir onay işaretiyle kapanır.
Window {
    id: w
    readonly property var bt: Sistem.bt
    readonly property var istek: bt ? bt.istek : ({})
    readonly property string tur: istek.tur || ""
    readonly property bool giris: tur === "pin-iste" || tur === "anahtar-iste"
    readonly property bool gosterim: tur === "anahtar-goster" || tur === "pin-goster"
    readonly property bool tamam: istek.durum === "tamam"
    readonly property string kod: istek.kod || ""
    readonly property int yazilan: istek.yazilan || 0
    readonly property bool klavye: istek.tur === "anahtar-goster" && (istek.turAd === "Klavye")
    readonly property bool gecerli: tur === "anahtar-iste" ? /^[0-9]{6}$/.test(alan.text) : alan.text.length > 0
    // "Telefonda", "Tablette"… ve ünlü uyumuyla "da/de"
    readonly property string yerde: ({ "Telefon": "Telefonda", "Bilgisayar": "Bilgisayarda", "Tablet": "Tablette",
                                       "Saat": "Saatte", "Klavye": "Klavyede" })[istek.turAd || ""] || "Cihazda"
    readonly property string yerdeDe: yerde + (/(de|te)$/.test(yerde) ? " de" : " da")

    visible: tur !== ""
    screen: kabuk.ekran(kabuk.etkinEkranAd)
    color: "transparent"
    title: "Angora Bluetooth Eşleştirme"
    width: 400; height: kart.height + 40
    LS.Window.layer: LS.Window.LayerOverlay
    LS.Window.exclusionZone: -1
    LS.Window.keyboardInteractivity: giris ? LS.Window.KeyboardInteractivityExclusive : LS.Window.KeyboardInteractivityOnDemand
    LS.Window.scope: "angora-bt-esleme"
    function acildi() {
        Sistem.sesCal("uyari")
        if (typeof kabuk.titret === "function") kabuk.titret(12)
        alan.text = ""
        if (giris) alan.forceActiveFocus(); else kart.forceActiveFocus()
    }
    onVisibleChanged: if (visible) acildi()
    Component.onCompleted: if (visible) acildi()       // tablette ilk istekle birlikte kurulur
    onTurChanged: if (giris) { alan.text = ""; alan.forceActiveFocus() }

    function kabul() { if (!giris || gecerli) bt.yanitla(true, alan.text) }
    function red() { bt.yanitla(false, "") }

    Rectangle {
        id: kart
        anchors.centerIn: parent
        width: 360; height: icerik.implicitHeight + 40; radius: 18
        color: Tema.koyu ? "#F22C2C2E" : "#FAF7F7F9"
        border.width: 1; border.color: Tema.koyu ? "#40FFFFFF" : "#26000000"
        focus: true
        Keys.onEscapePressed: if (!w.tamam) w.red()
        Keys.onReturnPressed: if (!w.gosterim && !w.tamam) w.kabul()
        Keys.onEnterPressed: if (!w.gosterim && !w.tamam) w.kabul()
        scale: w.visible ? 1 : 0.9
        Behavior on scale { SpringAnimation { spring: 4; damping: 0.32; epsilon: 0.005 } }

        Column {
            id: icerik
            x: 20; y: 20; width: parent.width - 40; spacing: 14

            // Cihaz türü simgesi (eşleşince yeşil onay)
            Rectangle {
                anchors.horizontalCenter: parent.horizontalCenter
                width: 64; height: 64; radius: 32
                color: w.tamam ? Tema.yesil : Tema.vurgu
                Behavior on color { ColorAnimation { duration: Tema.sure(200) } }
                Simge { anchors.centerIn: parent; boyut: 34; color: "white"
                        kod: w.tamam ? 0xF012C : (w.istek.simge || Tema.i.bt) }
            }
            Text {
                width: parent.width; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.WordWrap
                color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 17; font.weight: Font.DemiBold
                text: {
                    var ad = "“" + (w.istek.ad || "Cihaz") + "”"
                    if (w.tamam) return ad + " eşleştirildi"
                    switch (w.tur) {
                    case "onay": return ad + " ile eşleştirilsin mi?"
                    case "yetki": return ad + " eşleşmek istiyor"
                    case "pin-iste": return ad + " için PIN kodu"
                    case "anahtar-iste": return ad + " için eşleştirme kodu"
                    default: return ad + " ile eşleştir"
                    }
                }
            }
            Text {
                visible: !w.tamam
                width: parent.width; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.WordWrap
                color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 13; lineHeight: 1.15
                text: {
                    switch (w.tur) {
                    case "onay": return w.yerdeDe + " aynı kod görünüyorsa Eşleştir'e dokunun."
                    case "yetki": return "İzin verirseniz bu cihaz bağlanabilir ve ses, dosya gibi hizmetleri kullanabilir."
                    case "anahtar-goster": return w.klavye ? "Klavyede bu kodu yazıp Enter'a basın."
                                                           : w.yerde + " bu kodu girip onaylayın."
                    case "pin-goster": return w.yerde + " bu PIN kodunu girin."
                    case "pin-iste": return "Cihazın ekranında ya da kutusunda yazan PIN kodunu girin. Çoğu cihazda 0000 ya da 1234'tür."
                    case "anahtar-iste": return "Cihazın ekranında görünen 6 haneli kodu girin."
                    default: return ""
                    }
                }
            }

            // Kod: rakam kutuları; klavyede yazılan rakamlar maviye döner
            Row {
                visible: w.kod !== "" && !w.tamam
                anchors.horizontalCenter: parent.horizontalCenter
                spacing: 6
                Repeater {
                    model: w.kod.length
                    Rectangle {
                        required property int index
                        readonly property bool yazildi: w.tur === "anahtar-goster" && index < w.yazilan
                        width: w.kod.length > 6 ? 30 : 40; height: 52; radius: 10
                        color: yazildi ? Tema.vurgu : (Tema.koyu ? "#1FFFFFFF" : "#0F000000")
                        border.width: w.tur === "anahtar-goster" && index === w.yazilan ? 2 : 0
                        border.color: Tema.vurgu
                        Behavior on color { ColorAnimation { duration: Tema.sure(140) } }
                        Text { anchors.centerIn: parent; text: w.kod.charAt(index)
                               color: parent.yazildi ? "white" : Tema.metin
                               font.family: Tema.yazi; font.pixelSize: 26; font.weight: Font.DemiBold }
                    }
                }
            }
            // Bütün rakamlar yazılınca: Enter
            Row {
                visible: w.tur === "anahtar-goster" && !w.tamam && w.klavye
                anchors.horizontalCenter: parent.horizontalCenter
                spacing: 6
                opacity: w.yazilan >= w.kod.length ? 1 : 0.55
                Simge { kod: 0xF0311; boyut: 16; color: w.yazilan >= w.kod.length ? Tema.vurgu : Tema.metin2
                        anchors.verticalCenter: parent.verticalCenter }
                Text { text: w.yazilan >= w.kod.length ? "Şimdi Enter'a basın" : w.yazilan + " / " + w.kod.length + " rakam yazıldı"
                       color: w.yazilan >= w.kod.length ? Tema.vurgu : Tema.metin2
                       font.family: Tema.yazi; font.pixelSize: 13; font.weight: Font.Medium }
                SequentialAnimation on opacity {
                    running: w.visible && w.yazilan >= w.kod.length; loops: Animation.Infinite
                    NumberAnimation { to: 0.45; duration: 600 } NumberAnimation { to: 1; duration: 600 }
                }
            }

            Alan {
                id: alan
                visible: w.giris && !w.tamam
                width: parent.width; height: 44
                horizontalAlignment: TextInput.AlignHCenter
                font.pixelSize: 20
                placeholderText: w.tur === "anahtar-iste" ? "6 haneli kod" : "PIN"
                maximumLength: w.tur === "anahtar-iste" ? 6 : 16
                inputMethodHints: Qt.ImhDigitsOnly | Qt.ImhNoPredictiveText
                validator: RegularExpressionValidator { regularExpression: w.tur === "anahtar-iste" ? /[0-9]{0,6}/ : /[0-9A-Za-z]{0,16}/ }
                onAccepted: w.kabul()
            }

            // Düğmeler
            Row {
                visible: !w.tamam
                width: parent.width; spacing: 10
                Dugme {
                    width: w.gosterim ? parent.width : (parent.width - 10) / 2; height: 40
                    yazi: w.tur === "yetki" ? "Reddet" : "İptal"
                    onTiklandi: w.red()
                }
                Dugme {
                    visible: !w.gosterim
                    width: (parent.width - 10) / 2; height: 40
                    birincil: true; etkin: !w.giris || w.gecerli
                    yazi: "Eşleştir"
                    onTiklandi: w.kabul()
                }
            }
        }
    }
}
