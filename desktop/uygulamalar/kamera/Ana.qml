import QtQuick
import Angora
import Angora.Kamera

// Kamera (iPadOS Kamera uygulaması gibi): canlı önizleme, ön/arka kamera, Fotoğraf ve Video kipleri, zamanlayıcı
// (3 / 10 sn), ızgara, iki parmakla yakınlaştırma, son çekimin küçük resmi. Kamera arka ucu: angora/cekim_arka.py.
// Yatayda denetimler sağda dikey sütunda, dikeyde altta (iPad gibi). Uygulama öne gelmediğinde (kilit ekranı,
// başka uygulama) kamera kapatılır: kilit ekranının Yüz Tanıma'sı ön kamerayı kullanabilsin, pil boşa gitmesin.
Pencere {
    id: p
    title: "Kamera"
    width: 960; height: 600
    minimumWidth: 360; minimumHeight: 360
    baslikGoster: false
    ustYukseklik: 0
    kapatKisayolu: true

    readonly property bool yatay: width >= height
    readonly property bool video: Cekim.kip === "video"
    readonly property bool kayitta: Cekim.kayitta
    property int zamanlayici: 0              // 0 kapalı, 3, 10 sn
    property int geriSayim: 0                // süren geri sayım (0: yok)
    property double simdi: Date.now()
    property bool degisiyor: false           // kamera/kip değişirken önizleme söner

    function deklansor() {
        if (Cekim.durum !== "acik") return
        if (p.geriSayim > 0) { p.geriSayim = 0; sayac.stop(); return }      // geri sayım sürerken dokunuş: vazgeç
        if (p.video) {
            if (p.kayitta) { Cekim.kayitBitir(); Sistem.sesCal("tik") }
            else if (p.zamanlayici > 0) baslatSayac()
            else { Cekim.kayitBasla(); Sistem.sesCal("tik") }
            return
        }
        if (Cekim.cekiyor) return
        if (p.zamanlayici > 0) baslatSayac()
        else fotoCek()
    }
    function baslatSayac() { p.geriSayim = p.zamanlayici; sayac.start(); Sistem.sesCal("tik") }
    function fotoCek() {
        Cekim.cek()
        Sistem.sesCal("ekran-resmi")
        flas.restart()
    }
    function iki(n) { return (n < 10 ? "0" : "") + n }
    function sureYazi(ms) {
        var t = Math.max(0, Math.floor(ms / 1000)), sa = Math.floor(t / 3600)
        return (sa > 0 ? sa + ":" : "") + iki(Math.floor(t / 60) % 60) + ":" + iki(t % 60)
    }
    function zoomYazi(z) { return (Math.round(z * 10) / 10).toLocaleString(Qt.locale("tr_TR"), "f", z % 1 < 0.05 ? 0 : 1) + "×" }

    Timer {
        id: sayac
        interval: 1000; repeat: true
        onTriggered: {
            p.geriSayim--
            if (p.geriSayim <= 0) {
                stop()
                if (p.video) { Cekim.kayitBasla(); Sistem.sesCal("tik") } else p.fotoCek()
            } else Sistem.sesCal("tik")
        }
    }
    Timer { interval: 250; repeat: true; running: p.kayitta; onTriggered: p.simdi = Date.now() }

    // Kamera yalnız uygulama öndeyken açık
    readonly property bool onde: Qt.application.state === Qt.ApplicationActive && p.visible
    onOndeChanged: {
        if (onde) { kapatZaman.stop(); Cekim.ac() }
        else kapatZaman.restart()
    }
    Timer { id: kapatZaman; interval: 500; onTriggered: { p.geriSayim = 0; sayac.stop(); Cekim.kapat() } }
    Component.onCompleted: Cekim.ac()
    Component.onDestruction: Cekim.kapat()

    Connections {
        target: Cekim
        function onCekildi(tur, yol) { kucukZipla.restart() }
        function onHata(ileti) { bilgi.goster(ileti) }
        function onDegisti() { if (Cekim.durum === "acik" || Cekim.durum === "hata") p.degisiyor = false }
    }

    Shortcut { sequences: ["Space", "Return", "Enter"]; onActivated: p.deklansor() }

    Rectangle {
        id: sahne
        anchors.fill: parent
        color: "#000000"

        // ── Önizleme ──────────────────────────────────────────
        Item {
            id: alan
            // Yatayda sağdaki denetim sütunu, dikeyde alttaki şerit önizlemeyi örtmez (iPad gibi görüntü ortalanır)
            x: 0; y: p.yatay ? 0 : ustSerit.height
            width: p.yatay ? parent.width - sutun.width : parent.width
            height: p.yatay ? parent.height : parent.height - ustSerit.height - altSerit.height

            readonly property int kg: Cekim.kareGenislik || (p.video ? 1280 : 1280)
            readonly property int ky: Cekim.kareYukseklik || (p.video ? 720 : 960)
            readonly property bool yan: Cekim.donus === 90 || Cekim.donus === 270
            // Ekranda görünen genişlik/yükseklik (döndürülmüş); sığdırılır, kesilmez (iPad'de fotoğraf 4:3 tam görünür)
            readonly property real gg: yan ? ky : kg
            readonly property real gy: yan ? kg : ky
            readonly property real olcek: Math.min(width / gg, height / gy)

            KameraGoruntu {
                id: goruntu
                cekim: Cekim
                ayna: Cekim.ayna
                anchors.centerIn: parent
                width: alan.kg * alan.olcek
                height: alan.ky * alan.olcek
                rotation: Cekim.donus
                opacity: Cekim.durum === "acik" && !p.degisiyor ? 1 : 0
                Behavior on opacity { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
            }

            // Görünen görüntü alanı (ızgara, yakınlaştırma ve dokunma bunun içinde)
            Item {
                id: gorunen
                anchors.centerIn: parent
                width: alan.gg * alan.olcek
                height: alan.gy * alan.olcek

                // Izgara (üçte bir kuralı)
                Repeater {
                    model: Cekim.izgara && Cekim.durum === "acik" ? 2 : 0
                    Rectangle { required property int index; x: gorunen.width * (index + 1) / 3; width: 1; height: gorunen.height; color: "#66FFFFFF" }
                }
                Repeater {
                    model: Cekim.izgara && Cekim.durum === "acik" ? 2 : 0
                    Rectangle { required property int index; y: gorunen.height * (index + 1) / 3; height: 1; width: gorunen.width; color: "#66FFFFFF" }
                }

                // İki parmakla yakınlaştırma
                PinchHandler {
                    id: kistir
                    target: null
                    enabled: Cekim.maksZoom > 1 && Cekim.durum === "acik"
                    property real bas: 1
                    onActiveChanged: if (active) bas = Cekim.zoom
                    onActiveScaleChanged: if (active) Cekim.zoomAyarla(bas * activeScale)
                }

                // Yakınlaştırma düğmesi: 1× ↔ 2× (iPad'deki gibi görüntünün altında)
                Rectangle {
                    visible: Cekim.maksZoom > 1 && Cekim.durum === "acik"
                    anchors.horizontalCenter: parent.horizontalCenter
                    anchors.bottom: parent.bottom; anchors.bottomMargin: 18
                    width: Math.max(40, zy.implicitWidth + 16); height: 40; radius: 20
                    color: "#73000000"
                    Text {
                        id: zy
                        anchors.centerIn: parent
                        text: p.zoomYazi(Cekim.zoom)
                        color: Cekim.zoom > 1.05 ? "#FFD60A" : "white"
                        font.family: Tema.yazi; font.pixelSize: 13; font.weight: Font.DemiBold
                    }
                    TapHandler { onTapped: Cekim.zoomAyarla(Cekim.zoom > 1.05 ? 1 : Math.min(2, Cekim.maksZoom)) }
                    Behavior on width { NumberAnimation { duration: 120 } }
                }
            }

            // Geri sayım
            Text {
                anchors.centerIn: parent
                visible: p.geriSayim > 0
                text: p.geriSayim
                color: "white"
                font.family: Tema.yazi; font.pixelSize: 140; font.weight: Font.Light
                style: Text.Raised; styleColor: "#40000000"
                scale: visible ? 1 : 0.6
                Behavior on scale { NumberAnimation { duration: 200; easing.type: Easing.OutBack } }
            }

            // Açılıyor / hata / desteklenmiyor
            Column {
                anchors.centerIn: parent
                width: Math.min(parent.width - 48, 420)
                spacing: 14
                visible: !Cekim.destek || Cekim.durum === "hata"
                Simge { anchors.horizontalCenter: parent.horizontalCenter; kod: 0xF19BF; boyut: 54; color: "#8E8E93" }
                Text {
                    width: parent.width; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.WordWrap
                    text: !Cekim.destek ? "Bu aygıtta kamera kullanılamıyor" : (Cekim.ileti || "Kamera açılamadı")
                    color: "white"; font.family: Tema.yazi; font.pixelSize: 17; font.weight: Font.DemiBold
                }
                Rectangle {
                    visible: Cekim.destek
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: yd.implicitWidth + 36; height: 40; radius: 20
                    color: ydTap.pressed ? "#48484A" : "#3A3A3C"
                    Text { id: yd; anchors.centerIn: parent; text: "Yeniden Dene"; color: "white"; font.family: Tema.yazi; font.pixelSize: 15; font.weight: Font.Medium }
                    TapHandler { id: ydTap; onTapped: { Cekim.kapat(); Cekim.ac() } }
                }
            }
        }

        // Fotoğraf çekilince kısa kararma (iPadOS deklanşör geri bildirimi)
        Rectangle {
            id: karartma
            anchors.fill: alan
            color: "black"
            opacity: 0
            SequentialAnimation {
                id: flas
                NumberAnimation { target: karartma; property: "opacity"; to: 0.9; duration: 60 }
                NumberAnimation { target: karartma; property: "opacity"; to: 0; duration: 220; easing.type: Easing.OutQuad }
            }
        }

        // ── Üst: zamanlayıcı, ızgara, kayıt süresi ─────────────
        Item {
            id: ustSerit
            width: p.yatay ? alan.width : parent.width
            height: p.yatay ? 0 : 64
            Rectangle { anchors.fill: parent; color: "black"; visible: !p.yatay }
        }
        Row {
            id: ustDugmeler
            x: 16; y: p.yatay ? 16 : (ustSerit.height - height) / 2
            spacing: 12
            opacity: p.kayitta ? 0 : 1
            visible: opacity > 0
            Behavior on opacity { NumberAnimation { duration: 150 } }
            KucukDugme {
                kod: p.zamanlayici === 3 ? 0xF051D : p.zamanlayici === 10 ? 0xF051C : 0xF051B
                etkin: p.zamanlayici > 0
                yazi: p.zamanlayici > 0 ? p.zamanlayici + " sn" : ""
                onTik: p.zamanlayici = p.zamanlayici === 0 ? 3 : p.zamanlayici === 3 ? 10 : 0
            }
            KucukDugme {
                kod: Cekim.izgara ? 0xF02C1 : 0xF02C2
                etkin: Cekim.izgara
                onTik: Cekim.izgaraAyarla(!Cekim.izgara)
            }
        }
        // Zamanlayıcı/ızgara durumu kısaca yazılır (dokunuşun ne yaptığı görülsün)
        Rectangle {
            id: bilgi
            anchors.horizontalCenter: alan.horizontalCenter
            y: p.yatay ? 18 : ustSerit.height + 12
            width: bt.implicitWidth + 28; height: 32; radius: 16
            color: "#99000000"
            opacity: 0
            visible: opacity > 0
            Text { id: bt; anchors.centerIn: parent; color: "white"; font.family: Tema.yazi; font.pixelSize: 13; font.weight: Font.Medium }
            function goster(m) { bt.text = m; bilgiAnim.restart() }
            SequentialAnimation {
                id: bilgiAnim
                NumberAnimation { target: bilgi; property: "opacity"; to: 1; duration: 120 }
                PauseAnimation { duration: 1600 }
                NumberAnimation { target: bilgi; property: "opacity"; to: 0; duration: 300 }
            }
        }
        Connections {
            target: p
            function onZamanlayiciChanged() { bilgi.goster(p.zamanlayici ? "Zamanlayıcı: " + p.zamanlayici + " saniye" : "Zamanlayıcı kapalı") }
        }

        // Kayıt süresi (iPad: üstte kırmızı zeminli süre)
        Rectangle {
            visible: p.kayitta
            anchors.horizontalCenter: alan.horizontalCenter
            y: p.yatay ? 16 : (ustSerit.height - height) / 2
            width: sure.implicitWidth + 24; height: 30; radius: 7
            color: "#FF3B30"
            Text {
                id: sure
                anchors.centerIn: parent
                text: p.sureYazi(p.simdi - Cekim.kayitBaslangic)
                color: "white"; font.family: Tema.yazi; font.pixelSize: 16; font.weight: Font.DemiBold
                font.features: { "tnum": 1 }
            }
        }

        // ── Denetimler: yatayda sağ sütun, dikeyde alt şerit ────
        Rectangle {
            id: sutun
            visible: p.yatay
            anchors.right: parent.right
            width: p.yatay ? 132 : 0; height: parent.height
            color: "#000000"
        }
        Rectangle {
            id: altSerit
            visible: !p.yatay
            anchors.bottom: parent.bottom
            width: parent.width; height: p.yatay ? 0 : 176
            color: "#000000"
        }

        // Deklanşör
        Item {
            id: deklansorDugme
            width: 78; height: 78
            x: p.yatay ? sutun.x + (sutun.width - width) / 2 : (parent.width - width) / 2
            y: p.yatay ? (parent.height - height) / 2 : altSerit.y + altSerit.height - height - 30
            enabled: Cekim.durum === "acik"
            opacity: enabled ? 1 : 0.5
            Rectangle { anchors.fill: parent; radius: width / 2; color: "transparent"; border.color: "white"; border.width: 4 }
            Rectangle {
                id: ic
                anchors.centerIn: parent
                readonly property bool kare: p.kayitta
                width: kare ? 30 : 64; height: width
                radius: kare ? 7 : width / 2
                color: p.video ? "#FF3B30" : "white"
                scale: dTap.pressed ? 0.88 : 1
                Behavior on width { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
                Behavior on radius { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
                Behavior on scale { NumberAnimation { duration: 90 } }
                Behavior on color { ColorAnimation { duration: 200 } }
            }
            TapHandler { id: dTap; onTapped: p.deklansor() }
        }

        // Kip seçici (iPad: deklanşörün yanında FOTOĞRAF / VİDEO)
        Item {
            id: kipler
            readonly property var liste: [{ id: "video", ad: "VİDEO" }, { id: "foto", ad: "FOTOĞRAF" }]
            opacity: p.kayitta ? 0 : 1
            visible: opacity > 0
            enabled: !p.kayitta && p.geriSayim === 0
            Behavior on opacity { NumberAnimation { duration: 150 } }
            x: p.yatay ? sutun.x : 0
            y: p.yatay ? deklansorDugme.y - height - 18 : deklansorDugme.y - height - 14
            width: p.yatay ? sutun.width : parent.width
            height: p.yatay ? 64 : 26
            Repeater {
                model: kipler.liste
                Text {
                    required property var modelData
                    required property int index
                    readonly property bool secili: Cekim.kip === modelData.id
                    // Yatay: alt alta, seçili olan deklanşöre yakın; dikey: yan yana, seçili ortada
                    x: p.yatay ? (kipler.width - width) / 2
                               : kipler.width / 2 - width / 2 + (index - (Cekim.kip === "video" ? 0 : 1)) * 104
                    y: p.yatay ? (index === 0 ? 4 : 34) : 0
                    Behavior on x { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
                    text: modelData.ad
                    color: secili ? "#FFD60A" : "white"
                    font.family: Tema.yazi; font.pixelSize: 13; font.weight: Font.DemiBold; font.letterSpacing: 1
                    TapHandler { margin: 10; onTapped: if (!parent.secili) { p.degisiyor = true; Cekim.kipAyarla(parent.modelData.id) } }
                }
            }
        }

        // Ön/arka kamera
        Rectangle {
            id: cevir
            width: 52; height: 52; radius: 26
            color: cTap.pressed ? "#48484A" : "#2C2C2E"
            x: p.yatay ? sutun.x + (sutun.width - width) / 2 : altSerit.width - width - 36
            y: p.yatay ? 28 : deklansorDugme.y + (deklansorDugme.height - height) / 2
            opacity: p.kayitta ? 0.35 : 1
            enabled: !p.kayitta && Cekim.destek
            Simge { id: cs; anchors.centerIn: parent; kod: 0xF15DA; boyut: 26; color: "white"
                    Behavior on rotation { NumberAnimation { duration: 300; easing.type: Easing.OutCubic } } }
            TapHandler { id: cTap; onTapped: { cs.rotation += 180; p.degisiyor = true; Cekim.kameraDegistir() } }
        }

        // Son çekim
        Rectangle {
            id: kucuk
            width: 52; height: 52; radius: 8
            color: "#1C1C1E"
            border.color: "#59FFFFFF"; border.width: 1
            x: p.yatay ? sutun.x + (sutun.width - width) / 2 : 36
            y: p.yatay ? parent.height - height - 28 : deklansorDugme.y + (deklansorDugme.height - height) / 2
            clip: true
            visible: Cekim.sonKucuk !== "" || Cekim.sonDosya !== ""
            // Küçük resmi olmayan eski video: simge
            Simge { anchors.centerIn: parent; visible: ki.status !== Image.Ready; kod: Cekim.sonDosya.endsWith(".mp4") ? 0xF0567 : 0xF021F
                    boyut: 24; color: "#8E8E93" }
            Image {
                id: ki
                anchors.fill: parent; anchors.margins: 1
                source: Cekim.sonKucuk
                sourceSize.width: 128; sourceSize.height: 128
                fillMode: Image.PreserveAspectCrop
                asynchronous: true
                cache: false
                autoTransform: true
            }
            Simge { visible: Cekim.sonDosya.endsWith(".mp4") && ki.status === Image.Ready; anchors.left: parent.left; anchors.bottom: parent.bottom
                    anchors.margins: 3; kod: 0xF0567; boyut: 14; color: "white" }
            scale: kTap.pressed ? 0.92 : 1
            SequentialAnimation {
                id: kucukZipla
                NumberAnimation { target: kucuk; property: "scale"; from: 0.6; to: 1.08; duration: 180; easing.type: Easing.OutCubic }
                NumberAnimation { target: kucuk; property: "scale"; to: 1; duration: 120 }
            }
            TapHandler { id: kTap; onTapped: Cekim.sonuAc() }
        }
    }

    component KucukDugme: Rectangle {
        id: kd
        property int kod: 0
        property bool etkin: false
        property string yazi: ""
        signal tik()
        width: yazi ? kdr.implicitWidth + 24 : 40; height: 40; radius: 20
        color: kdTap.pressed ? "#99000000" : "#66000000"
        Behavior on width { NumberAnimation { duration: 150 } }
        Row {
            id: kdr
            anchors.centerIn: parent; spacing: 4
            Simge { kod: kd.kod; boyut: 20; color: kd.etkin ? "#FFD60A" : "white"; anchors.verticalCenter: parent.verticalCenter }
            Text { visible: kd.yazi !== ""; text: kd.yazi; color: "#FFD60A"; font.family: Tema.yazi; font.pixelSize: 13
                   font.weight: Font.DemiBold; anchors.verticalCenter: parent.verticalCenter }
        }
        TapHandler { id: kdTap; onTapped: kd.tik() }
    }
}
