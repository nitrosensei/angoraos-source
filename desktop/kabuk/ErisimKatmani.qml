import QtQuick
import QtQuick.Window
import QtQuick.Controls.Basic as C
import org.kde.layershell as LS
import Angora

// Erişilebilirlik katmanları (kabuk): görsel uyarı flaşı, Canlı Altyazı şeridi, açıp kapama göstergesi ve
// Erişilebilirlik Kısayolları paneli (Süper+Alt+F5). Kabuk.qml'deki istekler (flas:, altyazi:, erisim-durum:,
// erisim-menu) buraya gelir. Hepsi etkin ekranda görünür; flaş ve altyazı tıklamaları engellemez.
QtObject {
    id: e
    readonly property var a: Sistem.ayarlar

    // ── Görsel uyarı: ekran kısa süre beyaz parlar ─────────────
    function flas() { if (e.a.gorsel_uyari === true) flasPencere.parla() }
    function flasDongu(ac) { if (ac && e.a.gorsel_uyari === true) { dongu.sayac = 0; dongu.start(); flasPencere.parla() } else dongu.stop() }
    property Timer dongu: Timer {
        property int sayac: 0
        interval: 1300; repeat: true
        onTriggered: { if (++sayac > 45) stop(); else flasPencere.parla() }   // en çok ~1 dakika
    }
    property Window flasPencere: Window {
        id: fp
        color: "transparent"
        title: "Angora Görsel Uyarı"
        flags: Qt.WindowTransparentForInput
        visible: perde.opacity > 0
        screen: kabuk.ekran(kabuk.etkinEkranAd)
        width: screen ? screen.width : 1280; height: screen ? screen.height : 800
        LS.Window.layer: LS.Window.LayerOverlay
        LS.Window.anchors: LS.Window.AnchorTop | LS.Window.AnchorBottom | LS.Window.AnchorLeft | LS.Window.AnchorRight
        LS.Window.exclusionZone: -1
        LS.Window.keyboardInteractivity: LS.Window.KeyboardInteractivityNone
        LS.Window.scope: "angora-gorsel-uyari"
        function parla() { parlama.restart() }
        Rectangle {
            id: perde
            anchors.fill: parent
            color: "white"
            opacity: 0
            // Kenarlarda da belirgin bir çerçeve: ekranın tamamına bakmayan kullanıcı da görür
            border.width: 10; border.color: Tema.turuncu
        }
        SequentialAnimation {
            id: parlama
            NumberAnimation { target: perde; property: "opacity"; to: 0.5; duration: 70 }
            NumberAnimation { target: perde; property: "opacity"; to: 0; duration: 380; easing.type: Easing.OutQuad }
        }
    }

    // ── Canlı Altyazı: ekranın altında kayan şerit ───────────────
    property var satirlar: []
    function altyazi(metin) {
        var l = e.satirlar.concat([metin])
        e.satirlar = l.slice(-2)
        altyaziGizle.restart()
    }
    function altyaziKapat() { e.satirlar = []; altyaziGizle.stop() }
    property Timer altyaziGizle: Timer { interval: 9000; onTriggered: e.satirlar = [] }
    property Window altyaziPencere: Window {
        color: "transparent"
        title: "Angora Canlı Altyazı"
        flags: Qt.WindowTransparentForInput
        visible: e.satirlar.length > 0 && e.a.canli_altyazi === true
        screen: kabuk.ekran(kabuk.etkinEkranAd)
        width: Math.min(900, (screen ? screen.width : 1280) - 80)
        height: serit.height + 4
        LS.Window.layer: LS.Window.LayerOverlay
        LS.Window.anchors: LS.Window.AnchorBottom
        LS.Window.margins.bottom: kabuk.dockGizle ? 24 : kabuk.dockBoyut + 34
        LS.Window.exclusionZone: -1
        LS.Window.keyboardInteractivity: LS.Window.KeyboardInteractivityNone
        LS.Window.scope: "angora-canli-altyazi"
        Rectangle {
            id: serit
            width: parent.width; height: yazi.implicitHeight + 24
            radius: 14
            color: "#E6000000"
            Accessible.role: Accessible.StaticText
            Accessible.name: yazi.text
            Text {
                id: yazi
                x: 18; width: parent.width - 36; anchors.verticalCenter: parent.verticalCenter
                text: e.satirlar.join("\n")
                color: ["#FFFFFF", "#FFE34D", "#7CF2FF", "#9CFF8A"][(e.a.altyazi_renk || 0) % 4]
                font.family: Tema.yazi; font.weight: Font.DemiBold
                font.pixelSize: [16, 19, 23, 28][(e.a.altyazi_boyut === undefined ? 1 : e.a.altyazi_boyut) % 4]
                wrapMode: Text.WordWrap; maximumLineCount: 4; elide: Text.ElideLeft
                horizontalAlignment: Text.AlignHCenter
            }
        }
    }

    // ── Açma/kapama göstergesi ("Sesli Anlatım açık") ──────────
    readonly property var adlar: ({
        sesli_anlatim: "Sesli Anlatım", buyutec: "Büyüteç", renk_ters: "Renkleri ters çevir", yuksek_karsitlik: "Yüksek karşıtlık",
        saydamlik_azalt: "Saydamlığı azalt", hareket_azalt: "Hareketi azalt", gorsel_uyari: "Görsel uyarılar",
        mono_ses: "Tek kanal ses", yapiskan_tuslar: "Yapışkan tuşlar", yavas_tuslar: "Yavaş tuşlar",
        sicrama_tuslari: "Tekrarlanan basışları yok say", fare_tuslari: "Fare tuşları", canli_altyazi: "Canlı Altyazı",
        odak_vurgu: "Odak vurgusu" })
    property string gostergeYazi: ""
    property bool gostergeAcik: false
    function durum(ad, acik) {
        e.gostergeYazi = (e.adlar[ad] || ad) + (acik ? " açık" : " kapalı")
        e.gostergeAcik = acik
        gosterge.opacity = 1
        gostergeGizle.restart()
    }
    property Timer gostergeGizle: Timer { interval: 1800; onTriggered: gosterge.opacity = 0 }
    property Window gostergePencere: Window {
        color: "transparent"
        title: "Angora Erişilebilirlik Göstergesi"
        flags: Qt.WindowTransparentForInput
        visible: gosterge.opacity > 0
        screen: kabuk.ekran(kabuk.etkinEkranAd)
        width: 260; height: 180
        LS.Window.layer: LS.Window.LayerOverlay
        LS.Window.anchors: LS.Window.AnchorBottom
        LS.Window.margins.bottom: Math.round((screen ? screen.height : 800) * 0.18)
        LS.Window.exclusionZone: -1
        LS.Window.keyboardInteractivity: LS.Window.KeyboardInteractivityNone
        LS.Window.scope: "angora-erisim-gosterge"
        Rectangle {
            id: gosterge
            anchors.fill: parent
            radius: 22; opacity: 0
            color: Tema.koyu ? "#E6262629" : "#EBF6F6F8"
            border.color: Tema.koyu ? "#26FFFFFF" : "#1A000000"
            Behavior on opacity { NumberAnimation { duration: gosterge.opacity > 0.5 ? 300 : 120 } }
            Column {
                anchors.centerIn: parent; spacing: 12
                Simge { anchors.horizontalCenter: parent.horizontalCenter; kod: 0xF02E6; boyut: 64
                        color: e.gostergeAcik ? Tema.vurgu : Tema.metin2 }
                Text { anchors.horizontalCenter: parent.horizontalCenter; width: 230; horizontalAlignment: Text.AlignHCenter
                       wrapMode: Text.WordWrap; text: e.gostergeYazi
                       color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 15; font.weight: Font.DemiBold }
            }
        }
    }

    // ── Erişilebilirlik Kısayolları paneli (Süper+Alt+F5) ───────
    property bool menuAcik: false
    function menu() { e.menuAcik = !e.menuAcik }
    property Window menuPencere: Window {
        id: mp
        color: "transparent"
        title: "Erişilebilirlik Kısayolları"
        visible: e.menuAcik
        screen: kabuk.ekran(kabuk.etkinEkranAd)
        width: icerik.width + 40
        height: Math.min((screen ? screen.height : 800) - 80, kay.contentHeight + 40)
        LS.Window.layer: LS.Window.LayerOverlay
        LS.Window.anchors: LS.Window.AnchorNone
        LS.Window.exclusionZone: -1
        LS.Window.keyboardInteractivity: LS.Window.KeyboardInteractivityExclusive
        LS.Window.scope: "angora-erisim-menu"
        onVisibleChanged: if (visible) Qt.callLater(function () { odak.forceActiveFocus(); var o = odak.nextItemInFocusChain(true); if (o) o.forceActiveFocus(Qt.TabFocusReason) })
        Cam {
            anchors.fill: parent; radius: 16
            Item { id: odak; focus: true; Keys.onEscapePressed: e.menuAcik = false }
            Flickable {
                id: kay
                anchors.fill: parent; anchors.margins: 20
                contentWidth: icerik.width; contentHeight: icerik.height
                clip: true; boundsBehavior: Flickable.StopAtBounds
                C.ScrollBar.vertical: C.ScrollBar { policy: kay.contentHeight > kay.height ? C.ScrollBar.AsNeeded : C.ScrollBar.AlwaysOff }
                ErisimMenusu {
                    id: icerik
                    tumAyarlar: true
                    onAyarlarIstendi: { e.menuAcik = false; Sistem.ayarlariAc("erisim") }
                    Keys.onEscapePressed: e.menuAcik = false
                }
            }
            SimgeDugme { anchors.right: parent.right; anchors.top: parent.top; anchors.margins: 14; kod: Tema.i.kapat; ad: "Kapat"
                         onTiklandi: e.menuAcik = false }
        }
    }
}
