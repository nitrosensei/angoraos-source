import QtQuick
import QtQuick.Window
import QtQuick.Particles
import org.kde.layershell as LS
import Angora

// Masaüstü: duvar kâğıdı + ~/Masaüstü dosyaları. Sürükle-bırak, sağ tık menüsü, yeniden adlandırma.
// Her ekranda bir tane (Kabuk: Instantiator): her ekranın kendi duvar kâğıdı ve widget yerleşimi; dosya simgeleri
// macOS gibi yalnız ana ekranda.
Window {
    id: w
    property string ekranAd: ""
    readonly property bool ana: ekranAd === kabuk.anaEkran
    screen: kabuk.ekran(ekranAd)
    visible: true
    color: "black"
    title: "Angora Masaüstü"
    LS.Window.layer: LS.Window.LayerBackground
    LS.Window.anchors: LS.Window.AnchorTop | LS.Window.AnchorBottom | LS.Window.AnchorLeft | LS.Window.AnchorRight
    LS.Window.exclusionZone: -1
    LS.Window.keyboardInteractivity: LS.Window.KeyboardInteractivityOnDemand
    LS.Window.scope: "angora-masaustu"

    readonly property string dizin: Dosya.ev("Masaüstü")
    property var ogeler: []
    property var secili: ({})
    property string siralama: kabuk.a.masaustu_sirala || "ad"
    readonly property int hucreG: 96
    readonly property int hucreY: 100
    function yenile() { ogeler = ana ? Dosya.liste(dizin, false, siralama) : [] }
    onAnaChanged: yenile()

    // ── Serbest yerleşim: her dosyanın hücresi [sütun (sağdan), satır]; ad → konum olarak saklanır ──
    readonly property var konumlar: kabuk.a.masaustu_konum || ({})
    readonly property int sutunSayisi: Math.max(1, Math.floor(izgara.width / hucreG))
    readonly property var yerlesim: {
        var R = izgara.satirSayisi, C = sutunSayisi, dolu = {}, sonuc = {}
        // Masaüstü widget'larının altında kalan hücreler simgelere verilmez (simgeler widget'ların etrafından akar)
        var alanlar = widgetKatmani.alanlar
        for (var c = 0; c < C && alanlar.length; c++) for (var r = 0; r < R; r++) {
            var hx = izgara.x + izgara.width - (c + 1) * hucreG, hy = izgara.y + r * hucreY
            for (var a = 0; a < alanlar.length; a++) {
                var al = alanlar[a]
                if (hx + 8 < al.x + al.width && al.x < hx + hucreG - 8 && hy + 8 < al.y + al.height && al.y < hy + hucreY - 8) { dolu[c + "," + r] = true; break }
            }
        }
        ogeler.forEach(function (o) {
            var k = konumlar[o.ad]
            if (k && k[0] < C && k[1] < R && !dolu[k[0] + "," + k[1]]) { sonuc[o.ad] = k; dolu[k[0] + "," + k[1]] = true }
        })
        var i = 0
        ogeler.forEach(function (o) {
            if (sonuc[o.ad]) return
            while (dolu[Math.floor(i / R) + "," + (i % R)] && i < R * C * 2) i++
            sonuc[o.ad] = [Math.floor(i / R), i % R]
            dolu[sonuc[o.ad].join(",")] = true
            i++
        })
        return sonuc
    }
    property string surukAd: ""
    property real tutmaX: 0      // tutulan noktanın simge merkezine uzaklığı
    property real tutmaY: 0
    function hucre(px, py) {   // izgara koordinatı → [sütun, satır]
        return [Math.max(0, Math.min(sutunSayisi - 1, Math.floor((izgara.width - px) / hucreG))),
                Math.max(0, Math.min(izgara.satirSayisi - 1, Math.floor(py / hucreY)))]
    }
    // Seçili simgeleri bırakılan hücreye taşı (sürüklenen simge hedefe, diğerleri aynı aralıkla)
    function yerlestir(px, py) {
        var hedef = hucre(px, py), kaynak = yerlesim[surukAd]
        if (!kaynak) return
        var dc = hedef[0] - kaynak[0], dr = hedef[1] - kaynak[1]
        if (dc === 0 && dr === 0) return
        var adlar = seciliYollar().map(function (y) { return y.split("/").pop() })
        if (adlar.indexOf(surukAd) < 0) adlar = [surukAd]
        var yeni = {}, dolu = {}
        for (var a in yerlesim) if (adlar.indexOf(a) < 0) { yeni[a] = yerlesim[a]; dolu[yerlesim[a].join(",")] = true }
        var R = izgara.satirSayisi, C = sutunSayisi
        adlar.forEach(function (a) {
            var k = yerlesim[a]; if (!k) return
            var c = Math.max(0, Math.min(C - 1, k[0] + dc)), r = Math.max(0, Math.min(R - 1, k[1] + dr))
            // Dolu ise aynı sütunda aşağı, sonra sola doğru ilk boş hücre
            var n = 0
            while (dolu[c + "," + r] && n < R * C) { r++; if (r >= R) { r = 0; c = (c + 1) % C } n++ }
            yeni[a] = [c, r]; dolu[c + "," + r] = true
        })
        Sistem.ayarla("masaustu_konum", yeni)
    }
    function hizala() { Sistem.ayarla("masaustu_konum", ({})) }
    function seciliYollar() { var l = []; for (var k in secili) if (secili[k]) l.push(k); return l }
    function sec(yol, ekle) { var s = ekle ? Object.assign({}, secili) : {}; s[yol] = ekle ? !secili[yol] : true; secili = s }
    Component.onCompleted: yenile()
    onSiralamaChanged: yenile()
    Connections { target: Dosya
        function onDegisti(d) { if (d === w.dizin) w.yenile() }
        function onIslemBitti(tur, basari, ileti) { if (!basari && ileti) kabuk.bildir("Dosya işlemi yapılamadı", ileti, "dialog-warning") } }

    Image {
        anchors.fill: parent
        source: kabuk.duvar(w.ekranAd) ? "file://" + kabuk.duvar(w.ekranAd) : ""
        fillMode: Image.PreserveAspectCrop
        sourceSize.width: w.width
        asynchronous: true
        cache: false
    }

    // Yılbaşı (0.10): 10 Aralık – 6 Ocak arasında oturum açılınca duvar kâğıdının üstünde kısa bir kar yağışı.
    // Sürekli çizim pil harcamasın diye 90 saniye sonra kendiliğinden diner; masaüstüne sağ tık → "Kar Yağışı"
    // ile kapatılır ya da yeniden başlatılır (ayar: kar).
    readonly property bool karMevsimi: { var t = new Date(); return (t.getMonth() === 11 && t.getDate() >= 10) || (t.getMonth() === 0 && t.getDate() <= 6) }
    property bool karDindi: false
    readonly property bool karYagiyor: karMevsimi && kabuk.a.kar !== false && !karDindi
    function karDegistir() { var acik = kabuk.a.kar !== false && !karDindi; karDindi = false; Sistem.ayarla("kar", !acik) }
    Timer { interval: 90000; running: w.karYagiyor; onTriggered: w.karDindi = true }
    Item {
        id: karKatmani
        anchors.fill: parent
        opacity: w.karYagiyor ? 1 : 0
        visible: opacity > 0
        Behavior on opacity { NumberAnimation { duration: 5000 } }
        ParticleSystem { id: kar; running: karKatmani.visible }
        ImageParticle { system: kar; source: "qrc:///particleresources/fuzzydot.png"; color: "#FFFFFF"; alpha: 0.8; alphaVariation: 0.2 }
        Emitter {
            system: kar; width: karKatmani.width; height: 1; y: -16
            emitRate: Math.max(6, karKatmani.width / 110); lifeSpan: 18000; lifeSpanVariation: 5000
            size: 9; sizeVariation: 6
            velocity: AngleDirection { angle: 90; angleVariation: 10; magnitude: 52; magnitudeVariation: 18 }
        }
        Wander { system: kar; xVariance: 26; pace: 30 }
    }

    // Boş alan: tıklama, sağ tık, seçim dikdörtgeni
    MouseArea {
        id: zemin
        anchors.fill: parent
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        property point bas
        onPressed: (m) => { kabuk.kapat(); kabuk.ekranSec(w.ekranAd); if (!(m.modifiers & Qt.ControlModifier)) w.secili = ({}); bas = Qt.point(m.x, m.y); secim.visible = false }
        onPositionChanged: (m) => {
            if (!(pressedButtons & Qt.LeftButton)) return
            secim.x = Math.min(bas.x, m.x); secim.y = Math.min(bas.y, m.y)
            secim.width = Math.abs(m.x - bas.x); secim.height = Math.abs(m.y - bas.y)
            secim.visible = true
            var s = {}
            for (var i = 0; i < izgara.children.length; i++) {
                var c = izgara.children[i]
                if (!c.yol) continue
                if (c.x < secim.x + secim.width && c.x + c.width > secim.x && c.y < secim.y + secim.height && c.y + c.height > secim.y) s[c.yol] = true
            }
            w.secili = s
        }
        onReleased: secim.visible = false
        onClicked: (m) => { if (m.button === Qt.RightButton) w.zeminMenusu(m.x, m.y) }
    }
    Rectangle { id: secim; visible: false; color: Tema.saydam(Tema.vurgu, 0.2); border.color: Tema.vurgu; radius: 2 }

    // Masaüstü widget'ları (simgelerin altında, boş alan tıklamalarının üstünde)
    MasaustuWidgetlar { id: widgetKatmani; anchors.fill: parent; ekran: w.ekranAd
                        gorunur: !(kabuk.panel === "galeri" && kabuk.galeriHedef === "masaustu" && kabuk.panelEkrani === w.ekranAd) }

    function zeminMenusu(x, y) { kabuk.menuGoster(x, y, w.ana ? w.zeminOgeleri() : w.ekranOgeleri(), w.ekranAd) }
    // Ana ekran dışındaki ekranlarda dosya simgesi yok: yalnız masaüstü eylemleri
    function ekranOgeleri() {
        return [
            { yazi: "Widget'ları Düzenle…", simge: Tema.i.izgara, eylem: function () { kabuk.galeriAc("masaustu", w.ekranAd) } },
            { yazi: "Duvar Kâğıdını Değiştir…", simge: Tema.i.resim, eylem: function () { Sistem.ayarlariAc("duvar") } },
            { yazi: "Ekran Ayarları…", simge: Tema.i.ekran, eylem: function () { Sistem.ayarlariAc("ekran") } }
        ].concat(w.karMevsimi ? [{ ayrac: true }, { yazi: w.karYagiyor ? "Kar Yağışını Durdur" : "Kar Yağdır", eylem: function () { w.karDegistir() } }] : [])
    }
    function zeminOgeleri() {
        var sablon = [{ yazi: "Boş Metin Belgesi", uygSimge: "text-x-generic", eylem: function () { w.adlandir(Dosya.yeniBelge(w.dizin, "")) } }]
        var sl = Dosya.sablonlar()
        for (var i = 0; i < sl.length; i++) (function (s) { sablon.push({ yazi: s.ad, uygSimge: s.simge, eylem: function () { w.adlandir(Dosya.yeniBelge(w.dizin, s.yol)) } }) })(sl[i])
        return [
            { yazi: "Yeni Klasör", simge: Tema.i.klasor, eylem: function () { w.adlandir(Dosya.yeniKlasor(w.dizin)) } },
            { yazi: "Yeni Belge", simge: Tema.i.dosya, alt: sablon },
            { ayrac: true },
            { yazi: "Yapıştır", simge: Tema.i.yapistir, devre: !Dosya.panoDolu(), kisayol: "Ctrl+V", eylem: function () { Dosya.yapistir(w.dizin) } },
            { yazi: "Tümünü Seç", eylem: function () { var s = {}; for (var j = 0; j < w.ogeler.length; j++) s[w.ogeler[j].yol] = true; w.secili = s } },
            { ayrac: true },
            { yazi: "Sırala", simge: Tema.i.sirala, alt: [
                { yazi: "Ada göre", eylem: function () { w.hizala(); Sistem.ayarla("masaustu_sirala", "ad") } },
                { yazi: "Değiştirilme tarihine göre", eylem: function () { w.hizala(); Sistem.ayarla("masaustu_sirala", "tarih") } },
                { yazi: "Türe göre", eylem: function () { w.hizala(); Sistem.ayarla("masaustu_sirala", "tur") } },
                { yazi: "Boyuta göre", eylem: function () { w.hizala(); Sistem.ayarla("masaustu_sirala", "boyut") } }] },
            { yazi: "Izgaraya Hizala", devre: Object.keys(w.konumlar).length === 0, eylem: function () { w.hizala() } },
            { yazi: "Dosyalar'da Aç", simge: Tema.i.klasor, eylem: function () { Sistem.calistir(["angora-dosyalar", w.dizin]) } },
            { yazi: "Terminalde Aç", simge: Tema.i.terminal, eylem: function () { Dosya.terminaldeAc(w.dizin) } },
            { ayrac: true },
            { yazi: "Widget'ları Düzenle…", simge: Tema.i.izgara, eylem: function () { kabuk.galeriAc("masaustu", w.ekranAd) } },
            { yazi: "Duvar Kâğıdını Değiştir…", simge: Tema.i.resim, eylem: function () { Sistem.ayarlariAc("duvar") } },
            { yazi: "Ekran Ayarları…", simge: Tema.i.ekran, eylem: function () { Sistem.ayarlariAc("ekran") } }
        ].concat(w.karMevsimi ? [{ ayrac: true }, { yazi: w.karYagiyor ? "Kar Yağışını Durdur" : "Kar Yağdır", eylem: function () { w.karDegistir() } }] : [])
    }

    function ogeMenusu(o, x, y) {
        if (!w.secili[o.yol]) w.secili = (function () { var s = {}; s[o.yol] = true; return s })()
        var yollar = w.seciliYollar()
        var birlikte = []
        if (!o.klasor) {
            var l = Dosya.birlikteAc(o.yol)
            for (var i = 0; i < l.length; i++) (function (u) { birlikte.push({ yazi: u.ad, uygSimge: u.simge, eylem: function () { Dosya.uygulamaylaAc(u.id, o.yol) } }) })(l[i])
        }
        var arsiv = /zip|tar|rar|7z|compressed/.test(o.mime)
        var liste = [
            { yazi: "Aç", eylem: function () { Dosya.ac(o.yol) } },
            { yazi: "Birlikte Aç", alt: birlikte, devre: birlikte.length === 0 },
            { ayrac: true },
            { yazi: "Kopyala", simge: Tema.i.kopyala, kisayol: "Ctrl+C", eylem: function () { Dosya.panoya(yollar, false) } },
            { yazi: "Kes", simge: Tema.i.kes, kisayol: "Ctrl+X", eylem: function () { Dosya.panoya(yollar, true) } },
            { yazi: "Yeniden Adlandır", simge: Tema.i.duzenle, kisayol: "F2", devre: yollar.length > 1, eylem: function () { w.adlandir(o.yol) } },
            { yazi: "Sıkıştır", simge: Tema.i.zip, eylem: function () { Dosya.sikistir(yollar, w.dizin) } }
        ]
        if (arsiv) liste.push({ yazi: "Buraya Çıkar", simge: Tema.i.zip, eylem: function () { Dosya.arsiviAc(o.yol) } })
        if (o.klasor) liste.push({ yazi: "Terminalde Aç", simge: Tema.i.terminal, eylem: function () { Dosya.terminaldeAc(o.yol) } })
        if (o.resim) liste.push({ yazi: "Masaüstü Resmi Yap", simge: Tema.i.resim, eylem: function () { Sistem.ayarla("duvar", o.yol) } })
        liste.push({ yazi: "Bilgi Al", simge: Tema.i.bilgi, eylem: function () { Sistem.calistir(["angora-dosyalar", "--bilgi", o.yol]) } })
        liste.push({ ayrac: true })
        liste.push({ yazi: "Çöp Sepetine Taşı", simge: Tema.i.cop, tehlike: true, kisayol: "Del", eylem: function () { Dosya.copeTasi(yollar) } })
        kabuk.menuGoster(x, y, liste, w.ekranAd)
    }

    function adlandir(yol) {
        if (!yol) return
        w.secili = (function () { var s = {}; s[yol] = true; return s })()
        var ad = yol.split("/").pop()
        w.requestActivate()
        iletisim.soru("Yeniden adlandır", "", "Adlandır", function (yeni) { Dosya.yenidenAdlandir(yol, yeni) }, { alan: true, varsayilan: ad, adSec: !Dosya.klasorMu(yol) })
    }

    // Dosya simgeleri: sağ üstten başlayıp sütun sütun dizilir (macOS gibi)
    Item {
        id: izgara
        anchors.fill: parent
        anchors.topMargin: kabuk.ustYukseklik + 14
        anchors.rightMargin: 14
        anchors.bottomMargin: kabuk.dockBoyut + 30
        visible: w.ana && kabuk.a.masaustu_dosyalar !== false
        readonly property int satirSayisi: Math.max(1, Math.floor(height / w.hucreY))
        Repeater {
            model: w.ogeler
            delegate: Item {
                id: oge
                required property var modelData
                required property int index
                readonly property string yol: modelData.yol
                readonly property bool sec: !!w.secili[yol]
                width: w.hucreG; height: w.hucreY
                readonly property var hucre: w.yerlesim[modelData.ad] || [0, 0]
                x: izgara.width - (hucre[0] + 1) * w.hucreG
                y: hucre[1] * w.hucreY
                Behavior on x { enabled: !suru.drag.active; NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
                Behavior on y { enabled: !suru.drag.active; NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
                Drag.active: suru.drag.active
                Drag.dragType: Drag.Automatic
                Drag.imageSource: simge.source
                Drag.hotSpot.x: 26; Drag.hotSpot.y: 26
                Drag.supportedActions: Qt.MoveAction | Qt.CopyAction
                Drag.mimeData: { "text/uri-list": w.seciliYollar().map(function (y) { return Dosya.url(y) }).join("\r\n") }
                Rectangle { x: (parent.width - 64) / 2; y: 2; width: 64; height: 64; radius: 8; color: oge.sec ? "#40FFFFFF" : "transparent" }
                UygSimge {
                    id: simge
                    x: (parent.width - 52) / 2; y: 8; boyut: 52
                    ad: oge.modelData.resim ? oge.modelData.yol : oge.modelData.simge
                }
                Rectangle {
                    anchors.horizontalCenter: parent.horizontalCenter; y: 70
                    width: Math.min(etiket.implicitWidth + 10, w.hucreG - 4); height: etiket.height + 2; radius: 4
                    color: oge.sec ? Tema.vurgu : "transparent"
                }
                Text {
                    id: etiket
                    anchors.horizontalCenter: parent.horizontalCenter; y: 71
                    width: w.hucreG - 10
                    text: oge.modelData.ad
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.Wrap; maximumLineCount: 2; elide: Text.ElideRight
                    color: "white"; style: Text.Raised; styleColor: oge.sec ? "transparent" : "#90000000"
                    font.family: Tema.yazi; font.pixelSize: 12; font.weight: Font.Medium
                }
                MouseArea {
                    id: suru
                    anchors.fill: parent
                    acceptedButtons: Qt.LeftButton | Qt.RightButton
                    drag.target: oge.sec ? hayalet : null
                    onPressed: (m) => { kabuk.kapat(); kabuk.ekranSec(w.ekranAd); if (!oge.sec || m.modifiers & Qt.ControlModifier) w.sec(oge.yol, m.modifiers & Qt.ControlModifier) ; hayalet.x = oge.x; hayalet.y = oge.y; w.surukAd = oge.modelData.ad; w.tutmaX = m.x - 48; w.tutmaY = m.y - 34 }
                    onClicked: (m) => { if (m.button === Qt.RightButton) { var p = mapToItem(null, m.x, m.y); w.ogeMenusu(oge.modelData, p.x, p.y) } }
                    onDoubleClicked: Dosya.ac(oge.yol)
                }
                DropArea {
                    anchors.fill: parent
                    enabled: oge.modelData.klasor
                    onEntered: (d) => d.accept(Qt.MoveAction)
                    onDropped: (d) => { if (d.hasUrls) { Dosya.tasi(d.urls, oge.yol, d.proposedAction === Qt.CopyAction); d.acceptProposedAction() } }
                }
            }
        }
    }
    Item { id: hayalet; width: 1; height: 1 }

    // Başka uygulamalardan / Dosyalar'dan masaüstüne bırakma
    DropArea {
        anchors.fill: parent
        z: -1
        onEntered: (d) => d.accept(Qt.MoveAction)
        onDropped: (d) => {
            if (!d.hasUrls) return
            var dosyalar = d.urls.filter(function (u) { return String(u).indexOf("file://") === 0 })
            // Masaüstündeki simgeler masaüstüne bırakıldı: yalnızca yer değiştir
            var yerel = dosyalar.length > 0 && dosyalar.every(function (u) {
                var y = decodeURIComponent(String(u).slice(7))
                return y.substring(0, y.lastIndexOf("/")) === w.dizin
            })
            if (yerel && w.surukAd) {
                var p = izgara.mapFromItem(null, d.x - w.tutmaX, d.y - w.tutmaY)
                w.yerlestir(p.x, p.y)
            } else if (dosyalar.length) Dosya.tasi(dosyalar, w.dizin, (d.proposedAction === Qt.CopyAction))
            w.surukAd = ""
            d.acceptProposedAction()
        }
    }

    Item {
        focus: true
        anchors.fill: parent
        Keys.onPressed: (e) => {
            var y = w.seciliYollar()
            if (e.key === Qt.Key_Delete && y.length) Dosya.copeTasi(y)
            else if (e.key === Qt.Key_F2 && y.length === 1) w.adlandir(y[0])
            else if ((e.modifiers & Qt.ControlModifier) && e.key === Qt.Key_C && y.length) Dosya.panoya(y, false)
            else if ((e.modifiers & Qt.ControlModifier) && e.key === Qt.Key_X && y.length) Dosya.panoya(y, true)
            else if ((e.modifiers & Qt.ControlModifier) && e.key === Qt.Key_V) Dosya.yapistir(w.dizin)
            else if ((e.key === Qt.Key_Return || e.key === Qt.Key_Enter) && y.length) y.forEach(Dosya.ac)
            else return
            e.accepted = true
        }
    }

    Iletisim { id: iletisim }
}
