import QtQuick
import QtQuick.Window
import org.kde.layershell as LS
import Angora

// Kayıt sırasında: alanın çevresinde kırmızı çerçeve, 3‑2‑1 geri sayım ve küçük denetim çubuğu
// (● süre | Duraklat | Mikrofon | Sistem sesi | Durdur | Sil). Pencere saydam; yalnız çubuk tıklanır (giriş maskesi).
Window {
    id: w
    readonly property var alan: ek.kayitAlani
    readonly property var ekran: alan ? ek.ekranBul(alan.x + alan.en / 2, alan.y + alan.boy / 2) : null
    readonly property real ox: ekran ? ekran.virtualX : 0
    readonly property real oy: ekran ? ekran.virtualY : 0
    readonly property string durum: Ekran.kayitDurum
    readonly property var bilgi: Ekran.kayitBilgi
    readonly property bool kayitta: durum === "kayit" || durum === "duraklatildi"
    readonly property bool tamEkran: alan && ekran && alan.en >= ekran.width - 2 && alan.boy >= ekran.height - 2
    property real sure: 0

    screen: ekran || Qt.application.screens[0]
    x: ox; y: oy
    width: ekran ? ekran.width : 800
    height: ekran ? ekran.height : 600
    visible: durum !== "" && !!alan
    color: "transparent"
    flags: Qt.FramelessWindowHint
    title: "Ekran Kaydı"
    LS.Window.layer: LS.Window.LayerOverlay
    LS.Window.anchors: LS.Window.AnchorTop | LS.Window.AnchorBottom | LS.Window.AnchorLeft | LS.Window.AnchorRight
    LS.Window.exclusionZone: -1
    LS.Window.keyboardInteractivity: LS.Window.KeyboardInteractivityOnDemand   // Durdur'a tıklayınca pano için odak
    LS.Window.scope: "angora-ekran-kayit"

    function maskele() { if (visible) Sistem.maske(w, cubuk.x, cubuk.y, cubuk.width, cubuk.height) }
    onVisibleChanged: Qt.callLater(maskele)

    Timer { interval: 250; repeat: true; running: w.kayitta; onTriggered: w.sure = Ekran.kayitSuresi() }
    onDurumChanged: if (durum === "" || durum === "hazirlaniyor") sure = 0
    function sureYazi(s) {
        var t = Math.floor(s), sa = Math.floor(t / 3600), dk = Math.floor(t / 60) % 60, sn = t % 60
        return (sa > 0 ? sa + ":" + (dk < 10 ? "0" : "") : "") + dk + ":" + (sn < 10 ? "0" : "") + sn
    }

    // Alan çerçevesi (alanın dışında; videoya girmez)
    Rectangle {
        visible: !!w.alan && !w.tamEkran
        x: w.alan ? w.alan.x - w.ox - 3 : 0; y: w.alan ? w.alan.y - w.oy - 3 : 0
        width: w.alan ? w.alan.en + 6 : 0; height: w.alan ? w.alan.boy + 6 : 0
        radius: 3
        color: "transparent"
        border.width: 2
        border.color: w.durum === "duraklatildi" ? Tema.turuncu : Tema.kirmizi
        opacity: w.kayitta ? 0.95 : 0.6
    }

    // 3‑2‑1
    Rectangle {
        id: sayac
        visible: ek.kayitGeriSayim > 0
        width: 132; height: 132; radius: 66
        x: w.alan ? w.alan.x - w.ox + (w.alan.en - width) / 2 : 0
        y: w.alan ? w.alan.y - w.oy + (w.alan.boy - height) / 2 : 0
        color: "#B0000000"
        border.width: 2; border.color: "#40FFFFFF"
        Text {
            anchors.centerIn: parent
            text: ek.kayitGeriSayim
            color: "white"; font.family: Tema.yazi; font.pixelSize: 64; font.weight: Font.Bold
        }
        scale: 1
        SequentialAnimation on scale {
            running: sayac.visible; loops: Animation.Infinite
            NumberAnimation { from: 1.12; to: 0.94; duration: 900; easing.type: Easing.OutCubic }
            PauseAnimation { duration: 100 }
        }
    }

    component Dugme: Rectangle {
        id: d
        property int kod
        property string aciklama
        property color renk: Tema.metin
        property bool etkin: true
        signal tik
        width: 36; height: 34; radius: 9
        opacity: etkin ? 1 : 0.35
        anchors.verticalCenter: parent.verticalCenter
        color: da.containsMouse && etkin ? (Tema.koyu ? "#1FFFFFFF" : "#14000000") : "transparent"
        Simge { anchors.centerIn: parent; kod: d.kod; boyut: 19; color: d.renk }
        MouseArea { id: da; anchors.fill: parent; hoverEnabled: true; enabled: d.etkin; onClicked: d.tik() }
        Rectangle {
            visible: da.containsMouse
            y: cubuk.y > 60 ? -height - 8 : parent.height + 8
            anchors.horizontalCenter: parent.horizontalCenter
            width: dy.implicitWidth + 16; height: 24; radius: 6; color: "#D8000000"
            Text { id: dy; anchors.centerIn: parent; text: d.aciklama; color: "white"; font.family: Tema.yazi; font.pixelSize: 11 }
        }
    }

    Rectangle {
        id: cubuk
        width: satir.implicitWidth + 16; height: 48; radius: 14
        color: Tema.koyu ? "#F2232326" : "#F7F9F9FB"
        border.width: 1; border.color: Tema.koyu ? "#30FFFFFF" : "#1F000000"
        readonly property real ax: w.alan ? w.alan.x - w.ox : 0
        readonly property real ay: w.alan ? w.alan.y - w.oy : 0
        x: w.alan ? Math.max(8, Math.min(ax + (w.alan.en - width) / 2, w.width - width - 8)) : 0
        y: !w.alan ? 0 : ay + w.alan.boy + 14 + height < w.height ? ay + w.alan.boy + 14
           : ay - height - 14 > 34 ? ay - height - 14 : ay + w.alan.boy - height - 24
        onXChanged: w.maskele()
        onYChanged: w.maskele()
        onWidthChanged: w.maskele()

        Row {
            id: satir
            anchors.centerIn: parent
            spacing: 2

            // Hazırlanıyor / izin
            Row {
                visible: !w.kayitta && w.durum !== "bitiyor"
                spacing: 10
                anchors.verticalCenter: parent.verticalCenter
                leftPadding: 8; rightPadding: 6
                Simge {
                    kod: 0xF0EC2; boyut: 18; color: Tema.kirmizi; anchors.verticalCenter: parent.verticalCenter
                    SequentialAnimation on opacity { running: w.visible && !w.kayitta; loops: Animation.Infinite
                        NumberAnimation { to: 0.35; duration: 600 } NumberAnimation { to: 1; duration: 600 } }
                }
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: w.durum === "izin" ? "Kaydedilecek ekranları seçip paylaşın…"
                        : ek.kayitGeriSayim > 0 ? "Kayıt " + ek.kayitGeriSayim + " sn sonra başlıyor"
                        : "Kayıt hazırlanıyor…"
                    color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 13; font.weight: Font.Medium
                }
            }
            Text {
                visible: w.durum === "bitiyor"
                leftPadding: 10; rightPadding: 10
                anchors.verticalCenter: parent.verticalCenter
                text: "Kaydediliyor…"
                color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 13; font.weight: Font.Medium
            }

            // Kayıtta: ● 0:12
            Row {
                visible: w.kayitta
                spacing: 8
                leftPadding: 8; rightPadding: 6
                anchors.verticalCenter: parent.verticalCenter
                Simge {
                    visible: w.durum === "duraklatildi"
                    kod: 0xF03E4; boyut: 16; color: Tema.turuncu
                    anchors.verticalCenter: parent.verticalCenter
                }
                Rectangle {
                    visible: w.durum === "kayit"
                    width: 12; height: 12; radius: 6
                    anchors.verticalCenter: parent.verticalCenter
                    color: Tema.kirmizi
                    SequentialAnimation on opacity {
                        running: w.durum === "kayit"; loops: Animation.Infinite
                        NumberAnimation { to: 0.3; duration: 700; easing.type: Easing.InOutSine }
                        NumberAnimation { to: 1; duration: 700; easing.type: Easing.InOutSine }
                    }
                }
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    width: Math.max(42, implicitWidth)
                    text: w.sureYazi(w.sure)
                    color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 14; font.weight: Font.DemiBold
                    font.features: { "tnum": 1 }
                }
            }
            Rectangle { visible: w.kayitta; width: 1; height: 22; color: Tema.koyu ? "#2EFFFFFF" : "#1F000000"; anchors.verticalCenter: parent.verticalCenter }
            Dugme {
                visible: w.kayitta
                kod: w.durum === "duraklatildi" ? 0xF040A : 0xF03E4
                aciklama: w.durum === "duraklatildi" ? "Devam et" : "Duraklat"
                onTik: Ekran.kayitKomut(w.durum === "duraklatildi" ? "devam" : "duraklat")
            }
            Dugme {
                visible: w.kayitta && Sistem.durum.mikrofonVar === true     // mikrofonsuz bilgisayarda düğme yok
                etkin: w.bilgi.mikVar === true
                kod: w.bilgi.mik ? 0xF036C : 0xF036D
                renk: w.bilgi.mik ? Tema.metin : Tema.metin3
                aciklama: !w.bilgi.mikVar ? "Mikrofon bu kayıtta kapalı" : w.bilgi.mik ? "Mikrofonu kapat" : "Mikrofonu aç"
                onTik: Ekran.kayitKomut("mik " + (w.bilgi.mik ? "0" : "1"))
            }
            Dugme {
                visible: w.kayitta
                etkin: w.bilgi.sistemVar === true
                kod: w.bilgi.sistem ? 0xF057E : 0xF0581
                renk: w.bilgi.sistem ? Tema.metin : Tema.metin3
                aciklama: !w.bilgi.sistemVar ? "Sistem sesi bu kayıtta kapalı" : w.bilgi.sistem ? "Sistem sesini kapat" : "Sistem sesini aç"
                onTik: Ekran.kayitKomut("sistem " + (w.bilgi.sistem ? "0" : "1"))
            }
            Rectangle { visible: w.kayitta; width: 1; height: 22; color: Tema.koyu ? "#2EFFFFFF" : "#1F000000"; anchors.verticalCenter: parent.verticalCenter }
            // Durdur: kırmızı kare
            Rectangle {
                visible: w.kayitta
                width: durRow.implicitWidth + 22; height: 34; radius: 9
                anchors.verticalCenter: parent.verticalCenter
                color: dm.pressed ? "#D93A30" : (dm.containsMouse ? "#FF5A50" : Tema.kirmizi)
                Row {
                    id: durRow
                    anchors.centerIn: parent; spacing: 7
                    Rectangle { width: 11; height: 11; radius: 2.5; color: "white"; anchors.verticalCenter: parent.verticalCenter }
                    Text { text: "Durdur"; color: "white"; font.family: Tema.yazi; font.pixelSize: 13; font.weight: Font.DemiBold
                           anchors.verticalCenter: parent.verticalCenter }
                }
                MouseArea { id: dm; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                            onClicked: Ekran.kayitKomut("dur") }
            }
            Dugme {
                visible: w.durum !== "bitiyor"
                kod: w.kayitta ? 0xF09E7 : 0xF0156
                aciklama: w.kayitta ? "Kaydı sil" : "Vazgeç"
                onTik: { ek.kayitSayaci.stop(); ek.kayitGeriSayim = 0; Ekran.kayitKomut("iptal") }
            }
        }
    }
}
