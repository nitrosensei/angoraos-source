import QtQuick
import QtQuick.Window
import QtQuick.Shapes
import org.kde.layershell as LS
import Angora

// Bir ekranın çizim katmanı. Nesneler genel koordinatta: 'katman' öğesi ekranın köşesine göre kaydırılır.
// Girdi: MultiPointTouchArea (fare de bir dokunuş noktası; kalem kalemi dokunulmayınca fare olarak gelir) —
// tahtada birkaç öğrenci aynı anda çizebilir.
Window {
    id: w
    property var ekran
    readonly property real ox: ekran ? ekran.virtualX : 0
    readonly property real oy: ekran ? ekran.virtualY : 0
    readonly property bool cubukBurada: ekran === ka.cubukEkrani
    readonly property string zemin: Kalem.zemin

    screen: ekran
    x: ox; y: oy
    width: ekran ? ekran.width : 1280
    height: ekran ? ekran.height : 800
    visible: ka.gorunur
    color: "transparent"
    flags: Qt.FramelessWindowHint
    title: "Angora Kalem"
    LS.Window.layer: LS.Window.LayerOverlay
    LS.Window.anchors: LS.Window.AnchorTop | LS.Window.AnchorBottom | LS.Window.AnchorLeft | LS.Window.AnchorRight
    LS.Window.exclusionZone: -1
    LS.Window.keyboardInteractivity: LS.Window.KeyboardInteractivityOnDemand
    LS.Window.scope: "angora-kalem"

    // ── Giriş bölgesi: imleç aracında yalnız araç çubuğu (ve açık menüsü) tıklanır ──
    function maskeGuncelle() {
        if (!visible) return
        if (ka.girdiTam || ka.acikMenu === "kapat") Sistem.maskeKaldir(w)
        else if (cubukBurada && cubuk.visible) {
            var r = cubuk.girdiAlani()
            Sistem.maske(w, Math.floor(r.x), Math.floor(r.y), Math.ceil(r.width), Math.ceil(r.height))
        } else Sistem.maske(w, 0, 0, 1, 1)
    }
    property Timer maskeZaman: Timer { interval: 16; onTriggered: w.maskeGuncelle() }
    onVisibleChanged: { maskeZaman.restart(); if (visible) odak.forceActiveFocus() }
    Connections { target: ka
        function onGirdiTamChanged() { w.maskeZaman.restart() }
        function onAcikMenuChanged() { w.maskeZaman.restart() }
        function onCubukGizliChanged() { w.maskeZaman.restart() }
    }

    // ── Zemin ──────────────────────────────────────────────────
    Rectangle {
        anchors.fill: parent
        visible: w.zemin !== "ekran"
        color: ka.zeminRenk[w.zemin] || "#FFFFFF"
        Canvas {
            id: izgara
            anchors.fill: parent
            visible: w.zemin === "kareli" || w.zemin === "cizgili"
            property string tur: w.zemin
            onTurChanged: requestPaint()
            onWidthChanged: requestPaint()
            onHeightChanged: requestPaint()
            onPaint: {
                var c = getContext("2d")
                c.reset()
                c.strokeStyle = "#C9DDF2"
                c.lineWidth = 1
                c.beginPath()
                // Genel koordinatta 40'lık ızgara: ekranlar arası çizgiler hizalı kalır
                for (var y = 40 - ((w.oy % 40) + 40) % 40; y < height; y += 40) { c.moveTo(0, y + 0.5); c.lineTo(width, y + 0.5) }
                if (tur === "kareli")
                    for (var x = 40 - ((w.ox % 40) + 40) % 40; x < width; x += 40) { c.moveTo(x + 0.5, 0); c.lineTo(x + 0.5, height) }
                c.stroke()
            }
        }
    }

    // ── Nesneler ───────────────────────────────────────────────
    Item {
        id: katman
        x: -w.ox; y: -w.oy
        Repeater {
            model: Kalem.nesneler
            delegate: Item {
                id: n
                required property string tur
                required property string renk
                required property real kalinlik
                required property real saydamlik
                required property var yol
                required property real konumX
                required property real konumY
                required property string metin
                required property int boyut
                Shape {
                    visible: n.tur !== "metin"
                    preferredRendererType: Shape.CurveRenderer
                    opacity: n.saydamlik
                    layer.enabled: n.saydamlik < 1      // fosforlu: kendi üstüne binen yerler koyulaşmasın
                    ShapePath {
                        strokeColor: n.renk; strokeWidth: n.kalinlik; fillColor: "transparent"
                        capStyle: ShapePath.RoundCap; joinStyle: ShapePath.RoundJoin
                        PathPolyline { path: n.tur !== "metin" ? n.yol : [] }
                    }
                }
                Text {
                    visible: n.tur === "metin"
                    x: n.konumX; y: n.konumY
                    text: n.tur === "metin" ? n.metin : ""
                    color: n.renk
                    font.family: Tema.yazi; font.pixelSize: Math.max(10, n.boyut); font.weight: Font.DemiBold
                    lineHeight: 1.3
                }
            }
        }
        // Çizilmekte olan çizgiler ve şekil önizlemesi (dokunuş başına bir tane)
        Item { id: canliKatman }
    }

    Component {
        id: canliCizgi
        Shape {
            property alias yol: pp.path
            property alias renk: sp.strokeColor
            property alias kalin: sp.strokeWidth
            property var noktalar: []
            preferredRendererType: Shape.CurveRenderer
            layer.enabled: opacity < 1
            ShapePath {
                id: sp
                fillColor: "transparent"
                capStyle: ShapePath.RoundCap; joinStyle: ShapePath.RoundJoin
                PathPolyline { id: pp }
            }
        }
    }

    // ── Çizim girdisi ──────────────────────────────────────────
    property var canli: ({})       // dokunuş kimliği → { sekil (Shape), duz: [x0,y0,…], bas: {x,y} }

    function basla(kim, gx, gy) {
        var a = ka.arac
        if (a === "silgi") {
            if (Object.keys(canli).length === 0) Kalem.silmeBasla()
            canli[kim] = { silgi: true }
            Kalem.silNokta(gx, gy, ka.silgiYaricap)
            silgiImleci.goster(gx - ox, gy - oy)
            return
        }
        if (a === "metin") { metinAc(gx, gy); return }
        var s = canliCizgi.createObject(canliKatman, { renk: ka.renk, kalin: ka.kalinlik, opacity: ka.saydamlik })
        var d = { sekil: s, duz: [gx, gy], bas: { x: gx, y: gy }, tur: a }
        if (a === "kalem" || a === "fosforlu") {
            s.noktalar = [Qt.point(gx, gy), Qt.point(gx + 0.01, gy)]
            s.yol = s.noktalar
        }
        canli[kim] = d
    }
    function surdur(kim, gx, gy) {
        var d = canli[kim]
        if (!d) return
        if (d.silgi) { Kalem.silNokta(gx, gy, ka.silgiYaricap); silgiImleci.goster(gx - ox, gy - oy); return }
        if (d.tur === "kalem" || d.tur === "fosforlu") {
            var n = d.duz.length
            if (Math.abs(gx - d.duz[n - 2]) + Math.abs(gy - d.duz[n - 1]) < 1) return
            d.duz.push(gx, gy)
            if (d.sekil.noktalar.length === 2 && d.duz.length === 4) d.sekil.noktalar = [Qt.point(d.duz[0], d.duz[1])]
            d.sekil.noktalar.push(Qt.point(gx, gy))
            d.sekil.yol = d.sekil.noktalar
        } else {
            d.duz = [d.bas.x, d.bas.y, gx, gy]
            d.sekil.yol = Kalem.sekilOnizleme(d.tur, d.bas.x, d.bas.y, gx, gy, ka.kalinlik)
        }
    }
    function bitir(kim) {
        var d = canli[kim]
        if (!d) return
        delete canli[kim]
        if (d.silgi) {
            if (Object.keys(canli).length === 0) { Kalem.silmeBitir(); silgiImleci.visible = false }
            return
        }
        if (d.tur === "kalem" || d.tur === "fosforlu") Kalem.cizgiEkle(d.tur, ka.renk, ka.kalinlik, ka.saydamlik, d.duz)
        else if (d.duz.length === 4) Kalem.sekilEkle(d.tur, ka.renk, ka.kalinlik, d.duz[0], d.duz[1], d.duz[2], d.duz[3])
        d.sekil.destroy()
    }
    function hepsiniBitir() { for (var k in canli) bitir(k) }

    MultiPointTouchArea {
        anchors.fill: parent
        enabled: ka.cizimAraci && ka.acikMenu === ""
        mouseEnabled: true
        maximumTouchPoints: 10
        onPressed: (noktalar) => { w.metinBitir(); for (var i = 0; i < noktalar.length; i++) w.basla(noktalar[i].pointId, noktalar[i].x + w.ox, noktalar[i].y + w.oy) }
        onUpdated: (noktalar) => { for (var i = 0; i < noktalar.length; i++) w.surdur(noktalar[i].pointId, noktalar[i].x + w.ox, noktalar[i].y + w.oy) }
        onReleased: (noktalar) => { for (var i = 0; i < noktalar.length; i++) w.bitir(noktalar[i].pointId) }
        onCanceled: (noktalar) => { for (var i = 0; i < noktalar.length; i++) w.bitir(noktalar[i].pointId) }
    }
    // Menü açıkken boş yere dokunmak menüyü kapatır (çizmez)
    MouseArea { anchors.fill: parent; enabled: ka.acikMenu !== "" && ka.acikMenu !== "kapat"; onPressed: ka.acikMenu = "" }

    Rectangle {
        id: silgiImleci
        visible: false
        width: ka.silgiYaricap * 2; height: width; radius: width / 2
        color: "#33FFFFFF"; border.color: "#8E8E93"; border.width: 1.5
        function goster(lx, ly) { x = lx - width / 2; y = ly - height / 2; visible = true }
    }

    // ── Metin ──────────────────────────────────────────────────
    function metinAc(gx, gy) {
        metinBitir()
        yazi.gx = gx; yazi.gy = gy
        yazi.text = ""
        yazi.visible = true
        yazi.forceActiveFocus()
    }
    function metinBitir() {
        if (!yazi.visible) return
        yazi.visible = false
        Kalem.metinEkle(ka.renk, ka.metinBoyutu, yazi.gx, yazi.gy, yazi.text)
        odak.forceActiveFocus()
    }
    TextEdit {
        id: yazi
        property real gx: 0
        property real gy: 0
        visible: false
        x: gx - w.ox; y: gy - w.oy
        width: Math.max(160, Math.min(w.width - x - 20, contentWidth + 40))
        color: ka.renk
        font.family: Tema.yazi; font.pixelSize: ka.metinBoyutu; font.weight: Font.DemiBold
        wrapMode: TextEdit.NoWrap
        selectByMouse: true
        Rectangle { anchors.fill: parent; anchors.margins: -6; z: -1; radius: 6; color: "transparent"
                    border.color: Tema.vurgu; border.width: 1.5 }
        Text { visible: yazi.text === ""; text: "Yazın… (Enter: bitir, Shift+Enter: yeni satır)"; color: Tema.gri
               font.family: Tema.yazi; font.pixelSize: Math.max(14, ka.metinBoyutu * 0.6) }
        Keys.onPressed: (e) => {
            if ((e.key === Qt.Key_Return || e.key === Qt.Key_Enter) && !(e.modifiers & Qt.ShiftModifier)) { w.metinBitir(); e.accepted = true }
            else if (e.key === Qt.Key_Escape) { yazi.visible = false; odak.forceActiveFocus(); e.accepted = true }
        }
    }

    // ── Spot ışığı: ekran karartılır, daire içi aydınlık; sürükleyince taşınır, tekerlekle büyür ──
    Shape {
        anchors.fill: parent
        visible: ka.arac === "spot"
        preferredRendererType: Shape.CurveRenderer
        ShapePath {
            fillColor: "#E6000000"; strokeColor: "transparent"; fillRule: ShapePath.OddEvenFill
            startX: 0; startY: 0
            PathLine { x: w.width; y: 0 }
            PathLine { x: w.width; y: w.height }
            PathLine { x: 0; y: w.height }
            PathLine { x: 0; y: 0 }
            PathAngleArc { moveToStart: true; centerX: ka.spotX - w.ox; centerY: ka.spotY - w.oy
                           radiusX: ka.spotR; radiusY: ka.spotR; startAngle: 0; sweepAngle: 360 }
        }
    }
    MouseArea {
        anchors.fill: parent
        visible: ka.arac === "spot"
        enabled: ka.acikMenu === ""
        cursorShape: Qt.OpenHandCursor
        onPressed: (m) => { ka.spotX = m.x + w.ox; ka.spotY = m.y + w.oy }
        onPositionChanged: (m) => { if (pressed) { ka.spotX = m.x + w.ox; ka.spotY = m.y + w.oy } }
        onWheel: (t) => ka.spotR = Math.max(60, Math.min(600, ka.spotR + t.angleDelta.y / 4))
    }

    // ── Perde: ekranın üstü kapalı, tutamakla yavaş yavaş açılır (projeksiyon perdesi) ──
    Rectangle {
        visible: ka.arac === "perde"
        width: parent.width; height: Math.max(0, ka.perdeOran * parent.height)
        color: "#1C1C1E"
        Rectangle {
            anchors.horizontalCenter: parent.horizontalCenter; anchors.bottom: parent.bottom; anchors.bottomMargin: 10
            width: 120; height: 10; radius: 5; color: "#8E8E93"
        }
        MouseArea {
            anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom
            height: 56; anchors.bottomMargin: -20
            enabled: ka.acikMenu === ""
            cursorShape: Qt.SizeVerCursor
            onPositionChanged: (m) => { if (pressed) ka.perdeOran = Math.max(0, Math.min(1, mapToItem(w.contentItem, m.x, m.y).y / w.height)) }
        }
    }

    // ── Araç çubuğu ────────────────────────────────────────────
    AracCubugu {
        id: cubuk
        visible: w.cubukBurada && !ka.cubukGizli
        tuval: w
        onGeometriDegisti: w.maskeZaman.restart()
    }

    // ── Klavye ─────────────────────────────────────────────────
    Item {
        id: odak
        focus: true
        Keys.onEscapePressed: {
            if (ka.acikMenu !== "") ka.acikMenu = ""
            else ka.aracSec("imlec")
        }
    }
    Shortcut { sequences: [StandardKey.Undo]; onActivated: Kalem.geriAl() }
    Shortcut { sequences: [StandardKey.Redo, "Ctrl+Y"]; onActivated: Kalem.yinele() }
    Shortcut { sequence: "Ctrl+S"; onActivated: ka.pngKaydet() }
    Shortcut { sequence: "Ctrl+Shift+S"; onActivated: ka.pdfKaydet() }
    Shortcut { sequence: "Ctrl+Delete"; onActivated: Kalem.temizle() }
    Shortcut { sequence: "PgDown"; onActivated: if (Kalem.sayfa < Kalem.sayfaSayisi - 1) Kalem.sayfaSec(Kalem.sayfa + 1) }
    Shortcut { sequence: "PgUp"; onActivated: if (Kalem.sayfa > 0) Kalem.sayfaSec(Kalem.sayfa - 1) }
}
