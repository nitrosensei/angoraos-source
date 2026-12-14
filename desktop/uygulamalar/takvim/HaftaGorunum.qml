import QtQuick
import QtQuick.Controls.Basic as C
import Angora

// Gün (gunSayisi: 1) ve Hafta (7) görünümü: üstte gün başlıkları ve tüm gün şeridi, altta saat ızgarası.
// Çakışan etkinlikler yan yana dizilir; şu anki saat kırmızı çizgiyle gösterilir.
// Boş alanda sürükleyerek aralık seçilir (15 dk adımlarla), çift tıkla 1 saatlik etkinlik açılır.
Item {
    id: h
    property int gunSayisi: 7
    readonly property int saatY: 52
    readonly property int sol: 58
    readonly property real sutun: (width - sol - 10) / gunSayisi
    readonly property var gunlerListe: { var l = []; for (var i = 0; i < gunSayisi; i++) l.push(uyg.gunEkle(uyg.aralikBas, i)); return l }

    // ── Sürükle-bırak (15 dk adımlarla) ──
    // tTur: "tasi" saatli etkinliği taşı, "boy" alt kenarından uzat/kısalt, "gun" tüm gün şeridinde gün gün taşı.
    // Bırakınca uyg.zamanDegistir (tekrarlanan etkinlikte soru); cevap gelene dek hayalet yerinde kalır. Esc vazgeçer.
    property var tEtk: null
    property string tTur: ""
    property real tBas: 0
    property real tBit: 0
    property int tGunI: 0           // hayaletin sütunu (saatli) ya da gün kayması (tüm gün)
    property real tFark: 0          // tutulan nokta ile etkinlik başlangıcı arası (dk)
    property int tIlkGun: 0
    property bool tBekle: false
    property real sonX: 0           // son imleç konumu (ızgara görünümünde; kendiliğinden kaydırma için)
    property real sonY: 0
    function gunMs(i) { return uyg.gunBasi(gunlerListe[Math.max(0, Math.min(gunSayisi - 1, i))]).getTime() }
    function dkAn(i, dk) { var g = gunlerListe[Math.max(0, Math.min(gunSayisi - 1, i))]; return new Date(g.getFullYear(), g.getMonth(), g.getDate(), 0, dk).getTime() }
    function tasiBasla(e, tur, gunI, vx, vy) {
        tEtk = e; tTur = tur; tBas = e.bas; tBit = e.bit; tGunI = gunI; tIlkGun = gunI; tBekle = false
        var dk = (vy + izgara.contentY - 6) / saatY * 60
        tFark = (e.bas - gunMs(gunI)) / 60000 - dk
    }
    function tasiSurukle(vx, vy) {
        if (!tEtk || tBekle) return
        sonX = vx; sonY = vy
        var ham = (vy + izgara.contentY - 6) / saatY * 60
        if (tTur === "tasi") {
            var i = Math.max(0, Math.min(gunSayisi - 1, Math.floor((vx - sol) / sutun)))
            var sure = tEtk.bit - tEtk.bas
            var dk = Math.max(0, Math.min(24 * 60 - 15, Math.round((ham + tFark) / 15) * 15))
            tGunI = i; tBas = dkAn(i, dk); tBit = tBas + sure
        } else if (tTur === "boy") {
            var son = Math.min(24 * 60, Math.round(ham / 15) * 15)
            tBit = Math.max(tEtk.bas + 15 * 60000, dkAn(tGunI, son))
        }
    }
    function tasiBirak() {
        if (!tEtk || tBekle) return
        if (tBas === tEtk.bas && tBit === tEtk.bit) { tEtk = null; return }
        tBekle = true
        uyg.zamanDegistir(tEtk, tBas, tBit, tTur === "gun" ? tEtk.tumGun : false)
    }
    function tasiIptal() { tEtk = null; tBekle = false }
    Connections { target: uyg; function onTasimaBitti() { h.tasiIptal() } }
    Shortcut { sequence: "Esc"; enabled: h.tEtk !== null && !h.tBekle; onActivated: h.tasiIptal() }
    // Izgaranın üst/alt kenarına sürüklerken kendiliğinden kaydır
    Timer {
        interval: 30; repeat: true
        running: h.tEtk !== null && !h.tBekle && h.tTur !== "gun" && (h.sonY < 28 || h.sonY > izgara.height - 28)
        onTriggered: {
            var y = Math.max(0, Math.min(izgara.contentHeight - izgara.height, izgara.contentY + (h.sonY < 28 ? -10 : 10)))
            if (y !== izgara.contentY) { izgara.contentY = y; h.tasiSurukle(h.sonX, h.sonY) }
        }
    }

    function simdiyeKaydir() {
        var d = new Date(uyg.simdi)
        izgara.contentY = Math.max(0, Math.min(izgara.contentHeight - izgara.height, (d.getHours() - 1.5) * saatY))
    }
    Component.onCompleted: Qt.callLater(ilkKonum)
    function ilkKonum() {
        var e = uyg.etkinlikler.filter(function (x) { return !x.tumGun })
        var bugunGorunur = gunlerListe.some(function (g) { return uyg.bugunMu(g) })
        if (bugunGorunur || !e.length) { if (bugunGorunur) simdiyeKaydir(); else izgara.contentY = 8 * saatY }
        else izgara.contentY = Math.max(0, (new Date(e[0].bas).getHours() - 1) * saatY)
    }

    // Tüm gün / çok günlü etkinlikler: satırlara yerleştir
    readonly property var serit: {
        var bas = uyg.aralikBas.getTime(), bit = uyg.aralikBit.getTime(), satirlar = [], l = []
        uyg.etkinlikler.forEach(function (e) {
            if (!(e.tumGun || e.bit - e.bas >= 86400000)) return
            var b = Math.max(e.bas, bas), s = Math.min(e.bit, bit)
            var i0 = Math.floor((uyg.gunBasi(new Date(b)).getTime() - bas) / 86400000 + 0.01)
            var i1 = Math.max(i0, Math.ceil((s - bas) / 86400000 - 0.01) - 1)
            var r = 0
            while (satirlar[r] && satirlar[r].some(function (x) { return !(i1 < x[0] || i0 > x[1]) })) r++
            if (!satirlar[r]) satirlar[r] = []
            satirlar[r].push([i0, i1])
            l.push({ e: e, i0: i0, i1: Math.min(i1, h.gunSayisi - 1), satir: r })
        })
        return { liste: l, satir: satirlar.length }
    }
    // Saatli etkinlikler: gün gün, çakışma sütunlarıyla
    function yerlesim(g) {
        var b = uyg.gunBasi(g).getTime(), s = b + 86400000
        var l = uyg.etkinlikler.filter(function (e) { return !e.tumGun && e.bit - e.bas < 86400000 && e.bas < s && (e.bit > b || (e.bit === e.bas && e.bas >= b)) })
                   .map(function (e) { return { e: e, b: Math.max(e.bas, b), s: Math.max(Math.min(e.bit, s), Math.max(e.bas, b) + 15 * 60000) } })
        l.sort(function (x, y) { return x.b - y.b || (y.s - y.b) - (x.s - x.b) })
        var kume = [], kumeSon = 0, sonuc = []
        function kapat() { var n = 0; kume.forEach(function (x) { n = Math.max(n, x.sut + 1) }); kume.forEach(function (x) { x.top = n; sonuc.push(x) }); kume = [] }
        l.forEach(function (x) {
            if (kume.length && x.b >= kumeSon) kapat()
            var sutunlar = []
            kume.forEach(function (y) { if (y.s > x.b) sutunlar[y.sut] = true })
            var c = 0; while (sutunlar[c]) c++
            x.sut = c; kume.push(x); kumeSon = Math.max(kumeSon, x.s)
        })
        kapat()
        return sonuc
    }

    // ── Gün başlıkları ──
    Row {
        id: baslik
        x: h.sol; height: 34
        Repeater {
            model: h.gunlerListe
            Item {
                required property var modelData
                width: h.sutun; height: parent.height
                Row {
                    anchors.centerIn: parent; spacing: 5
                    Text { text: h.gunSayisi === 1 ? uyg.gunAdi(modelData) : uyg.gunlerKisa[(modelData.getDay() + 6) % 7]
                           color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 12; anchors.verticalCenter: parent.verticalCenter }
                    Rectangle { width: Math.max(24, dn.implicitWidth + 10); height: 24; radius: 12; anchors.verticalCenter: parent.verticalCenter
                                color: uyg.bugunMu(modelData) ? Tema.kirmizi : "transparent"
                        Text { id: dn; anchors.centerIn: parent; text: modelData.getDate(); color: uyg.bugunMu(modelData) ? "white" : Tema.metin
                               font.family: Tema.yazi; font.pixelSize: 15; font.weight: uyg.bugunMu(modelData) ? Font.Bold : Font.Medium } }
                }
                MouseArea { anchors.fill: parent; enabled: h.gunSayisi > 1; onDoubleClicked: uyg.gunuAc(modelData) }
            }
        }
    }

    // ── Tüm gün şeridi ──
    Item {
        id: tumGun
        anchors.top: baslik.bottom
        width: parent.width; height: Math.max(26, Math.min(4, h.serit.satir) * 22 + 6)
        Text { width: h.sol - 8; horizontalAlignment: Text.AlignRight; y: 6; text: "tüm gün"; color: Tema.metin3; font.family: Tema.yazi; font.pixelSize: 10 }
        MouseArea { x: h.sol; width: parent.width - h.sol; height: parent.height
                    onDoubleClicked: (m) => { var i = Math.floor(m.x / h.sutun); var g = uyg.gunEkle(uyg.aralikBas, i)
                                              uyg.yeniEtkinlik(g.getTime(), uyg.gunEkle(g, 1).getTime(), true) } }
        Repeater {
            model: h.serit.liste.filter(function (x) { return x.satir < 4 })
            Rectangle {
                id: sr
                required property var modelData
                readonly property bool sec: uyg.secili === modelData.e.kimlik
                x: h.sol + modelData.i0 * h.sutun + 2; y: 3 + modelData.satir * 22
                width: (modelData.i1 - modelData.i0 + 1) * h.sutun - 4; height: 20; radius: 4
                color: sec ? modelData.e.renk : uyg.renkZemin(modelData.e.renk)
                Text { x: 6; width: parent.width - 10; anchors.verticalCenter: parent.verticalCenter; elide: Text.ElideRight
                       text: sr.modelData.e.baslik; color: sr.sec ? "white" : uyg.renkYazi(sr.modelData.e.renk)
                       font.family: Tema.yazi; font.pixelSize: 11; font.weight: Font.DemiBold }
                opacity: h.tEtk && h.tEtk.kimlik === modelData.e.kimlik ? 0.35 : 1
                MouseArea {
                    anchors.fill: parent; preventStealing: true
                    property real px: 0
                    property bool surukluyor: false
                    cursorShape: surukluyor ? Qt.ClosedHandCursor : Qt.ArrowCursor
                    onPressed: (m) => { uyg.secili = sr.modelData.e.kimlik; px = mapToItem(tumGun, m.x, m.y).x; surukluyor = false }
                    onPositionChanged: (m) => {
                        if (!pressed || sr.modelData.e.saltOkunur) return
                        var x = mapToItem(tumGun, m.x, m.y).x
                        if (!surukluyor) {
                            if (Math.abs(x - px) < 5) return
                            surukluyor = true
                            h.tEtk = sr.modelData.e; h.tTur = "gun"; h.tBekle = false; h.tBas = sr.modelData.e.bas; h.tBit = sr.modelData.e.bit
                            h.tIlkGun = Math.floor((px - h.sol) / h.sutun)
                        }
                        if (!h.tEtk || h.tBekle) return
                        var k = Math.floor((Math.max(h.sol, Math.min(tumGun.width - 11, x)) - h.sol) / h.sutun) - h.tIlkGun
                        k = Math.max(-sr.modelData.i1, Math.min(h.gunSayisi - 1 - sr.modelData.i0, k))
                        h.tGunI = k
                        h.tBas = uyg.gunEkle(new Date(sr.modelData.e.bas), k).getTime()
                        h.tBit = uyg.gunEkle(new Date(sr.modelData.e.bit), k).getTime()
                    }
                    onReleased: { if (surukluyor) { surukluyor = false; h.tasiBirak() } }
                    onCanceled: { if (surukluyor && !h.tBekle) h.tasiIptal(); surukluyor = false }
                    onDoubleClicked: uyg.duzenle(sr.modelData.e)
                }
            }
        }
        // Gün gün taşırken hayalet
        Rectangle {
            readonly property var yer: h.tEtk && h.tTur === "gun" ? h.serit.liste.filter(function (x) { return x.e.kimlik === h.tEtk.kimlik })[0] : null
            visible: !!yer
            x: yer ? h.sol + (yer.i0 + h.tGunI) * h.sutun + 2 : 0; y: yer ? 3 + Math.min(3, yer.satir) * 22 : 0
            width: yer ? (yer.i1 - yer.i0 + 1) * h.sutun - 4 : 0; height: 20; radius: 4
            color: h.tEtk ? h.tEtk.renk : "transparent"; opacity: 0.9
            layer.enabled: true
            Text { x: 6; width: parent.width - 10; anchors.verticalCenter: parent.verticalCenter; elide: Text.ElideRight
                   text: h.tEtk ? h.tEtk.baslik + "  ·  " + new Date(h.tBas).getDate() + " " + uyg.aylarKisa[new Date(h.tBas).getMonth()] : ""; color: "white"
                   font.family: Tema.yazi; font.pixelSize: 11; font.weight: Font.DemiBold }
        }
        Text { visible: h.serit.satir > 4; anchors.right: parent.right; anchors.rightMargin: 12; anchors.bottom: parent.bottom
               text: "+" + h.serit.liste.filter(function (x) { return x.satir >= 4 }).length; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 10 }
    }
    Rectangle { anchors.top: tumGun.bottom; width: parent.width; height: 1; color: Tema.cizgi }

    // ── Saat ızgarası ──
    Flickable {
        id: izgara
        anchors.top: tumGun.bottom; anchors.topMargin: 1; anchors.bottom: parent.bottom
        width: parent.width; clip: true
        contentWidth: width; contentHeight: 24 * h.saatY + 12
        boundsBehavior: Flickable.StopAtBounds
        C.ScrollBar.vertical: C.ScrollBar {}
        Item {
            id: alan
            width: izgara.width; height: izgara.contentHeight
            // Saat çizgileri ve etiketleri
            Repeater {
                model: 25
                Item {
                    required property int index
                    y: index * h.saatY + 6; width: alan.width; height: 1
                    Text { visible: index > 0 && index < 24; width: h.sol - 10; horizontalAlignment: Text.AlignRight; anchors.verticalCenter: parent.verticalCenter
                           text: uyg.iki(index) + ":00"; color: Tema.metin3; font.family: Tema.yazi; font.pixelSize: 10
                           opacity: { var d = new Date(uyg.simdi); return Math.abs(d.getHours() + d.getMinutes() / 60 - index) < 0.3 ? 0 : 1 } }
                    Rectangle { x: h.sol; width: alan.width - h.sol - 10; height: 1; color: Tema.cizgi; opacity: 0.8 }
                    Rectangle { x: h.sol; y: h.saatY / 2; width: alan.width - h.sol - 10; height: 1; color: Tema.cizgi; opacity: 0.25 }
                }
            }
            Repeater {
                model: h.gunSayisi
                Rectangle { required property int index; x: h.sol + index * h.sutun; y: 6; width: 1; height: 24 * h.saatY; color: Tema.cizgi; opacity: 0.8 }
            }

            // Sürükleyerek aralık seçme / çift tıkla yeni etkinlik
            MouseArea {
                id: secici
                x: h.sol; y: 6; width: h.sutun * h.gunSayisi; height: 24 * h.saatY
                property real basY: -1
                property int gunI: 0
                function dk(y) { return Math.max(0, Math.min(24 * 60, Math.round(y / h.saatY * 4) * 15)) }
                onPressed: (m) => { basY = m.y; gunI = Math.floor(m.x / h.sutun); uyg.secili = ""; secim.visible = false }
                onPositionChanged: (m) => { if (basY < 0 || Math.abs(m.y - basY) < 6) return
                                            var a = dk(Math.min(basY, m.y)), b = Math.max(dk(Math.max(basY, m.y)), a + 15)
                                            secim.x = h.sol + gunI * h.sutun + 2; secim.y = 6 + a / 60 * h.saatY; secim.width = h.sutun - 4
                                            secim.height = (b - a) / 60 * h.saatY; secim.dkBas = a; secim.dkBit = b; secim.visible = true }
                onReleased: { if (secim.visible) { var g = uyg.gunEkle(uyg.aralikBas, gunI)
                                  var b0 = new Date(g.getFullYear(), g.getMonth(), g.getDate(), 0, secim.dkBas).getTime()
                                  uyg.yeniEtkinlik(b0, b0 + (secim.dkBit - secim.dkBas) * 60000, false); secim.visible = false }
                              basY = -1 }
                onDoubleClicked: (m) => { var g = uyg.gunEkle(uyg.aralikBas, Math.floor(m.x / h.sutun))
                                          var d = Math.floor(m.y / h.saatY * 2) * 30
                                          var b0 = new Date(g.getFullYear(), g.getMonth(), g.getDate(), 0, d).getTime()
                                          uyg.yeniEtkinlik(b0, b0 + 3600000, false) }
            }
            Rectangle { id: secim; visible: false; property int dkBas: 0; property int dkBit: 0; radius: 5
                        color: Tema.saydam(Tema.vurgu, 0.25); border.color: Tema.vurgu
                        Text { x: 6; y: 3; text: uyg.iki(Math.floor(secim.dkBas / 60)) + ":" + uyg.iki(secim.dkBas % 60) + " – " + uyg.iki(Math.floor(secim.dkBit / 60) % 24) + ":" + uyg.iki(secim.dkBit % 60)
                               color: Tema.vurgu; font.family: Tema.yazi; font.pixelSize: 11; font.weight: Font.DemiBold } }

            // Etkinlikler
            Repeater {
                model: h.gunlerListe
                Item {
                    id: gs
                    required property var modelData
                    required property int index
                    x: h.sol + index * h.sutun; y: 6; width: h.sutun; height: 24 * h.saatY
                    readonly property var yer: { uyg.etkinlikler; return h.yerlesim(modelData) }
                    Repeater {
                        model: gs.yer
                        Rectangle {
                            id: ek
                            required property var modelData
                            readonly property var e: modelData.e
                            readonly property bool sec: uyg.secili === e.kimlik
                            readonly property real bas: (modelData.b - uyg.gunBasi(gs.modelData).getTime()) / 3600000
                            readonly property real sure: (modelData.s - modelData.b) / 3600000
                            x: 1 + modelData.sut * (gs.width - 4) / modelData.top
                            width: (gs.width - 4) / modelData.top - 2
                            y: bas * h.saatY + 1; height: Math.max(18, sure * h.saatY - 2)
                            radius: 5; clip: true
                            opacity: h.tEtk && h.tEtk.kimlik === e.kimlik ? 0.3 : e.iptal ? 0.55 : 1
                            color: sec ? e.renk : uyg.renkZemin(e.renk)
                            Rectangle { width: 3; height: parent.height; radius: 1.5; color: ek.sec ? "white" : ek.e.renk; opacity: 0.9 }
                            Column {
                                x: 7; y: 3; width: parent.width - 10; spacing: 0
                                Text { width: parent.width; text: ek.e.baslik; elide: Text.ElideRight; wrapMode: ek.height > 44 ? Text.WordWrap : Text.NoWrap
                                       maximumLineCount: Math.max(1, Math.floor((ek.height - 20) / 14)); font.strikeout: ek.e.iptal
                                       color: ek.sec ? "white" : uyg.renkYazi(ek.e.renk); font.family: Tema.yazi; font.pixelSize: 11; font.weight: Font.DemiBold }
                                Text { visible: ek.height > 34; width: parent.width; elide: Text.ElideRight
                                       text: ek.e.konum ? ek.e.konum : uyg.saatYazi(ek.e.bas)
                                       color: ek.sec ? "white" : uyg.renkYazi(ek.e.renk); opacity: 0.8; font.family: Tema.yazi; font.pixelSize: 10 }
                                Text { visible: ek.height > 50 && !!ek.e.konum; text: uyg.saatYazi(ek.e.bas)
                                       color: ek.sec ? "white" : uyg.renkYazi(ek.e.renk); opacity: 0.8; font.family: Tema.yazi; font.pixelSize: 10 }
                            }
                            Simge { visible: ek.e.tekrarli && ek.height > 22 && ek.width > 60; kod: 0xF0456; boyut: 11; anchors.right: parent.right; anchors.rightMargin: 4; y: 4
                                    color: ek.sec ? "white" : uyg.renkYazi(ek.e.renk); opacity: 0.7 }
                            // Gerçek bitiş bu günde mi (alt kenardan uzatma yalnız orada)
                            readonly property bool altKenar: modelData.s >= e.bit && !e.saltOkunur
                            MouseArea {
                                id: ma
                                anchors.fill: parent; hoverEnabled: true; preventStealing: true
                                property bool kenar: false
                                property real px: 0
                                property real py: 0
                                property bool surukluyor: false
                                cursorShape: surukluyor ? (kenar ? Qt.SizeVerCursor : Qt.ClosedHandCursor)
                                                        : (ek.altKenar && containsMouse && mouseY > height - 6 ? Qt.SizeVerCursor : Qt.ArrowCursor)
                                onPressed: (m) => { uyg.secili = ek.e.kimlik; var p = mapToItem(izgara, m.x, m.y); px = p.x; py = p.y
                                                    kenar = ek.altKenar && m.y > height - 6; surukluyor = false }
                                onPositionChanged: (m) => {
                                    if (!pressed || ek.e.saltOkunur) return
                                    var p = mapToItem(izgara, m.x, m.y)
                                    if (!surukluyor) {
                                        if (Math.abs(p.x - px) < 4 && Math.abs(p.y - py) < 4) return
                                        surukluyor = true
                                        h.tasiBasla(ek.e, kenar ? "boy" : "tasi", gs.index, px, py)
                                    }
                                    h.tasiSurukle(p.x, p.y)
                                }
                                onReleased: { if (surukluyor) { surukluyor = false; h.tasiBirak() } }
                                onCanceled: { if (surukluyor && !h.tBekle) h.tasiIptal(); surukluyor = false }
                                onDoubleClicked: uyg.duzenle(ek.e)
                            }
                            // alt kenar tutamağı (seçiliyken görünür)
                            Rectangle { visible: ek.sec && ek.altKenar && ek.height > 26; width: 18; height: 3; radius: 1.5; color: "white"; opacity: 0.8
                                        anchors.horizontalCenter: parent.horizontalCenter; anchors.bottom: parent.bottom; anchors.bottomMargin: 2 }
                        }
                    }
                }
            }

            // Taşırken / uzatırken hayalet: yeni yer ve saat
            Rectangle {
                id: hayalet
                readonly property real gun0: h.tEtk ? h.gunMs(h.tGunI) : 0
                readonly property real ust: Math.max(h.tBas, gun0)
                readonly property real alt: Math.max(ust + 15 * 60000, Math.min(h.tBit, gun0 + 86400000))
                visible: h.tEtk !== null && h.tTur !== "gun"
                x: h.sol + h.tGunI * h.sutun + 2; width: h.sutun - 5
                y: 6 + (ust - gun0) / 3600000 * h.saatY + 1
                height: Math.max(18, (alt - ust) / 3600000 * h.saatY - 2)
                radius: 5
                color: h.tEtk ? h.tEtk.renk : "transparent"; opacity: 0.92
                border.color: Qt.lighter(color, 1.25); border.width: 1
                Column {
                    x: 7; y: 3; width: parent.width - 10
                    Text { width: parent.width; text: h.tEtk ? h.tEtk.baslik : ""; elide: Text.ElideRight; color: "white"
                           font.family: Tema.yazi; font.pixelSize: 11; font.weight: Font.DemiBold }
                    Text { visible: hayalet.height > 30; text: uyg.saatYazi(h.tBas) + " – " + uyg.saatYazi(h.tBit); color: "white"; opacity: 0.9
                           font.family: Tema.yazi; font.pixelSize: 10 }
                }
                // Saat etiketi (sol sütunda, macOS gibi): başlangıç ya da uzatırken bitiş
                Rectangle {
                    readonly property bool boy: h.tTur === "boy"
                    x: h.sol - hayalet.x - 54; y: (boy ? hayalet.height : 0) - height / 2
                    width: 50; height: 17; radius: 8; color: h.tEtk ? h.tEtk.renk : "transparent"
                    Text { anchors.centerIn: parent; text: uyg.saatYazi(parent.boy ? h.tBit : h.tBas); color: "white"
                           font.family: Tema.yazi; font.pixelSize: 10; font.weight: Font.Bold }
                }
            }

            // Şu anki saat çizgisi
            Item {
                readonly property int bugunI: { for (var i = 0; i < h.gunlerListe.length; i++) if (uyg.bugunMu(h.gunlerListe[i])) return i; return -1 }
                readonly property real saat: { var d = new Date(uyg.simdi); return d.getHours() + d.getMinutes() / 60 }
                visible: bugunI >= 0
                y: 6 + saat * h.saatY; width: alan.width; height: 1
                Rectangle { color: Tema.kirmizi; width: 46; height: 17; radius: 8; x: h.sol - 50; anchors.verticalCenter: parent.verticalCenter
                            Text { anchors.centerIn: parent; text: uyg.saatYazi(uyg.simdi); color: "white"; font.family: Tema.yazi; font.pixelSize: 10; font.weight: Font.Bold } }
                Rectangle { x: h.sol; width: h.sutun * h.gunSayisi; height: 1; color: Tema.kirmizi; opacity: 0.35 }
                Rectangle { x: h.sol + parent.bugunI * h.sutun; width: h.sutun; height: 2; color: Tema.kirmizi; anchors.verticalCenter: parent.verticalCenter }
                Rectangle { x: h.sol + parent.bugunI * h.sutun - 4; width: 8; height: 8; radius: 4; color: Tema.kirmizi; anchors.verticalCenter: parent.verticalCenter }
            }
        }
    }
}
