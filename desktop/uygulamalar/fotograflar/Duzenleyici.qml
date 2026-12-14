import QtQuick
import QtQuick.Controls.Basic as C
import Angora

// Fotoğraf düzenleme (iPadOS Fotoğraflar "Düzenle"): Ayarla (otomatik + ışık/renk kaydırıcıları), Filtreler, Kırp
// (döndür, aynala, düzelt, oran). Yıkıcı değil: orijinal korunur, "Orijinale Dön" her zaman geri getirir.
// Ön izleme arka uçta küçültülmüş resim üzerinde gerçek işleme hattıyla çizilir (kaydedilecek sonucun aynısı);
// kaydırıcı sürüklenirken yalnız en son değer işlenir. Resme basılı tutunca orijinal görünür.
Rectangle {
    id: dz
    anchors.fill: parent
    z: 70
    visible: false
    color: "#0B0B0C"
    property var p: null
    property string yol: ""
    property var ayar: ({})
    property var otomatikAyar: ({})
    property var filtreler: []
    property string kip: "ayarla"
    property int sira: 0
    property bool duzenliydi: false
    property string ilkJson: ""
    property bool kaydediliyor: false
    property real kirpOran: 0               // 0: serbest, -1: orijinal oran, diğer: en/boy
    readonly property bool degisti: JSON.stringify(ayar) !== ilkJson
    readonly property bool genis: width >= 820
    readonly property bool otomatikAcik: { var o = otomatikAyar, a = ayar
        for (var k in o) if (Math.abs((a[k] || 0) - o[k]) > 0.001) return false
        return Object.keys(o).length > 0 }
    readonly property var kaydiricilar: [
        { ad: "pozlama", yazi: "Pozlama", kod: 0xF0E7A },
        { ad: "parlaklik", yazi: "Parlaklık", kod: Tema.i.parlak },
        { ad: "golgeler", yazi: "Gölgeler", kod: 0xF0F63 },
        { ad: "kontrast", yazi: "Kontrast", kod: 0xF0F63 },
        { ad: "doygunluk", yazi: "Doygunluk", kod: 0xF03D8 },
        { ad: "sicaklik", yazi: "Sıcaklık", kod: 0xF050F }
    ]
    readonly property var sifirAyar: ({ pozlama: 0, parlaklik: 0, golgeler: 0, kontrast: 0, doygunluk: 0, sicaklik: 0,
                                        filtre: "", aci: 0, duz: 0, kirp: [0, 0, 1, 1], ayna: false })

    function ac(y) {
        var r = Fotograflar.duzenBaslat(y)
        if (!r || !r.filtreler) return false
        yol = y
        var a = Object.assign({}, sifirAyar, r.ayar || {})
        ayar = a
        ilkJson = JSON.stringify(a)
        duzenliydi = Fotograflar.duzenliMi(y)
        otomatikAyar = r.otomatik || {}
        filtreler = r.filtreler
        kip = "ayarla"
        kaydediliyor = false
        visible = true
        istek()
        Fotograflar.filtreTemeli(a)
        return true
    }
    function kapat() { visible = false; yol = ""; imA.source = ""; imB.source = "" }
    function istek() { Fotograflar.onizle(ayar, kip === "kirp") }
    function ayarla(k, d) { var a = Object.assign({}, ayar); a[k] = d; ayar = a; istek() }
    function otomatikDegistir() {
        var a = Object.assign({}, ayar)
        for (var k in otomatikAyar) a[k] = otomatikAcik ? 0 : otomatikAyar[k]
        ayar = a; istek()
    }
    function dondur() {
        var a = Object.assign({}, ayar)
        a.aci = ((a.aci || 0) + 270) % 360            // sola 90°
        var k = a.kirp || [0, 0, 1, 1]
        a.kirp = [k[1], 1 - k[0] - k[2], k[3], k[2]]
        ayar = a; istek(); Fotograflar.filtreTemeli(a)
    }
    function aynala() {
        var a = Object.assign({}, ayar)
        a.ayna = !a.ayna
        var k = a.kirp || [0, 0, 1, 1]
        a.kirp = [1 - k[0] - k[2], k[1], k[2], k[3]]
        ayar = a; istek(); Fotograflar.filtreTemeli(a)
    }
    function kaydet() {
        if (!degisti) { kapat(); return }
        kaydediliyor = true
        Fotograflar.kaydet(ayar)
    }
    function vazgec() {
        if (!degisti) { kapat(); return }
        p.soru("Değişiklikler atılsın mı?", "Bu düzenlemede yaptıklarınız kaydedilmeyecek.", "Değişiklikleri At",
               function () { dz.kapat() }, { tehlike: true })
    }
    onKipChanged: if (visible) { istek(); if (kip !== "kirp") Fotograflar.filtreTemeli(ayar) }
    Connections {
        target: Fotograflar
        function onOnizlemeHazir(s) { if (dz.visible) dz.goster(s) }
        function onKaydedildi(y) { if (dz.visible && y === dz.yol && dz.kaydediliyor) { dz.kaydediliyor = false; dz.kapat() } }
        function onBildirim() { dz.kaydediliyor = false }
    }
    // Ön izleme: iki resim sırayla; yenisi hazır olunca değişir (yüklenirken boş kare görünmez)
    property bool _aGorunur: true
    function goster(s) {
        var hedef = _aGorunur ? imB : imA
        hedef.source = "image://foto/d/" + s
    }
    Keys.onEscapePressed: vazgec()
    Keys.onReturnPressed: kaydet()
    MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons; onWheel: (w) => w.accepted = true }

    // ── Üst çubuk ──────────────────────────────────────────────
    Item {
        id: ust
        width: parent.width; height: p && p.tabletKipi ? 60 : 54
        DragHandler { target: null; enabled: !(dz.p && dz.p.tabletKipi); onActiveChanged: if (active) dz.p.startSystemMove() }
        Text {
            x: 18; anchors.verticalCenter: parent.verticalCenter
            text: "Vazgeç"; color: "white"; font.family: Tema.yazi; font.pixelSize: 16
            MouseArea { anchors.fill: parent; anchors.margins: -10; onClicked: dz.vazgec() }
        }
        Row {
            anchors.centerIn: parent
            spacing: 6
            visible: !dz.genis
            Repeater {
                model: [["ayarla", 0xF062E, "Ayarla"], ["filtre", 0xF03D8, "Filtreler"], ["kirp", 0xF0696, "Kırp"]]
                Rectangle {
                    required property var modelData
                    width: 46; height: 40; radius: 10
                    color: dz.kip === modelData[0] ? "#33FFD60A" : "transparent"
                    Simge { anchors.centerIn: parent; kod: modelData[1]; boyut: 22; color: dz.kip === modelData[0] ? "#FFD60A" : "#DDFFFFFF" }
                    MouseArea { anchors.fill: parent; onClicked: dz.kip = modelData[0] }
                    Accessible.role: Accessible.Button; Accessible.name: modelData[2]
                }
            }
        }
        Row {
            anchors.right: parent.right; anchors.rightMargin: 16; anchors.verticalCenter: parent.verticalCenter
            spacing: 18
            Text {
                visible: dz.duzenliydi
                anchors.verticalCenter: parent.verticalCenter
                text: "Orijinale Dön"; color: "#FF6961"; font.family: Tema.yazi; font.pixelSize: 15
                MouseArea { anchors.fill: parent; anchors.margins: -10
                    onClicked: dz.p.soru("Orijinale dönülsün mü?", "Bu fotoğraftaki tüm düzenlemeler kaldırılır. Orijinal fotoğraf hiç değişmedi.",
                                         "Orijinale Dön", function () { Fotograflar.orijinaleDon(dz.yol); dz.kapat() }, { tehlike: true }) }
            }
            Rectangle {
                width: bt.implicitWidth + 28; height: 34; radius: 17
                color: dz.kaydediliyor ? "#80FFD60A" : "#FFD60A"
                anchors.verticalCenter: parent.verticalCenter
                Text { id: bt; anchors.centerIn: parent; text: dz.kaydediliyor ? "Kaydediliyor…" : "Bitti"; color: "black"
                       font.family: Tema.yazi; font.pixelSize: 15; font.weight: Font.DemiBold }
                MouseArea { anchors.fill: parent; enabled: !dz.kaydediliyor; onClicked: dz.kaydet() }
            }
        }
    }

    // ── Resim alanı ────────────────────────────────────────────
    Item {
        id: alan
        anchors.top: ust.bottom
        anchors.left: parent.left
        anchors.right: dz.genis ? panel.left : parent.right
        anchors.bottom: dz.genis ? parent.bottom : panel.top
        anchors.margins: 18
        anchors.bottomMargin: dz.kip === "kirp" ? 80 : 18
        readonly property Image aktif: dz._aGorunur ? imA : imB
        readonly property real pw: aktif.paintedWidth
        readonly property real ph: aktif.paintedHeight
        readonly property real ox: (width - pw) / 2
        readonly property real oy: (height - ph) / 2
        component Onizleme: Image {
            anchors.fill: parent
            fillMode: Image.PreserveAspectFit
            asynchronous: true
            cache: false
            smooth: true
        }
        Onizleme { id: imA; visible: dz._aGorunur && !orijinal.visible
                   onStatusChanged: if (status === Image.Ready && !dz._aGorunur) dz._aGorunur = true }
        Onizleme { id: imB; visible: !dz._aGorunur && !orijinal.visible
                   onStatusChanged: if (status === Image.Ready && dz._aGorunur) dz._aGorunur = false }
        // Basılı tutunca orijinal (karşılaştırma)
        Image {
            id: orijinal
            anchors.fill: parent
            visible: karsilastir.pressed && dz.kip !== "kirp"
            source: dz.visible && dz.yol ? Fotograflar.adres(dz.yol) : ""
            fillMode: Image.PreserveAspectFit; asynchronous: true; autoTransform: true
            sourceSize.width: 1400; sourceSize.height: 1400
        }
        Rectangle {
            visible: orijinal.visible
            anchors.horizontalCenter: parent.horizontalCenter; y: 6
            width: ot.implicitWidth + 20; height: 26; radius: 13; color: "#B0000000"
            Text { id: ot; anchors.centerIn: parent; text: "ORİJİNAL"; color: "white"; font.family: Tema.yazi; font.pixelSize: 11; font.weight: Font.Bold; font.letterSpacing: 1 }
        }
        MouseArea { id: karsilastir; anchors.fill: parent; enabled: dz.kip !== "kirp"; pressAndHoldInterval: 250 }

        // Kırpma çerçevesi
        Item {
            id: kirpK
            visible: dz.kip === "kirp" && alan.pw > 0
            x: alan.ox; y: alan.oy; width: alan.pw; height: alan.ph
            readonly property var k: dz.ayar.kirp || [0, 0, 1, 1]
            readonly property real rx: k[0] * width
            readonly property real ry: k[1] * height
            readonly property real rw: k[2] * width
            readonly property real rh: k[3] * height
            // dışı karartılır
            Rectangle { x: 0; y: 0; width: parent.width; height: kirpK.ry; color: "#A6000000" }
            Rectangle { x: 0; y: kirpK.ry + kirpK.rh; width: parent.width; height: parent.height - y; color: "#A6000000" }
            Rectangle { x: 0; y: kirpK.ry; width: kirpK.rx; height: kirpK.rh; color: "#A6000000" }
            Rectangle { x: kirpK.rx + kirpK.rw; y: kirpK.ry; width: parent.width - x; height: kirpK.rh; color: "#A6000000" }
            Rectangle {
                x: kirpK.rx; y: kirpK.ry; width: kirpK.rw; height: kirpK.rh
                color: "transparent"; border.color: "white"; border.width: 1.5
                Repeater { model: 2; Rectangle { required property int index; x: parent.width * (index + 1) / 3; width: 1; height: parent.height; color: "#70FFFFFF" } }
                Repeater { model: 2; Rectangle { required property int index; y: parent.height * (index + 1) / 3; height: 1; width: parent.width; color: "#70FFFFFF" } }
                MouseArea {
                    anchors.fill: parent; anchors.margins: 26
                    property point bas; property var ilk
                    onPressed: (m) => { bas = mapToItem(kirpK, m.x, m.y); ilk = kirpK.k.slice() }
                    onPositionChanged: (m) => {
                        var q = mapToItem(kirpK, m.x, m.y)
                        var nx = Math.max(0, Math.min(1 - ilk[2], ilk[0] + (q.x - bas.x) / kirpK.width))
                        var ny = Math.max(0, Math.min(1 - ilk[3], ilk[1] + (q.y - bas.y) / kirpK.height))
                        dz.ayarla("kirp", [nx, ny, ilk[2], ilk[3]])
                    }
                }
            }
            // Köşe tutamaçları
            Repeater {
                model: [[0, 0], [1, 0], [0, 1], [1, 1]]
                Item {
                    id: kose
                    required property var modelData
                    width: 48; height: 48
                    x: kirpK.rx + modelData[0] * kirpK.rw - width / 2
                    y: kirpK.ry + modelData[1] * kirpK.rh - height / 2
                    Rectangle { width: 22; height: 4; color: "white"
                                x: kose.modelData[0] ? kose.width / 2 - width + 2 : kose.width / 2 - 2; y: kose.modelData[1] ? kose.height / 2 - 2 : kose.height / 2 - 2 }
                    Rectangle { width: 4; height: 22; color: "white"
                                x: kose.modelData[0] ? kose.width / 2 - 2 : kose.width / 2 - 2; y: kose.modelData[1] ? kose.height / 2 - height + 2 : kose.height / 2 - 2 }
                    MouseArea {
                        anchors.fill: parent
                        preventStealing: true
                        onPositionChanged: (m) => {
                            var q = mapToItem(kirpK, m.x, m.y)
                            var fx = Math.max(0, Math.min(1, q.x / kirpK.width)), fy = Math.max(0, Math.min(1, q.y / kirpK.height))
                            var k = kirpK.k, x0 = k[0], y0 = k[1], x1 = k[0] + k[2], y1 = k[1] + k[3], en = 0.08
                            if (kose.modelData[0]) x1 = Math.max(x0 + en, fx); else x0 = Math.min(x1 - en, fx)
                            if (kose.modelData[1]) y1 = Math.max(y0 + en, fy); else y0 = Math.min(y1 - en, fy)
                            var oran = dz.kirpOran === -1 ? 0 : dz.kirpOran
                            if (oran > 0) {     // oran kilitli: yükseklik genişliğe uyar (piksel oranıyla)
                                var hNorm = (x1 - x0) * kirpK.width / oran / kirpK.height
                                if (kose.modelData[1]) y1 = Math.min(1, y0 + hNorm); else y0 = Math.max(0, y1 - hNorm)
                            }
                            dz.ayarla("kirp", [x0, y0, x1 - x0, y1 - y0])
                        }
                    }
                }
            }
        }
    }
    // Kırp: düzeltme kadranı
    Item {
        visible: dz.kip === "kirp"
        anchors.left: alan.left; anchors.right: alan.right
        anchors.top: alan.bottom; anchors.topMargin: 14
        height: 52
        Text { anchors.horizontalCenter: parent.horizontalCenter; text: "Düzelt  " + (dz.ayar.duz || 0).toFixed(1).replace(".", ",") + "°"
               color: Math.abs(dz.ayar.duz || 0) > 0.05 ? "#FFD60A" : "#C0FFFFFF"; font.family: Tema.yazi; font.pixelSize: 12 }
        MerkezKaydirici {
            anchors.bottom: parent.bottom
            width: Math.min(parent.width, 520); anchors.horizontalCenter: parent.horizontalCenter
            deger: (dz.ayar.duz || 0) / 45
            ad: "Düzelt"
            onDegisti: (d) => dz.ayarla("duz", Math.round(d * 450) / 10)
        }
    }

    // ── Denetim paneli (geniş: sağda; dar: altta) ─────────────
    Rectangle {
        id: panel
        color: "#161618"
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        anchors.top: dz.genis ? ust.bottom : undefined
        width: dz.genis ? 330 : parent.width
        height: dz.genis ? undefined : (dz.kip === "ayarla" ? 250 : dz.kip === "filtre" ? 150 : 96)
        radius: dz.genis ? 0 : 0
        Column {
            visible: dz.genis
            id: sekmeK
            width: parent.width; topPadding: 12
            Row {
                anchors.horizontalCenter: parent.horizontalCenter; spacing: 4
                Repeater {
                    model: [["ayarla", "Ayarla"], ["filtre", "Filtreler"], ["kirp", "Kırp"]]
                    Rectangle {
                        required property var modelData
                        width: 96; height: 32; radius: 16
                        color: dz.kip === modelData[0] ? "#FFD60A" : "#2A2A2D"
                        Text { anchors.centerIn: parent; text: parent.modelData[1]; color: dz.kip === parent.modelData[0] ? "black" : "white"
                               font.family: Tema.yazi; font.pixelSize: 13; font.weight: Font.DemiBold }
                        MouseArea { anchors.fill: parent; onClicked: dz.kip = parent.modelData[0] }
                    }
                }
            }
        }
        Item {
            anchors.fill: parent
            anchors.topMargin: dz.genis ? sekmeK.height + 10 : 6

            // Ayarla
            Flickable {
                visible: dz.kip === "ayarla"
                anchors.fill: parent
                contentHeight: ayarK.height + 20
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                Column {
                    id: ayarK
                    x: 18; width: parent.width - 36; spacing: 2; topPadding: 6
                    Rectangle {
                        width: parent.width; height: 40; radius: 10
                        color: dz.otomatikAcik ? "#33FFD60A" : "#2A2A2D"
                        Row {
                            anchors.centerIn: parent; spacing: 8
                            Simge { kod: 0xF0068; boyut: 18; color: dz.otomatikAcik ? "#FFD60A" : "white"; anchors.verticalCenter: parent.verticalCenter }
                            Text { text: "Otomatik"; color: dz.otomatikAcik ? "#FFD60A" : "white"; font.family: Tema.yazi; font.pixelSize: 14; font.weight: Font.DemiBold
                                   anchors.verticalCenter: parent.verticalCenter }
                        }
                        MouseArea { anchors.fill: parent; onClicked: dz.otomatikDegistir() }
                    }
                    Repeater {
                        model: dz.kaydiricilar
                        Item {
                            id: ks
                            required property var modelData
                            readonly property real d: dz.ayar[modelData.ad] || 0
                            width: ayarK.width; height: dz.genis ? 58 : 34
                            Text {
                                id: ky
                                y: dz.genis ? 8 : (parent.height - height) / 2
                                width: dz.genis ? parent.width : 96
                                text: ks.modelData.yazi; color: Math.abs(ks.d) > 0.001 ? "#FFD60A" : "#E0FFFFFF"
                                font.family: Tema.yazi; font.pixelSize: 13
                                MouseArea { anchors.fill: parent; onDoubleClicked: dz.ayarla(ks.modelData.ad, 0) }
                            }
                            Text {
                                anchors.right: parent.right; y: ky.y
                                text: Math.round(ks.d * 100); color: "#A0FFFFFF"; font.family: Tema.yazi; font.pixelSize: 12
                                font.features: { "tnum": 1 }
                            }
                            MerkezKaydirici {
                                x: dz.genis ? 0 : 100
                                width: parent.width - x - (dz.genis ? 0 : 34)
                                anchors.bottom: parent.bottom; anchors.bottomMargin: dz.genis ? 6 : 6
                                deger: ks.d
                                ad: ks.modelData.yazi
                                onDegisti: (v) => dz.ayarla(ks.modelData.ad, Math.round(v * 100) / 100)
                            }
                        }
                    }
                }
            }

            // Filtreler
            GridView {
                id: fg
                visible: dz.kip === "filtre"
                anchors.fill: parent; anchors.margins: 12
                model: dz.filtreler
                flow: dz.genis ? GridView.FlowLeftToRight : GridView.FlowTopToBottom
                cellWidth: dz.genis ? width / 2 : 100
                cellHeight: dz.genis ? cellWidth - 18 + 34 : height
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                delegate: Item {
                    id: fk
                    required property var modelData
                    readonly property bool sec: (dz.ayar.filtre || "") === modelData.kimlik
                    width: fg.cellWidth; height: fg.cellHeight
                    Column {
                        anchors.centerIn: parent; spacing: 6
                        Rectangle {
                            width: dz.genis ? fg.cellWidth - 18 : 84; height: width; radius: 10; clip: true
                            color: "#2A2A2D"
                            border.width: fk.sec ? 3 : 0; border.color: "#FFD60A"
                            Image {
                                anchors.fill: parent; anchors.margins: fk.sec ? 3 : 0
                                source: dz.visible && dz.kip === "filtre" ? "image://foto/f/" + fk.modelData.kimlik + "/" + dz.yol.length + dz.sira : ""
                                fillMode: Image.PreserveAspectCrop; asynchronous: true; cache: false
                            }
                        }
                        Text { anchors.horizontalCenter: parent.horizontalCenter; text: fk.modelData.ad
                               color: fk.sec ? "#FFD60A" : "#E0FFFFFF"; font.family: Tema.yazi; font.pixelSize: 12 }
                    }
                    MouseArea { anchors.fill: parent; onClicked: dz.ayarla("filtre", fk.modelData.kimlik) }
                }
            }

            // Kırp
            Flow {
                visible: dz.kip === "kirp"
                anchors.fill: parent; anchors.margins: 14
                spacing: 10
                component KirpDugme: Rectangle {
                    id: kd
                    property int kod; property string yazi; property bool sec: false
                    signal tik()
                    width: dz.genis ? (parent.width - 10) / 2 : Math.max(64, kdy.implicitWidth + 50); height: dz.genis ? 64 : 58; radius: 10
                    color: sec ? "#33FFD60A" : "#2A2A2D"
                    Column { anchors.centerIn: parent; spacing: 4
                        Simge { anchors.horizontalCenter: parent.horizontalCenter; kod: kd.kod; boyut: 22; color: kd.sec ? "#FFD60A" : "white" }
                        Text { id: kdy; anchors.horizontalCenter: parent.horizontalCenter; text: kd.yazi; color: kd.sec ? "#FFD60A" : "#E0FFFFFF"
                               font.family: Tema.yazi; font.pixelSize: 11 } }
                    MouseArea { anchors.fill: parent; onClicked: kd.tik() }
                    Accessible.role: Accessible.Button; Accessible.name: yazi
                }
                KirpDugme { kod: 0xF0465; yazi: "Döndür"; onTik: dz.dondur() }
                KirpDugme { kod: 0xF0BCD; yazi: "Aynala"; onTik: dz.aynala() }
                KirpDugme { kod: 0xF0A24; yazi: dz.kirpOran === 0 ? "Serbest" : dz.kirpOran === 1 ? "Kare" : dz.kirpOran === 4 / 3 ? "4:3" : "16:9"
                            sec: dz.kirpOran !== 0
                            onTik: { var s = [0, 1, 4 / 3, 16 / 9], i = (s.indexOf(dz.kirpOran) + 1) % s.length
                                     dz.kirpOran = s[i]; dz.oranUygula() } }
                KirpDugme { kod: 0xF0450; yazi: "Sıfırla"
                            onTik: { var a = Object.assign({}, dz.ayar); a.aci = 0; a.duz = 0; a.kirp = [0, 0, 1, 1]; a.ayna = false
                                     dz.kirpOran = 0; dz.ayar = a; dz.istek() } }
            }
        }
    }
    // Oran seçilince kırpma çerçevesi ortalanarak o orana getirilir
    function oranUygula() {
        if (kirpOran <= 0 || kirpK.width <= 0) return
        var W = kirpK.width, H = kirpK.height
        var w = W, h = W / kirpOran
        if (h > H) { h = H; w = H * kirpOran }
        ayarla("kirp", [(W - w) / 2 / W, (H - h) / 2 / H, w / W, h / H])
    }
}
