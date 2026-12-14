import QtQuick
import QtQuick.Shapes
import QtQuick.Controls.Basic as C
import Angora

// Saat: Kronometre ve Zamanlayıcı (iPadOS Saat uygulaması gibi).
// Zamanlayıcı uygulama kapansa da çalar: bitiş zamanı kullanıcı oturumundaki systemd'ye verilir (Saat arka ucu,
// angora/saat_arka.py); süre dolunca bildirim gelir ve zil çalar. Kronometre durumu da saklanır, yeniden açınca
// kaldığı yerden sürer.
Pencere {
    id: p
    title: "Saat"
    width: 760; height: 620
    minimumWidth: 360; minimumHeight: 480
    baslikGoster: false

    property string sekme: Saat.zamanlayici.bitis || Saat.zamanlayici.kalan ? "zamanlayici" : "kronometre"
    property double simdi: Date.now()
    Timer { interval: 33; repeat: true; running: p.active && (kr.calisiyor || zm.calisiyor); onTriggered: p.simdi = Date.now() }

    function iki(n) { return (n < 10 ? "0" : "") + n }
    // Kronometre biçimi: dd:ss,ss (bir saati geçince sa:dd:ss,ss)
    function kronoYazi(ms) {
        ms = Math.max(0, ms)
        var cs = Math.floor(ms / 10) % 100, s = Math.floor(ms / 1000) % 60, d = Math.floor(ms / 60000) % 60, sa = Math.floor(ms / 3600000)
        return (sa > 0 ? sa + ":" : "") + iki(d) + ":" + iki(s) + "," + iki(cs)
    }
    function sureYazi(ms) {
        var t = Math.max(0, Math.ceil(ms / 1000)), sa = Math.floor(t / 3600), d = Math.floor(t / 60) % 60, s = t % 60
        return (sa > 0 ? sa + ":" + iki(d) : d) + ":" + iki(s)
    }

    Rectangle {
        anchors.fill: parent
        color: Tema.zemin

        // ── Sekmeler ──
        Rectangle {
            id: sekmeler
            anchors { top: parent.top; topMargin: 18; horizontalCenter: parent.horizontalCenter }
            width: Math.min(parent.width - 40, 360); height: 38; radius: 10
            color: Tema.uzerinde
            Rectangle {
                width: parent.width / 2 - 4; height: parent.height - 4; y: 2; radius: 8
                x: p.sekme === "kronometre" ? 2 : parent.width / 2 + 2
                color: Tema.koyu ? "#5A5A5E" : "white"
                Behavior on x { NumberAnimation { duration: Tema.sure(200); easing.type: Easing.OutCubic } }
            }
            Row {
                anchors.fill: parent
                Repeater {
                    model: [{ k: "kronometre", a: "Kronometre" }, { k: "zamanlayici", a: "Zamanlayıcı" }]
                    Item {
                        required property var modelData
                        width: sekmeler.width / 2; height: sekmeler.height
                        Text { anchors.centerIn: parent; text: modelData.a; color: Tema.metin; font.family: Tema.yazi
                               font.pixelSize: 15; font.weight: p.sekme === modelData.k ? Font.DemiBold : Font.Normal }
                        MouseArea { anchors.fill: parent; onClicked: p.sekme = modelData.k }
                    }
                }
            }
        }

        // Yuvarlak düğme (iOS Saat gibi: dolgu rengi + iç halka)
        component Yuvarlak: Item {
            id: y
            property string yazi
            property color renk: "#333333"
            property color yaziRenk: "white"
            property bool etkin: true
            signal tik()
            width: 86; height: 86
            opacity: etkin ? 1 : 0.45
            Rectangle { anchors.fill: parent; radius: width / 2; color: Qt.rgba(y.renk.r, y.renk.g, y.renk.b, 0.32) }
            Rectangle { anchors.fill: parent; anchors.margins: 4; radius: width / 2; color: "transparent"
                        border.width: 2; border.color: Tema.zemin }
            Rectangle { anchors.fill: parent; radius: width / 2; color: "white"; opacity: ma.pressed ? 0.12 : 0 }
            Text { anchors.centerIn: parent; text: y.yazi; color: y.yaziRenk; font.family: Tema.yazi; font.pixelSize: 17; font.weight: Font.Medium }
            MouseArea { id: ma; anchors.fill: parent; enabled: y.etkin; onClicked: y.tik() }
        }

        // ══ Kronometre ══
        Item {
            id: kr
            visible: p.sekme === "kronometre"
            anchors { top: sekmeler.bottom; left: parent.left; right: parent.right; bottom: parent.bottom; margins: 20 }
            readonly property var k: Saat.kronometre
            readonly property bool calisiyor: (k.basla || 0) > 0
            readonly property var turlar: k.turlar || []
            readonly property real gecen: (k.birikmis || 0) + (calisiyor ? p.simdi - k.basla : 0)
            readonly property real turToplam: turlar.reduce(function (a, b) { return a + b }, 0)
            readonly property real enIyi: turlar.length > 1 ? Math.min.apply(null, turlar) : -1
            readonly property real enKotu: turlar.length > 1 ? Math.max.apply(null, turlar) : -1
            function kaydet(d) { Saat.kronometreKaydet(Object.assign({ basla: k.basla || 0, birikmis: k.birikmis || 0, turlar: turlar }, d)) }
            function basla() { p.simdi = Date.now(); kaydet({ basla: Date.now() }) }
            function durdur() { kaydet({ basla: 0, birikmis: gecen }) }
            function tur() { kaydet({ turlar: turlar.concat([gecen - turToplam]) }) }
            function sifirla() { kaydet({ basla: 0, birikmis: 0, turlar: [] }) }

            Text {
                id: kronoSaat
                anchors { top: parent.top; topMargin: parent.height * 0.08; horizontalCenter: parent.horizontalCenter }
                text: p.kronoYazi(kr.gecen)
                color: Tema.metin; font.family: Tema.yazi; font.weight: Font.Light
                font.pixelSize: Math.min(kr.width / 5.2, 110); font.features: { "tnum": 1 }
            }
            Item {
                id: krDugmeler
                anchors { top: kronoSaat.bottom; topMargin: 24; left: parent.left; right: parent.right }
                height: 86
                Yuvarlak {
                    anchors.left: parent.left; anchors.leftMargin: Math.max(0, parent.width / 2 - 220)
                    yazi: kr.calisiyor || kr.gecen === 0 ? "Tur" : "Sıfırla"
                    renk: "#8E8E93"; yaziRenk: Tema.metin
                    etkin: kr.calisiyor || kr.gecen > 0
                    onTik: kr.calisiyor ? kr.tur() : kr.sifirla()
                }
                Yuvarlak {
                    anchors.right: parent.right; anchors.rightMargin: Math.max(0, parent.width / 2 - 220)
                    yazi: kr.calisiyor ? "Durdur" : "Başlat"
                    renk: kr.calisiyor ? "#FF453A" : "#30D158"; yaziRenk: kr.calisiyor ? "#FF6961" : "#30D158"
                    onTik: kr.calisiyor ? kr.durdur() : kr.basla()
                }
            }
            ListView {
                anchors { top: krDugmeler.bottom; topMargin: 18; bottom: parent.bottom; horizontalCenter: parent.horizontalCenter }
                width: Math.min(parent.width, 480)
                clip: true
                model: kr.gecen > 0 ? kr.turlar.length + 1 : 0
                delegate: Item {
                    required property int index
                    // En üstte süren tur, altında biten turlar (yeniden eskiye)
                    readonly property bool suren: index === 0
                    readonly property int no: kr.turlar.length - index + 1
                    readonly property real ms: suren ? kr.gecen - kr.turToplam : kr.turlar[kr.turlar.length - index]
                    readonly property color renk: suren ? Tema.metin : ms === kr.enIyi ? "#30D158" : ms === kr.enKotu ? "#FF453A" : Tema.metin
                    width: ListView.view.width; height: 48
                    Rectangle { anchors.top: parent.top; width: parent.width; height: 1; color: Tema.cizgi }
                    Text { anchors.verticalCenter: parent.verticalCenter; text: "Tur " + parent.no; color: parent.renk; font.family: Tema.yazi; font.pixelSize: 16 }
                    Text { anchors.verticalCenter: parent.verticalCenter; anchors.right: parent.right; text: p.kronoYazi(parent.ms)
                           color: parent.renk; font.family: Tema.yazi; font.pixelSize: 16; font.features: { "tnum": 1 } }
                }
            }
        }

        // ══ Zamanlayıcı ══
        Item {
            id: zm
            visible: p.sekme === "zamanlayici"
            anchors { top: sekmeler.bottom; left: parent.left; right: parent.right; bottom: parent.bottom; margins: 20 }
            readonly property var zd: Saat.zamanlayici
            readonly property bool calisiyor: (zd.bitis || 0) > p.simdi
            readonly property bool duraklatildi: (zd.kalan || 0) > 0
            readonly property bool kurulu: calisiyor || duraklatildi
            readonly property real kalan: calisiyor ? zd.bitis - p.simdi : (zd.kalan || 0)
            readonly property real sure: zd.sure || 1
            readonly property real secilen: (saCark.tb.currentIndex * 3600 + dkCark.tb.currentIndex * 60 + snCark.tb.currentIndex) * 1000
            Component.onCompleted: {
                // Son kullanılan süre seçili gelsin (yoksa 5 dk)
                var t = Math.round((zd.sure || 300000) / 1000)
                saCark.tb.currentIndex = Math.floor(t / 3600); dkCark.tb.currentIndex = Math.floor(t / 60) % 60; snCark.tb.currentIndex = t % 60
            }
            readonly property real cap: Math.min(width - 40, height - 150, 380)

            // Süre seçici: saat / dakika / saniye çarkları
            component Cark: Row {
                id: ck
                property alias tb: t
                property alias adet: t.model
                property string ad
                property real boy: 260
                spacing: 4
                C.Tumbler {
                    id: t
                    visibleItemCount: 5
                    width: 74; height: ck.boy
                    delegate: Text {
                        required property int index
                        text: index
                        horizontalAlignment: Text.AlignRight; verticalAlignment: Text.AlignVCenter
                        color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 26; font.features: { "tnum": 1 }
                        opacity: 1.0 - Math.abs(C.Tumbler.displacement) / (t.visibleItemCount / 2)
                    }
                }
                Text { anchors.verticalCenter: parent.verticalCenter; text: parent.ad; color: Tema.metin; width: 40
                       font.family: Tema.yazi; font.pixelSize: 18; font.weight: Font.DemiBold }
            }
            Rectangle {
                visible: !zm.kurulu
                anchors { horizontalCenter: parent.horizontalCenter; verticalCenter: halka.verticalCenter }
                width: carklar.width + 24; height: Math.min(zm.cap, 260) / 5; radius: 9; color: Tema.uzerinde
            }
            Row {
                id: carklar
                visible: !zm.kurulu
                anchors { horizontalCenter: parent.horizontalCenter; verticalCenter: halka.verticalCenter }
                spacing: 6
                Cark { id: saCark; adet: 24; ad: "sa"; boy: Math.min(zm.cap, 260) }
                Cark { id: dkCark; adet: 60; ad: "dk"; boy: Math.min(zm.cap, 260) }
                Cark { id: snCark; adet: 60; ad: "sn"; boy: Math.min(zm.cap, 260) }
            }

            // Geri sayım halkası
            Item {
                id: halka
                anchors { top: parent.top; topMargin: 10; horizontalCenter: parent.horizontalCenter }
                width: zm.cap; height: zm.cap
                Shape {
                    visible: zm.kurulu
                    anchors.fill: parent
                    preferredRendererType: Shape.CurveRenderer
                    ShapePath {
                        strokeColor: Tema.uzerinde; strokeWidth: 8; fillColor: "transparent"
                        PathAngleArc { centerX: halka.width / 2; centerY: halka.height / 2; radiusX: halka.width / 2 - 6; radiusY: radiusX; startAngle: 0; sweepAngle: 360 }
                    }
                    ShapePath {
                        strokeColor: "#FF9F0A"; strokeWidth: 8; fillColor: "transparent"; capStyle: ShapePath.RoundCap
                        PathAngleArc { centerX: halka.width / 2; centerY: halka.height / 2; radiusX: halka.width / 2 - 6; radiusY: radiusX
                                       startAngle: -90; sweepAngle: 360 * Math.max(0, Math.min(1, zm.kalan / zm.sure)) }
                    }
                }
                Column {
                    visible: zm.kurulu
                    anchors.centerIn: parent
                    spacing: 6
                    Text { anchors.horizontalCenter: parent.horizontalCenter; text: p.sureYazi(zm.kalan); color: Tema.metin
                           font.family: Tema.yazi; font.weight: Font.Light; font.pixelSize: halka.width * (zm.kalan >= 3600000 ? 0.17 : 0.22)
                           font.features: { "tnum": 1 } }
                    Row {
                        anchors.horizontalCenter: parent.horizontalCenter
                        spacing: 6
                        opacity: zm.calisiyor ? 1 : 0.4
                        Simge { kod: 0xF009A; boyut: 18; color: Tema.metin2; anchors.verticalCenter: parent.verticalCenter }
                        Text { text: Qt.formatTime(new Date(zm.calisiyor ? zm.zd.bitis : p.simdi + zm.kalan), "HH:mm"); color: Tema.metin2
                               font.family: Tema.yazi; font.pixelSize: 18; font.features: { "tnum": 1 } }
                    }
                }
            }
            Item {
                anchors { top: halka.bottom; topMargin: 20; left: parent.left; right: parent.right }
                height: 86
                Yuvarlak {
                    anchors.left: parent.left; anchors.leftMargin: Math.max(0, parent.width / 2 - 220)
                    yazi: "İptal"; renk: "#8E8E93"; yaziRenk: Tema.metin
                    etkin: zm.kurulu
                    onTik: Saat.zamanlayiciIptal()
                }
                Yuvarlak {
                    anchors.right: parent.right; anchors.rightMargin: Math.max(0, parent.width / 2 - 220)
                    yazi: zm.calisiyor ? "Duraklat" : zm.duraklatildi ? "Devam" : "Başlat"
                    renk: zm.calisiyor ? "#FF9F0A" : "#30D158"; yaziRenk: zm.calisiyor ? "#FF9F0A" : "#30D158"
                    etkin: zm.kurulu || zm.secilen > 0
                    onTik: {
                        if (zm.calisiyor) Saat.zamanlayiciDuraklat()
                        else if (zm.duraklatildi) Saat.zamanlayiciDevam()
                        else { p.simdi = Date.now(); Saat.zamanlayiciBasla(zm.secilen) }
                    }
                }
            }
            Text {
                id: hataYazi
                anchors { bottom: parent.bottom; horizontalCenter: parent.horizontalCenter }
                color: Tema.kirmizi; font.family: Tema.yazi; font.pixelSize: 14
                Connections { target: Saat; function onHata(m) { hataYazi.text = m } }
            }
        }
    }
}
