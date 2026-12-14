import QtQuick
import QtQuick.Window
import org.kde.layershell as LS
import Angora

// Canlı etkinlik kapsülü (Dynamic Island benzeri), durum çubuğunun ortasında. Yalnız gerçek veri:
//  • Şimdi Çalıyor: MPRIS oynatıcısı (Mobil.medya, playerctl --follow) çalarken kapak + başlık + ses çubukları.
//    Dokununca açılır: sanatçı, ilerleme, önceki / oynat-duraklat / sonraki (playerctl ile gerçekten yönetir).
//  • Şarj: şarj kablosu takıldığı an kısa süre "Şarj oluyor · %x" görünür.
// Kilit ekranında görünmez (kilit ekranı kendi şarj satırını gösterir); ekran kapalıyken de gizlidir.
Window {
    id: w
    color: "transparent"
    title: "Angora Canlı Etkinlik"
    // Pencere yalnız kapsül kadar: kapalıyken durum çubuğunun geri kalanı (aşağı çekme) dokunuş almaya devam eder
    readonly property bool _genis: acik || kapsul.height > kabuk.ustYukseklik
    width: _genis ? Math.min(kabuk.ekranEn - 24, 380) : kapsul.kucukEn + 8
    height: _genis ? 152 : kabuk.ustYukseklik + 2
    visible: gorunur || kapsul.opacity > 0.01
    LS.Window.layer: LS.Window.LayerOverlay
    LS.Window.anchors: LS.Window.AnchorTop
    LS.Window.exclusionZone: -1
    LS.Window.keyboardInteractivity: LS.Window.KeyboardInteractivityNone
    LS.Window.scope: "angora-canli-etkinlik"

    readonly property var m: Mobil.medya
    readonly property bool medyaVar: m.var === true
    property bool sarjGoster: false
    readonly property bool gorunur: !kabuk.kilitli && !Mobil.ekranKapali && (sarjGoster || (medyaVar && m.oynuyor === true) || (acik && medyaVar))
    property bool acik: false
    onGorunurChanged: if (!gorunur) acik = false

    // Şarj takıldı (false → true geçişi); açılıştaki ilk değer etkinlik sayılmaz
    property bool _sarj: Sistem.durum.sarj === true
    property real _kurulus: Date.now()
    on_SarjChanged: {
        if (Date.now() - _kurulus < 8000) return      // açılışta durumun ilk gelişi takma sayılmaz
        if (_sarj) { sarjGoster = true; sarjSure.restart(); kabuk.titret(10) } else sarjGoster = false
    }
    Timer { id: sarjSure; interval: 3200; onTriggered: w.sarjGoster = false }
    Timer { id: kapanSure; interval: 6000; onTriggered: w.acik = false }

    // İlerleme: playerctl yalnız durum değişince yazar; arada süre yerel olarak ilerletilir
    property real konum: 0
    Timer {
        interval: 1000; repeat: true; running: w.acik && w.medyaVar && w.m.oynuyor === true
        triggeredOnStart: true
        onTriggered: w.konum = Math.min(w.m.sure || 0, (w.m.konum || 0) + (Date.now() / 1000 - (w.m.zaman || 0)))
    }
    function sureYazi(s) { s = Math.max(0, Math.floor(s)); return Math.floor(s / 60) + ":" + ("0" + s % 60).slice(-2) }

    Rectangle {
        id: kapsul
        readonly property bool sarjKipi: w.sarjGoster && !w.acik
        readonly property real kucukEn: sarjKipi ? 210 : 230
        anchors.horizontalCenter: parent.horizontalCenter
        y: w.gorunur ? 3 : -height
        width: w.acik ? Math.min(kabuk.ekranEn - 24, 380) : kucukEn
        height: w.acik ? 142 : kabuk.ustYukseklik - 4
        radius: w.acik ? 30 : height / 2
        color: "#000000"
        opacity: w.gorunur ? 1 : 0
        Behavior on width { SpringAnimation { spring: 3.6; damping: 0.32; epsilon: 0.3 } }
        Behavior on height { SpringAnimation { spring: 3.6; damping: 0.32; epsilon: 0.3 } }
        Behavior on radius { NumberAnimation { duration: Tema.sure(200) } }
        Behavior on y { SpringAnimation { spring: 3; damping: 0.36; epsilon: 0.3 } }
        Behavior on opacity { NumberAnimation { duration: Tema.sure(180) } }

        // ── Küçük kapsül ──
        Item {
            anchors.fill: parent; anchors.leftMargin: 4; anchors.rightMargin: 10
            opacity: w.acik ? 0 : 1
            Behavior on opacity { NumberAnimation { duration: Tema.sure(140) } }
            // Şarj
            Row {
                visible: kapsul.sarjKipi
                anchors.centerIn: parent; spacing: 8
                Simge { kod: 0xF0084; boyut: 16; color: Tema.yesil; anchors.verticalCenter: parent.verticalCenter }
                Text { text: Mobil.usb.kablo === "bilgisayar" ? "Yavaş şarj" : "Şarj oluyor"
                       color: "white"; font.family: Tema.yazi; font.pixelSize: 13; font.weight: Font.DemiBold
                       anchors.verticalCenter: parent.verticalCenter }
                Text { text: "%" + Sistem.durum.pil; color: Tema.yesil; font.family: Tema.yazi; font.pixelSize: 13
                       font.weight: Font.DemiBold; font.features: { "tnum": 1 }; anchors.verticalCenter: parent.verticalCenter }
            }
            // Şimdi Çalıyor
            Item {
                visible: !kapsul.sarjKipi && w.medyaVar
                anchors.fill: parent
                Kapak { id: kucukKapak; x: 0; anchors.verticalCenter: parent.verticalCenter; boy: parent.height - 4; yaricap: height / 2 }
                Text {
                    anchors.left: kucukKapak.right; anchors.leftMargin: 8; anchors.right: cubuklar.left; anchors.rightMargin: 8
                    anchors.verticalCenter: parent.verticalCenter
                    text: w.m.baslik || ""; elide: Text.ElideRight; color: "white"
                    font.family: Tema.yazi; font.pixelSize: 12; font.weight: Font.DemiBold
                }
                SesCubuklari { id: cubuklar; anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                               calisiyor: w.m.oynuyor === true }
            }
        }

        // ── Açık kart ──
        Item {
            anchors.fill: parent; anchors.margins: 16
            visible: opacity > 0.01
            opacity: w.acik ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: Tema.sure(220) } }
            Kapak { id: buyukKapak; boy: 54; yaricap: 12 }
            Column {
                anchors.left: buyukKapak.right; anchors.leftMargin: 12; anchors.right: buyukCubuk.left; anchors.rightMargin: 10
                anchors.verticalCenter: buyukKapak.verticalCenter; spacing: 2
                Text { width: parent.width; text: w.m.baslik || ""; elide: Text.ElideRight; color: "white"
                       font.family: Tema.yazi; font.pixelSize: 15; font.weight: Font.DemiBold }
                Text { width: parent.width; text: w.m.sanatci || w.m.oyuncu || ""; elide: Text.ElideRight; color: "#99FFFFFF"
                       font.family: Tema.yazi; font.pixelSize: 13 }
            }
            SesCubuklari { id: buyukCubuk; anchors.right: parent.right; anchors.verticalCenter: buyukKapak.verticalCenter
                           calisiyor: w.m.oynuyor === true }
            // İlerleme (süre biliniyorsa)
            Item {
                id: ilerleme
                visible: (w.m.sure || 0) > 0
                y: buyukKapak.height + 10; width: parent.width; height: 14
                Text { id: gecen; anchors.verticalCenter: parent.verticalCenter; text: w.sureYazi(w.konum); color: "#99FFFFFF"
                       font.family: Tema.yazi; font.pixelSize: 10; font.features: { "tnum": 1 } }
                Text { id: kalan; anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                       text: "-" + w.sureYazi((w.m.sure || 0) - w.konum); color: "#99FFFFFF"
                       font.family: Tema.yazi; font.pixelSize: 10; font.features: { "tnum": 1 } }
                Rectangle {
                    anchors.left: gecen.right; anchors.leftMargin: 8; anchors.right: kalan.left; anchors.rightMargin: 8
                    anchors.verticalCenter: parent.verticalCenter; height: 4; radius: 2; color: "#33FFFFFF"
                    Rectangle { height: parent.height; radius: 2; color: "white"
                                width: parent.width * Math.max(0, Math.min(1, w.konum / Math.max(1, w.m.sure || 1))) }
                }
            }
            Row {
                anchors.horizontalCenter: parent.horizontalCenter; anchors.bottom: parent.bottom; anchors.bottomMargin: -6
                spacing: 34
                Tus { kod: 0xF04AE; onTik: Mobil.medyaKomut(w.m.oyuncu || "", "previous") }
                Tus { kod: w.m.oynuyor === true ? 0xF03E4 : 0xF040A; buyuk: true
                      onTik: Mobil.medyaKomut(w.m.oyuncu || "", "play-pause") }
                Tus { kod: 0xF04AD; onTik: Mobil.medyaKomut(w.m.oyuncu || "", "next") }
            }
        }

        MouseArea {
            anchors.fill: parent; z: -1
            enabled: w.medyaVar
            onClicked: { w.acik = !w.acik; if (w.acik) kapanSure.restart(); kabuk.titret(8) }
        }
    }

    component Kapak: Rectangle {
        property real boy: 20
        property real yaricap: 6
        width: boy; height: boy; radius: yaricap; color: "#2C2C2E"
        Simge { anchors.centerIn: parent; kod: 0xF075A; boyut: parent.boy * 0.5; color: "#8E8E93"; visible: resim.status !== Image.Ready }
        Image {
            id: resim
            anchors.fill: parent; fillMode: Image.PreserveAspectCrop; asynchronous: true; smooth: true
            source: (w.m.kapak || "").indexOf("http") === 0 || (w.m.kapak || "").indexOf("file:") === 0 ? w.m.kapak : ""
            sourceSize.width: 128; sourceSize.height: 128
        }
    }

    // Çalarken oynayan dört ses çubuğu (duraklatılınca alçalır)
    component SesCubuklari: Row {
        id: sc
        property bool calisiyor: false
        spacing: 2; height: 14
        Repeater {
            model: 4
            Rectangle {
                id: cb
                width: 3; radius: 1.5; color: Tema.vurgu
                anchors.verticalCenter: parent.verticalCenter
                property real oran: 0.3
                height: sc.height * oran
                Behavior on oran { NumberAnimation { duration: 260; easing.type: Easing.InOutSine } }
                Timer { interval: 240 + index * 45; repeat: true; running: sc.calisiyor && sc.visible
                        onTriggered: cb.oran = 0.25 + Math.random() * 0.75 }
                Connections { target: sc; function onCalisiyorChanged() { if (!sc.calisiyor) cb.oran = 0.25 } }
            }
        }
    }

    component Tus: Item {
        id: t
        property int kod
        property bool buyuk: false
        signal tik
        width: 40; height: 40
        Simge { anchors.centerIn: parent; kod: t.kod; boyut: t.buyuk ? 30 : 24; color: "white"
                scale: tma.pressed ? 0.82 : 1; Behavior on scale { SpringAnimation { spring: 5; damping: 0.4 } } }
        MouseArea { id: tma; anchors.fill: parent; onClicked: { t.tik(); kapanSure.restart(); kabuk.titret(6) } }
    }
}
