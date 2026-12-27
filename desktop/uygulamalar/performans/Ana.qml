import QtQuick
import QtQuick.Shapes
import Angora

// Performans: canlı sıcaklık / kullanım / fan, güç modu kartları (Sessiz · Dengeli · Performans · Turbo), fanlar,
// pil şarj sınırı, oyun hızlandırıcı. Veriler 'Performans' arka ucundan (angora/performans_arka.py); yalnız bu
// bilgisayarda gerçekten olan parçalar görünür. Oyun bilgisayarında (Nitro, ROG, Legion… ya da ayrı ekran kartı)
// göstergeli tam görünüm, diğerlerinde sade görünüm. Üreticinin performans tuşu bu pencereyi açar; pencere öndeyken
// basılınca sıradaki moda geçer (kabuk küçük bir gösterge çıkarır).
Pencere {
    id: p
    title: "Performans"
    width: 920; height: 700
    minimumWidth: 640; minimumHeight: 480

    readonly property var d: Performans.donanim
    readonly property var c: Performans.canli
    readonly property bool oyun: d.oyun === true
    readonly property var secim: c.secim || ({})
    readonly property var kartlar: d.kartlar || []
    readonly property string etkinKart: c.kart || ""
    readonly property bool otomatik: secim.profil === "otomatik"
    readonly property var cpu: c.cpu || ({})
    readonly property var gpular: c.gpular || []
    readonly property var fanlar: c.fanlar || []
    readonly property var hiz: c.hizlandirici || ({})
    readonly property var zamanlayicilar: d.zamanlayicilar || []
    property string bekleyen: ""                // tıklanan, yardımcının uyguladığı seçim (kart üzerinde nabız)

    altBaslik: d.ad ? d.ad + (oyun ? " · Oyun bilgisayarı" : "") : ""

    readonly property var renkler: ({ sessiz: "#64D2FF", dengeli: "#30D158", performans: "#FF9F0A", turbo: "#FF453A", otomatik: Tema.vurgu })
    readonly property var simgeler: ({ sessiz: 0xF032A, dengeli: 0xF05D1, performans: 0xF04C5, turbo: 0xF14DE, otomatik: 0xF0068 })
    readonly property color modRengi: renkler[etkinKart] || Tema.vurgu
    readonly property string modAdi: {
        for (var i = 0; i < kartlar.length; i++) if (kartlar[i].k === etkinKart) return kartlar[i].ad
        return ""
    }

    function ondalik(v, b) { return Number(v).toFixed(b).replace(".", ",") }
    function binlik(n) { return Math.round(n).toLocaleString(Qt.locale("tr_TR"), "f", 0) }
    function ghz(mhz) { return mhz > 0 ? ondalik(mhz / 1000, 1) + " GHz" : "" }
    function sicaklikRengi(t) { return t < 0 ? Tema.gri : t <= 60 ? "#30D158" : t <= 80 ? "#FF9F0A" : "#FF453A" }

    Connections {
        target: typeof Uyg !== "undefined" ? Uyg : null
        ignoreUnknownSignals: true
        function onIstendi(a) { if (a.indexOf("--sonraki") >= 0) Performans.sonrakiMod() }
    }
    Connections {
        target: Performans
        function onHata(baslik, ayrinti) { iletisim.bilgi(baslik, ayrinti) }
        function onMesgulChanged() { if (Performans.mesgul === "") { p.bekleyen = ""; hizBekle.restart() } }
    }
    // Hızlandırıcı açıldıktan sonra zamanlayıcının çekirdeğe bağlanması bir iki saniye sürer: o arada "açılamadı" denmez
    Timer { id: hizBekle; interval: 4000 }

    function profilSec(k) {
        if (Performans.mesgul !== "") return
        p.bekleyen = k
        Performans.profilSec(k)
    }

    menuler: [{ baslik: "Mod", ogeler: [{ yazi: "Otomatik", tik: p.otomatik, eylem: function () { p.profilSec("otomatik") } }, { ayrac: true }]
        .concat(p.kartlar.map(function (k) { return { yazi: k.ad, tik: !p.otomatik && p.secim.profil === k.k, eylem: function () { p.profilSec(k.k) } } }))
        .concat([{ ayrac: true }, { yazi: "Sıradaki Mod", kisayol: "Ctrl+M", devre: p.kartlar.length < 2, eylem: function () { Performans.sonrakiMod() } }]) }]
    Shortcut { sequence: "Ctrl+M"; onActivated: Performans.sonrakiMod() }

    // Sağ üst: güç kaynağı
    araclar: [
        Rectangle {
            visible: p.d.pilVar === true
            anchors.verticalCenter: parent.verticalCenter
            height: 26; radius: 13; width: guc.implicitWidth + 22
            color: Tema.saydam(p.c.prizde ? Tema.yesil : Tema.turuncu, 0.16)
            Accessible.role: Accessible.StaticText
            Accessible.name: p.c.prizde ? "Prize takılı" : "Pille çalışıyor"
            Row {
                id: guc
                anchors.centerIn: parent; spacing: 6
                Simge { kod: p.c.prizde ? 0xF06A5 : Tema.i.pil; boyut: 14; color: p.c.prizde ? Tema.yesil : Tema.turuncu; anchors.verticalCenter: parent.verticalCenter }
                Text { text: p.c.prizde ? "Prize takılı" : "Pilde"; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: Tema.yz(12); anchors.verticalCenter: parent.verticalCenter }
            }
        }
    ]

    // ── Bileşenler ─────────────────────────────────────────────
    // Dairesel gösterge: dış yay sıcaklık (25–100 °C), iç ince yay kullanım. Sıcaklık yoksa dış yay kullanımı gösterir.
    component Gosterge: Item {
        id: g
        property string baslik
        property real sicaklik: -1
        property real kullanim: -1
        property string alt: ""
        property bool uyku: false
        property bool sistemSicakligi: false
        readonly property bool sicaklikVar: sicaklik >= 0
        readonly property real oran: uyku ? 0 : sicaklikVar ? Math.max(0, Math.min(1, (sicaklik - 25) / 75)) : kullanim >= 0 ? kullanim / 100 : 0
        readonly property real icOran: uyku || !sicaklikVar || kullanim < 0 ? 0 : kullanim / 100
        property real _oran: oran
        property real _ic: icOran
        Behavior on _oran { NumberAnimation { duration: Tema.sure(700); easing.type: Easing.OutCubic } }
        Behavior on _ic { NumberAnimation { duration: Tema.sure(700); easing.type: Easing.OutCubic } }
        property color renk: uyku ? Tema.gri : sicaklikVar ? p.sicaklikRengi(sicaklik) : "#64D2FF"
        Behavior on renk { ColorAnimation { duration: Tema.sure(500) } }
        width: 196; height: 214
        Accessible.role: Accessible.StaticText
        Accessible.name: baslik + ": " + (uyku ? "uykuda" : (sicaklikVar ? Math.round(sicaklik) + " derece" : "")
                         + (kullanim >= 0 ? ", kullanım yüzde " + Math.round(kullanim) : ""))

        Item {
            id: halka
            width: 180; height: 180; anchors.horizontalCenter: parent.horizontalCenter
            readonly property real r: 78
            // Ölçek çizgileri (270°, 10°'de bir)
            Repeater {
                model: 28
                Rectangle {
                    required property int index
                    readonly property real aci: 135 + index * 10
                    readonly property bool dolu: index / 27 <= g._oran && g._oran > 0
                    width: 2; height: index % 3 === 0 ? 7 : 4; radius: 1
                    x: halka.width / 2 - 1 + (halka.r + 12) * Math.cos(aci * Math.PI / 180)
                    y: halka.height / 2 - height / 2 + (halka.r + 12) * Math.sin(aci * Math.PI / 180)
                    rotation: aci + 90
                    color: dolu ? g.renk : "#33FFFFFF"
                    Behavior on color { ColorAnimation { duration: Tema.sure(250) } }
                }
            }
            Shape {
                anchors.fill: parent
                preferredRendererType: Shape.CurveRenderer
                ShapePath {
                    fillColor: "transparent"; strokeColor: "#1FFFFFFF"; strokeWidth: 10; capStyle: ShapePath.RoundCap
                    PathAngleArc { centerX: 90; centerY: 90; radiusX: halka.r; radiusY: halka.r; startAngle: 135; sweepAngle: 270 }
                }
                ShapePath {
                    fillColor: "transparent"; strokeWidth: 10; capStyle: ShapePath.RoundCap
                    strokeColor: g._oran > 0.004 ? g.renk : "transparent"
                    PathAngleArc { centerX: 90; centerY: 90; radiusX: halka.r; radiusY: halka.r; startAngle: 135; sweepAngle: 270 * g._oran }
                }
                ShapePath {
                    fillColor: "transparent"; strokeColor: g.icOran >= 0 && g.sicaklikVar && g.kullanim >= 0 ? "#14FFFFFF" : "transparent"
                    strokeWidth: 4; capStyle: ShapePath.RoundCap
                    PathAngleArc { centerX: 90; centerY: 90; radiusX: halka.r - 15; radiusY: halka.r - 15; startAngle: 135; sweepAngle: 270 }
                }
                ShapePath {
                    fillColor: "transparent"; strokeWidth: 4; capStyle: ShapePath.RoundCap
                    strokeColor: g._ic > 0.004 ? "#D9FFFFFF" : "transparent"
                    PathAngleArc { centerX: 90; centerY: 90; radiusX: halka.r - 15; radiusY: halka.r - 15; startAngle: 135; sweepAngle: 270 * g._ic }
                }
            }
            Column {
                anchors.centerIn: parent; anchors.verticalCenterOffset: -2
                spacing: 0
                Simge { visible: g.uyku; kod: Tema.i.ay; boyut: 30; color: "#AEAEB2"; anchors.horizontalCenter: parent.horizontalCenter }
                Text {
                    visible: !g.uyku
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: g.sicaklikVar ? Math.round(g.sicaklik) + "°" : g.kullanim >= 0 ? "%" + Math.round(g.kullanim) : "—"
                    color: "white"; font.family: Tema.yazi; font.pixelSize: 44; font.weight: Font.Bold
                    font.features: { "tnum": 1 }
                }
                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: g.uyku ? "Uykuda" : g.sicaklikVar ? (g.sistemSicakligi ? "sistem" : "sıcaklık") : "kullanım"
                    color: "#A1A1A6"; font.family: Tema.yazi; font.pixelSize: Tema.yz(11)
                }
            }
        }
        Column {
            anchors.top: halka.bottom; anchors.topMargin: -14; anchors.horizontalCenter: parent.horizontalCenter
            spacing: 2
            Text { anchors.horizontalCenter: parent.horizontalCenter; text: g.baslik; color: "white"; font.family: Tema.yazi; font.pixelSize: Tema.yz(14); font.weight: Font.DemiBold }
            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                width: Math.min(implicitWidth, g.width); elide: Text.ElideRight
                text: g.alt; visible: text !== ""
                color: "#A1A1A6"; font.family: Tema.yazi; font.pixelSize: Tema.yz(11); font.features: { "tnum": 1 }
            }
        }
    }

    // Fan: dönüş hızı devirle orantılı (pencere öndeyken; Hareketi azalt açıkken durur)
    component FanKutu: Rectangle {
        id: fk
        property string ad
        property int rpm: 0
        property bool koyuZemin: true
        width: 190; height: 58; radius: 14
        color: koyuZemin ? "#14FFFFFF" : Tema.yuzey
        border.color: koyuZemin ? "#1AFFFFFF" : Tema.cizgi
        Accessible.role: Accessible.StaticText
        Accessible.name: ad + ": " + (rpm > 0 ? p.binlik(rpm) + " devir bölü dakika" : "duruyor")
        Simge {
            id: pervane
            x: 14; anchors.verticalCenter: parent.verticalCenter
            kod: 0xF0210; boyut: 28
            color: fk.rpm > 0 ? (fk.koyuZemin ? "white" : Tema.metin) : Tema.gri
        }
        FrameAnimation {
            running: fk.rpm > 0 && p.active && fk.visible && !Tema.azHareket
            onTriggered: pervane.rotation = (pervane.rotation + frameTime * Math.min(900, fk.rpm * 0.15)) % 360
        }
        Column {
            x: 54; anchors.verticalCenter: parent.verticalCenter
            Text { text: fk.ad; color: fk.koyuZemin ? "#A1A1A6" : Tema.metin2; font.family: Tema.yazi; font.pixelSize: Tema.yz(11) }
            Text {
                text: fk.rpm > 0 ? p.binlik(fk.rpm) + " dev/dk" : "Duruyor"
                color: fk.koyuZemin ? "white" : Tema.metin; font.family: Tema.yazi; font.pixelSize: Tema.yz(15); font.weight: Font.DemiBold
                font.features: { "tnum": 1 }
            }
        }
    }

    // Mod kartı (Otomatik ve var olan modlar)
    component ModKarti: Rectangle {
        id: mk
        property string k
        property string ad
        property string aciklama
        property string uyari: ""
        readonly property bool secili: k === "otomatik" ? p.otomatik : (!p.otomatik && p.secim.profil === k)
        readonly property bool simdi: k !== "otomatik" && p.etkinKart === k
        readonly property color renk: p.renkler[k] || Tema.vurgu
        signal secildi
        height: 128; radius: 16
        color: secili ? Tema.saydam(renk, Tema.koyu ? 0.16 : 0.12) : (fa.containsMouse ? Tema.uzerinde : Tema.yuzey)
        border.width: secili ? 2 : 1
        border.color: secili ? renk : Tema.cizgi
        Behavior on color { ColorAnimation { duration: Tema.sure(180) } }
        activeFocusOnTab: true
        Accessible.role: Accessible.RadioButton
        Accessible.name: ad
        Accessible.description: aciklama + (simdi ? ". Şu an bu modda" : "")
        Accessible.checkable: true
        Accessible.checked: secili
        Accessible.onPressAction: mk.secildi()
        Keys.onSpacePressed: (e) => { if (!e.isAutoRepeat) mk.secildi() }
        Keys.onReturnPressed: mk.secildi()
        Keys.onEnterPressed: mk.secildi()
        OdakHalkasi { }
        MouseArea { id: fa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: mk.secildi() }
        // Uygulanırken hafif nabız
        SequentialAnimation on opacity {
            running: p.bekleyen === mk.k && Performans.mesgul !== ""
            loops: Animation.Infinite
            NumberAnimation { to: 0.6; duration: 420; easing.type: Easing.InOutSine }
            NumberAnimation { to: 1; duration: 420; easing.type: Easing.InOutSine }
            onRunningChanged: if (!running) mk.opacity = 1
        }
        Column {
            x: 14; y: 14; width: parent.width - 28; spacing: 8
            Item {
                width: parent.width; height: 32
                Rectangle {
                    width: 32; height: 32; radius: 16
                    color: mk.secili || mk.simdi ? mk.renk : Tema.saydam(mk.renk, 0.18)
                    Behavior on color { ColorAnimation { duration: Tema.sure(180) } }
                    Simge { anchors.centerIn: parent; kod: p.simgeler[mk.k] || 0; boyut: 18; color: mk.secili || mk.simdi ? "white" : mk.renk }
                }
                Rectangle {
                    visible: mk.simdi
                    anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                    height: 20; radius: 10; width: simdiYazi.implicitWidth + 16
                    color: Tema.saydam(mk.renk, 0.22)
                    Text { id: simdiYazi; anchors.centerIn: parent; text: "Şu an"; color: mk.renk; font.family: Tema.yazi; font.pixelSize: Tema.yz(10); font.weight: Font.DemiBold }
                }
            }
            Text { text: mk.ad; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: Tema.yz(15); font.weight: Font.DemiBold }
            Text {
                width: parent.width; wrapMode: Text.WordWrap; maximumLineCount: 2; elide: Text.ElideRight
                text: mk.uyari !== "" ? mk.uyari : mk.aciklama
                color: mk.uyari !== "" ? Tema.turuncu : Tema.metin2; font.family: Tema.yazi; font.pixelSize: Tema.yz(11)
            }
        }
    }

    // ── İçerik ─────────────────────────────────────────────────
    Kaydirma {
        id: kay
        anchors.fill: parent
        bosluk: 22

        Column {
            width: parent.width
            spacing: 22

            // Oyun görünümü: koyu panelde göstergeler ve fanlar
            Rectangle {
                id: panel
                visible: p.oyun
                width: parent.width; height: panelIc.height + 40
                radius: 20
                gradient: Gradient {
                    GradientStop { position: 0; color: "#1B1B20" }
                    GradientStop { position: 1; color: "#0C0C0F" }
                }
                border.color: "#26FFFFFF"
                // Etkin modun renginde yumuşak ışıma
                Rectangle {
                    anchors.fill: parent; radius: parent.radius
                    gradient: Gradient {
                        GradientStop { position: 0; color: Tema.saydam(p.modRengi, 0.20) }
                        GradientStop { position: 0.55; color: "transparent" }
                    }
                }
                Column {
                    id: panelIc
                    x: 20; y: 20; width: parent.width - 40
                    spacing: 18
                    Item {
                        width: parent.width; height: 24
                        Row {
                            spacing: 8; anchors.verticalCenter: parent.verticalCenter
                            Simge { kod: 0xF0297; boyut: 18; color: p.modRengi; anchors.verticalCenter: parent.verticalCenter }
                            Text { text: p.d.ad || "Bu bilgisayar"; color: "white"; font.family: Tema.yazi; font.pixelSize: Tema.yz(15); font.weight: Font.DemiBold
                                   anchors.verticalCenter: parent.verticalCenter }
                        }
                        Row {
                            visible: p.modAdi !== ""
                            anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; spacing: 7
                            Rectangle { width: 8; height: 8; radius: 4; color: p.modRengi; anchors.verticalCenter: parent.verticalCenter
                                        Behavior on color { ColorAnimation { duration: Tema.sure(300) } } }
                            Text { text: p.modAdi + (p.otomatik ? " · Otomatik" : ""); color: "#D1D1D6"; font.family: Tema.yazi; font.pixelSize: Tema.yz(12)
                                   anchors.verticalCenter: parent.verticalCenter }
                        }
                    }
                    Row {
                        anchors.horizontalCenter: parent.horizontalCenter
                        spacing: Math.max(16, Math.min(64, (panelIc.width - (1 + p.gpular.length) * 196) / Math.max(1, p.gpular.length)))
                        Gosterge {
                            baslik: "İşlemci"
                            sicaklik: p.cpu.sicaklik === undefined ? -1 : p.cpu.sicaklik
                            sistemSicakligi: p.cpu.kaynak === "sistem"
                            kullanim: p.cpu.kullanim === undefined ? -1 : p.cpu.kullanim
                            alt: [p.cpu.kullanim >= 0 && p.cpu.sicaklik >= 0 ? "Kullanım %" + Math.round(p.cpu.kullanim) : "", p.ghz(p.cpu.frekans || 0)]
                                 .filter(function (x) { return x !== "" }).join(" · ")
                        }
                        Repeater {
                            model: p.gpular
                            Gosterge {
                                required property var modelData
                                baslik: modelData.ayri ? "Ekran kartı" : "Dahili ekran kartı"
                                sicaklik: modelData.sicaklik
                                kullanim: modelData.kullanim
                                uyku: modelData.uyku === true
                                alt: modelData.uyku ? "Kullanılmadığı için kapalı" :
                                     [modelData.kullanim >= 0 && modelData.sicaklik >= 0 ? "Kullanım %" + Math.round(modelData.kullanim) : "",
                                      modelData.saat > 0 ? p.ondalik(modelData.saat / 1000, 1) + " GHz" : ""].filter(function (x) { return x !== "" }).join(" · ")
                                ToolTipAlani { metin: modelData.isim }
                            }
                        }
                    }
                    Flow {
                        visible: p.fanlar.length > 0
                        width: parent.width; spacing: 12
                        Repeater {
                            model: p.fanlar
                            FanKutu {
                                required property var modelData
                                ad: modelData.ad; rpm: modelData.rpm
                                width: Math.max(170, (panelIc.width - 12 * (Math.min(4, p.fanlar.length) - 1)) / Math.min(4, p.fanlar.length))
                            }
                        }
                    }
                }
            }

            // Sade görünüm: tek satırda canlı değerler (yalnız okunabilenler)
            Flow {
                visible: !p.oyun && (p.cpu.sicaklik >= 0 || p.cpu.kullanim >= 0 || p.fanlar.length > 0)
                width: parent.width; spacing: 12
                Rectangle {
                    width: 220; height: 58; radius: 14; color: Tema.yuzey; border.color: Tema.cizgi
                    Accessible.role: Accessible.StaticText
                    Accessible.name: "İşlemci: " + (p.cpu.sicaklik >= 0 ? Math.round(p.cpu.sicaklik) + " derece, " : "") + "kullanım yüzde " + Math.round(Math.max(0, p.cpu.kullanim || 0))
                    Simge { x: 14; anchors.verticalCenter: parent.verticalCenter; kod: 0xF0EE0; boyut: 26; color: p.sicaklikRengi(p.cpu.sicaklik >= 0 ? p.cpu.sicaklik : -1) }
                    Column {
                        x: 52; anchors.verticalCenter: parent.verticalCenter
                        Text { text: "İşlemci"; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: Tema.yz(11) }
                        Text {
                            text: [p.cpu.sicaklik >= 0 ? Math.round(p.cpu.sicaklik) + "°" : "", p.cpu.kullanim >= 0 ? "%" + Math.round(p.cpu.kullanim) : ""]
                                  .filter(function (x) { return x !== "" }).join("  ·  ")
                            color: Tema.metin; font.family: Tema.yazi; font.pixelSize: Tema.yz(15); font.weight: Font.DemiBold; font.features: { "tnum": 1 }
                        }
                    }
                }
                Repeater {
                    model: p.fanlar
                    FanKutu { required property var modelData; ad: modelData.ad; rpm: modelData.rpm; koyuZemin: false }
                }
            }

            // Güç modu kartları
            Column {
                visible: p.kartlar.length > 0
                width: parent.width; spacing: 10
                Item {
                    width: parent.width; height: 20
                    Text { text: "Güç modu"; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: Tema.yz(15); font.weight: Font.DemiBold
                           Accessible.role: Accessible.Heading; Accessible.name: text }
                    Text {
                        anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                        visible: p.kartlar.length > 0 && p.kartlar.every(function (k) { return k.yalnizIslemci })
                        text: "Bu bilgisayarda yalnız işlemcinin hızı değişir"
                        color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: Tema.yz(11)
                    }
                }
                Flow {
                    id: kartAkis
                    width: parent.width; spacing: 12
                    readonly property int adet: p.kartlar.length + 1
                    readonly property real kartGenislik: Math.max(150, (width - spacing * (adet - 1)) / adet)
                    ModKarti {
                        width: kartAkis.kartGenislik
                        k: "otomatik"; ad: "Otomatik"
                        aciklama: p.oyun ? "Prize takılıyken Performans, pildeyken Dengeli" : "Bilgisayar kendisi ayarlar"
                        onSecildi: p.profilSec("otomatik")
                    }
                    Repeater {
                        model: p.kartlar
                        ModKarti {
                            required property var modelData
                            width: kartAkis.kartGenislik
                            k: modelData.k; ad: modelData.ad; aciklama: modelData.aciklama
                            uyari: modelData.k === "turbo" && p.d.pilVar === true && !p.c.prizde ? "Pilde kısa sürer; prize takmanız önerilir" : ""
                            onSecildi: p.profilSec(modelData.k)
                        }
                    }
                }
            }

            // Ayarlar: fan, oyun hızlandırıcı, pil
            Grup {
                visible: p.d.fanDenetimi === true
                baslik: "Fanlar"
                Satir {
                    baslik: "Fan hızı"
                    simge: 0xF0210; simgeRenk: "#5E5CE6"
                    cizgi: fanElleSatir.visible
                    aciklama: p.c.fanKipi === "maks" ? "Fanlar tam hızda: bilgisayar en serin kalır, ses artar"
                            : p.c.fanKipi === "elle" ? "Fanlar seçtiğiniz hızda sabit döner"
                            : p.c.fanKipi === "ozel" ? "Başka bir araçla elle ayarlanmış"
                            : "Bilgisayar ısındıkça fanlar kendiliğinden hızlanır"
                    Sekmeler {
                        id: fanSekme
                        ad: "Fan hızı"
                        readonly property var kipler: p.d.fanElle === true ? ["otomatik", "elle", "maks"] : ["otomatik", "maks"]
                        secenekler: p.d.fanElle === true ? ["Otomatik", "Elle", "En yüksek"] : ["Otomatik", "En yüksek"]
                        secili: kipler.indexOf(p.c.fanKipi)
                        onSecildi: (i) => {
                            var k = kipler[i]
                            Performans.fanSec(k === "elle" ? "elle:" + Math.max(p.d.fanEnAz, 50) : k)
                            fanSekme.secili = Qt.binding(function () { return kipler.indexOf(p.c.fanKipi) })
                        }
                    }
                }
                Satir {
                    id: fanElleSatir
                    visible: p.c.fanKipi === "elle"
                    baslik: "Sabit hız"
                    cizgi: false
                    aciklama: "%" + Math.round(fanKay.yuzde(fanKay.deger)) + " · oyunda ya da ağır işte Otomatik daha güvenlidir"
                    Kaydirici {
                        id: fanKay
                        ad: "Sabit fan hızı"
                        width: 220
                        function yuzde(d) { return p.d.fanEnAz + d * (100 - p.d.fanEnAz) }

                        // Canlı ölçüm, sürüklerken ve yeni hız uygulanana kadar kaydırıcıyı eski yerine çekmez
                        function esitle() {
                            if (basili || fanYaz.running || Performans.mesgul !== "" || p.c.fanKipi !== "elle") return
                            deger = Math.max(0, Math.min(1, (p.c.fanYuzde - p.d.fanEnAz) / (100 - p.d.fanEnAz)))
                        }
                        Component.onCompleted: esitle()
                        onBirakildi: fanYaz.restart()
                        Connections { target: Performans; function onCanliChanged() { fanKay.esitle() } }
                        // Tekerlek ve ok tuşları art arda gelir: yalnız son değer yazılır, süren işlem varsa beklenir
                        Timer {
                            id: fanYaz
                            interval: 250
                            onTriggered: {
                                if (p.c.fanKipi !== "elle") return
                                if (Performans.mesgul !== "") { restart(); return }
                                Performans.fanSec("elle:" + Math.round(fanKay.yuzde(fanKay.deger)))
                            }
                        }
                    }
                }
            }

            Grup {
                id: hizGrup
                visible: p.d.hizlandirici === true
                baslik: "Oyun hızlandırıcı"
                altyazi: "İşlemciyi oyunlara ve öndeki uygulamaya öncelik verecek biçimde yönetir; ağır yükte takılmalar azalır."
                readonly property bool acik: (p.hiz.calisan || "") !== ""
                readonly property string istenen: p.c.otoHizlandirici || ""
                readonly property bool olmadi: istenen !== "" && istenen !== "kapali" && !acik && Performans.mesgul === ""
                                               && !hizBekle.running && p.hiz.durum !== "enabling"
                Satir {
                    baslik: "Oyun hızlandırıcı"
                    simge: 0xF0297; simgeRenk: "#FF375F"
                    aciklama: hizGrup.acik ? "Açık" + (p.zamanlayicilar.length > 1 ? " · " + (p.hiz.calisan === "bpfland" ? "Günlük akıcılık" : "Oyun") : "")
                            : hizGrup.olmadi ? "Açılamadı: bu bilgisayarda şu an çalışmıyor" : "Kapalı"
                    Anahtar {
                        id: hizAnahtar
                        acik: hizGrup.acik
                        etkin: Performans.mesgul === ""
                        onDegisti: (a) => {
                            var s = p.secim.hizlandirici
                            Performans.hizlandiriciSec(a ? (p.zamanlayicilar.indexOf(s) >= 0 ? s : p.zamanlayicilar[0]) : "kapali")
                            hizAnahtar.acik = Qt.binding(function () { return hizGrup.acik })
                        }
                    }
                }
                Satir {
                    visible: hizGrup.acik && p.zamanlayicilar.length > 1
                    baslik: "Çalışma biçimi"
                    aciklama: p.hiz.calisan === "bpfland" ? "Masaüstü ve günlük işler akıcı kalır" : "Oyunda kare hızı dengeli kalır"
                    Sekmeler {
                        id: bicimSekme
                        ad: "Çalışma biçimi"
                        secenekler: ["Oyun", "Günlük akıcılık"]
                        secili: p.hiz.calisan === "bpfland" ? 1 : 0
                        onSecildi: (i) => {
                            Performans.hizlandiriciSec(i === 1 ? "bpfland" : "lavd")
                            bicimSekme.secili = Qt.binding(function () { return p.hiz.calisan === "bpfland" ? 1 : 0 })
                        }
                    }
                }
                Satir {
                    visible: p.oyun
                    baslik: "Prize takılınca kendiliğinden aç"
                    aciklama: "Pildeyken kapanır, pil uzun gider"
                    cizgi: false
                    Anahtar {
                        id: otoHiz
                        acik: p.secim.hizlandirici === "otomatik"
                        etkin: Performans.mesgul === ""
                        onDegisti: (a) => {
                            Performans.hizlandiriciSec(a ? "otomatik" : (p.hiz.calisan || "kapali"))
                            otoHiz.acik = Qt.binding(function () { return p.secim.hizlandirici === "otomatik" })
                        }
                    }
                }
            }

            Grup {
                visible: p.d.sarjSiniri === true
                baslik: "Pil"
                Satir {
                    baslik: "Pili korumak için %80'de dur"
                    simge: 0xF1211; simgeRenk: Tema.yesil
                    cizgi: false
                    aciklama: p.c.sarj > 0 && p.c.sarj !== 80 && p.c.sarj !== 100 ? "Şarj şu an %" + p.c.sarj + "'de duruyor"
                            : "Bilgisayar çoğunlukla prize takılıysa pilin ömrü uzar"
                    Anahtar {
                        id: sarjAnahtar
                        acik: p.c.sarj > 0 && p.c.sarj <= 80
                        etkin: Performans.mesgul === ""
                        onDegisti: (a) => {
                            Performans.sarjSec(a ? 80 : 100)
                            sarjAnahtar.acik = Qt.binding(function () { return p.c.sarj > 0 && p.c.sarj <= 80 })
                        }
                    }
                }
            }

            // Hiçbir ayar yapılamıyorsa: neden boş olduğunu söyle
            Text {
                visible: p.kartlar.length === 0 && p.d.fanDenetimi !== true && p.d.sarjSiniri !== true && p.d.hizlandirici !== true
                width: parent.width; wrapMode: Text.WordWrap; horizontalAlignment: Text.AlignHCenter
                text: "Bu bilgisayar güç modu, fan ya da şarj ayarı sunmuyor. Sıcaklık ve kullanım yukarıda canlı görünür."
                color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: Tema.yz(12)
            }
            Text {
                visible: p.d.tusVar === true && p.kartlar.length > 1
                width: parent.width; wrapMode: Text.WordWrap; horizontalAlignment: Text.AlignHCenter
                text: "Klavyenizdeki performans tuşu bu pencereyi açar; pencere açıkken basınca sıradaki moda geçer."
                color: Tema.metin3; font.family: Tema.yazi; font.pixelSize: Tema.yz(11)
            }
        }
    }

    // Göstergenin üzerine gelince kartın tam adı
    component ToolTipAlani: MouseArea {
        id: ia
        property string metin
        anchors.fill: parent
        hoverEnabled: true
        acceptedButtons: Qt.NoButton
        Rectangle {
            visible: ia.containsMouse && ia.metin !== ""
            x: (parent.width - width) / 2; y: 4
            width: ipucu.implicitWidth + 16; height: 24; radius: 6
            color: "#E6000000"; border.color: "#33FFFFFF"
            Text { id: ipucu; anchors.centerIn: parent; text: ia.metin; color: "white"; font.family: Tema.yazi; font.pixelSize: Tema.yz(11) }
        }
    }

    Iletisim { id: iletisim }
}
