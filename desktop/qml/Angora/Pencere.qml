import QtQuick
import QtQuick.Window
import QtCore

// Angora uygulama penceresi: macOS tarzı başlık (trafik ışıkları), isteğe bağlı kenar çubuğu,
// başlığa çift tıklayınca büyütme, kenarlardan boyutlandırma.
Window {
    id: p
    property bool kenarCubuguVar: false
    property int kenarGenislik: 220
    property int ustYukseklik: 52
    property bool baslikGoster: true
    property string altBaslik: ""
    property alias kenarIcerik: kenarYer.data
    property alias araclar: aracYer.data
    property alias solAraclar: solAracYer.data
    default property alias icerik: icerikYer.data
    readonly property bool buyuk: visibility === Window.Maximized || visibility === Window.FullScreen
    readonly property int r: buyuk ? 0 : 11
    // Tablet kipi (AngoraOS Mobile, Masaüstü Modu kapalı): her pencere ekranı kaplar (phoc), pencere düğmeleri yok
    // (iPad gibi; uygulamalar uygulama değiştiriciden kapanır), boyutlandırma kenarları yok.
    readonly property bool tabletKipi: typeof Sistem !== "undefined" && Sistem !== null && Sistem.durum.mobil === true
                                       && Sistem.ayarlar.masaustu_kipi !== true
    // Dar pencere (yarım ekran, dikey tablet, küçük pencere): kenar çubuğu içeriğin yanından kalkar, başlıktaki
    // düğmeyle içeriğin üstünde açılır (iPadOS / macOS dar pencere davranışı). İçerik için ~500 px kalmalı.
    readonly property bool dar: kenarCubuguVar && width < kenarGenislik + 500
    property bool kenarAcik: false
    readonly property bool _kenarYan: kenarCubuguVar && !dar
    readonly property int _kenarG: dar ? Math.min(kenarGenislik + 20, width - 56) : kenarGenislik
    onDarChanged: kenarAcik = false

    flags: Qt.Window | Qt.FramelessWindowHint
    color: "transparent"
    width: 920; height: 620
    minimumWidth: 520; minimumHeight: 360
    visible: true

    function buyutKucult() { buyuk ? p.showNormal() : p.showMaximized() }

    // Boyut, konum ve büyütülmüşlük hatırlanır (macOS gibi): ~/.config/AngoraOS/<Uygulama>.conf → [pencere-…]
    // İlk açılışta ve küçük ekranlarda (1366×768, %125 ölçek) pencere kullanılabilir alana sığdırılır.
    property string kayitAdi: typeof Uyg !== "undefined" && Uyg ? Uyg.ad : ""
    property bool kapatKisayolu: true          // Ctrl+W pencereyi kapatır (uygulama kendi işi için kullanıyorsa false)
    property bool _hazir: false
    Settings {
        id: kayit
        category: "pencere-" + (p.kayitAdi || "genel")
        property int gx: -100000
        property int gy: -100000
        property int gw: 0
        property int gh: 0
        property bool gb: false
        property bool gbm: false        // mobil Masaüstü Modu: tablet kipinin zorunlu büyütmesi buraya yazılmaz
    }
    readonly property bool _mobil: typeof Sistem !== "undefined" && Sistem !== null && Sistem.durum.mobil === true
    function _sigdir() {
        var aw = Screen.desktopAvailableWidth > 0 ? Screen.desktopAvailableWidth : 0
        var ah = Screen.desktopAvailableHeight > 0 ? Screen.desktopAvailableHeight : 0
        if (p.kayitAdi && kayit.gw >= p.minimumWidth && kayit.gh >= p.minimumHeight) { p.width = kayit.gw; p.height = kayit.gh }
        if (aw > 0 && p.width > aw - 16) p.width = Math.max(p.minimumWidth, aw - 16)
        if (ah > 0 && p.height > ah - 70) p.height = Math.max(p.minimumHeight, ah - 70)   // menü çubuğu + Dock payı
        if (p.kayitAdi && kayit.gx > -100000 && aw > 0 && kayit.gx < aw - 80 && kayit.gy < ah - 40) { p.x = Math.max(0, kayit.gx); p.y = Math.max(0, kayit.gy) }
        if (p.kayitAdi && (p._mobil ? (kayit.gbm && !p.tabletKipi) : kayit.gb)) Qt.callLater(p.showMaximized)
        p._hazir = true
    }
    function _kaydet() {
        if (!p._hazir || !p.kayitAdi || p.visibility === Window.Minimized || p.visibility === Window.Hidden) return
        if (p.tabletKipi) return          // tabletteki tam ekran boyutu masaüstü penceresinin boyutu sayılmaz
        if (p._mobil) kayit.gbm = p.buyuk; else kayit.gb = p.buyuk
        if (!p.buyuk) { kayit.gw = p.width; kayit.gh = p.height; kayit.gx = p.x; kayit.gy = p.y }
    }
    Component.onCompleted: _sigdir()
    onWidthChanged: kayitZaman.restart()
    onHeightChanged: kayitZaman.restart()
    onXChanged: kayitZaman.restart()
    onYChanged: kayitZaman.restart()
    onVisibilityChanged: kayitZaman.restart()
    onClosing: _kaydet()
    Timer { id: kayitZaman; interval: 600; onTriggered: p._kaydet() }
    Shortcut { sequence: "Ctrl+W"; enabled: p.kapatKisayolu; onActivated: p.close() }

    // Menü çubuğu menüleri (macOS): [{ baslik: "Dosya", ogeler: [{ yazi, kisayol, eylem: function(){}, devre, tik } | { ayrac: true }] }]
    // Kabuk etkin pencerenin uygulamasına göre gösterir; tıklanan öğenin eylemi burada çağrılır.
    property var menuler: []
    readonly property string _belirtec: Math.random().toString(36).slice(2, 10)
    readonly property bool _menuVar: typeof Uyg !== "undefined" && Uyg !== null && typeof Uyg.menuBildir === "function"
    function _menuGonder() {
        if (!p._menuVar || !p.active) return
        var l = (p.menuler || []).map(function (m) {
            return { baslik: m.baslik, belirtec: p._belirtec, ogeler: (m.ogeler || []).map(function (o) {
                return o.ayrac ? { ayrac: true } : { yazi: o.yazi || "", kisayol: o.kisayol || "", devre: !!o.devre, tik: !!o.tik }
            }) }
        })
        Uyg.menuBildir(JSON.stringify(l))
    }
    onMenulerChanged: menuZaman.restart()
    onActiveChanged: if (active) menuZaman.restart()
    Timer { id: menuZaman; interval: 60; onTriggered: p._menuGonder() }
    Connections {
        target: p._menuVar ? Uyg : null
        ignoreUnknownSignals: true
        // yol: "<pencere belirteci>:<menü>/<öğe>" — yalnız menüsü gösterilen pencere yanıt verir
        function onMenuEylemi(yol) {
            var b = String(yol).split(":")
            if (b.length !== 2 || b[0] !== p._belirtec) return
            var s = b[1].split("/"), m = (p.menuler || [])[Number(s[0])]
            var o = m && m.ogeler ? m.ogeler[Number(s[1])] : null
            if (o && !o.devre && typeof o.eylem === "function") o.eylem()
        }
    }

    // Buzlu kenar çubuğu (macOS): KWin bulanıklığı varsa kenar çubuğunun arkası masaüstünü bulanık gösterir
    Bulanik {
        id: kbul
        pencere: p.kenarCubuguVar ? p : null
        yaricap: p.r
        bolgeler: [Qt.rect(0, 0, p.kenarGenislik + p.r, p.height)]
    }
    readonly property bool _buzlu: p.kenarCubuguVar && kbul.var_

    Rectangle {
        id: govde
        anchors.fill: parent
        radius: p.r
        color: p._buzlu ? "transparent" : Tema.zemin
        border.color: Tema.koyu ? "#55000000" : "#33000000"
        // Yarı saydam kenarın altında dolgu yoktur: büyütülmüş pencerede ekran kenarında duvar kâğıdı sızıyordu
        border.width: p.buyuk ? 0 : 1
        antialiasing: !p.buyuk

        // Buzlu kipte içerik alanının zemini ayrı çizilir (kenar çubuğunun altı saydam kalır)
        Rectangle {
            visible: p._buzlu && p._kenarYan
            x: kenar.width; width: parent.width - x; height: parent.height
            color: Tema.zemin
            topRightRadius: p.r; bottomRightRadius: p.r
        }

        // Dar pencerede açılan kenar çubuğunun arkasındaki karartma: dokununca kapanır
        Rectangle {
            z: 2
            anchors.fill: parent
            radius: p.r
            color: "#000000"
            opacity: p.dar && p.kenarAcik ? 0.28 : 0
            visible: opacity > 0
            Behavior on opacity { NumberAnimation { duration: 160 } }
            MouseArea { anchors.fill: parent; onClicked: p.kenarAcik = false }
        }

        // Kenar çubuğu (dar pencerede içeriğin üstünde açılır)
        Rectangle {
            id: kenar
            z: p.dar ? 3 : 0
            visible: p.kenarCubuguVar && (!p.dar || p.kenarAcik || kenarKay.running)
            x: p.dar && !p.kenarAcik ? -width : 0
            Behavior on x { enabled: p.dar; NumberAnimation { id: kenarKay; duration: 180; easing.type: Easing.OutCubic } }
            width: p._kenarG; height: parent.height
            color: p._buzlu && !p.dar ? (Tema.koyu ? "#B3262628" : "#BFE8E8EB") : Tema.kenarCubugu
            topLeftRadius: p.r; bottomLeftRadius: p.r
            topRightRadius: p.dar ? p.r : 0; bottomRightRadius: p.dar ? p.r : 0
            Item { id: kenarYer; anchors.fill: parent; anchors.topMargin: p.ustYukseklik }
            Rectangle { width: 1; height: parent.height; anchors.right: parent.right; color: Tema.cizgi; visible: !p.dar }
            // Dar pencerede: kenar çubuğunda bir öğe seçilince çubuk kapanır (arama alanına yazarken kapanmaz)
            TapHandler {
                enabled: p.dar
                gesturePolicy: TapHandler.ReleaseWithinBounds
                grabPermissions: PointerHandler.ApprovesTakeOverByAnything
                onTapped: kapatZaman.restart()
            }
            Timer { id: kapatZaman; interval: 220
                    onTriggered: { var f = p.activeFocusItem
                                   if (!(f && f.cursorPosition !== undefined)) p.kenarAcik = false } }
        }

        // Başlık / araç çubuğu
        Item {
            id: ust
            x: p._kenarYan ? kenar.width : 0
            width: parent.width - x; height: p.ustYukseklik
            clip: aracYer.x + aracYer.width > width
            DragHandler { target: null; grabPermissions: PointerHandler.CanTakeOverFromAnything
                          onActiveChanged: if (active) p.startSystemMove() }
            TapHandler { acceptedButtons: Qt.LeftButton
                         onDoubleTapped: { var e = Number(Sistem.ayarlar.cift_tik || 0); if (e === 0) p.buyutKucult(); else if (e === 1) p.showMinimized() } }
            // Sol başlangıç: kenar çubuğu yanda değilse trafik ışıklarından / kenar çubuğu düğmesinden sonra
            readonly property real solBas: p._kenarYan ? 14 : (kenarDugme.visible ? kenarDugme.x + kenarDugme.width + 8
                                                                : (isik.visible ? isik.x + isik.width + 18 : 14))
            // Dar pencerede sol araçlar ve başlık sağdaki araçların altına girmez: kendi alanında kırpılır
            Item {
                id: solKap
                x: ust.solBas
                width: Math.max(0, aracYer.x - x - 10); height: parent.height
                clip: solAracYer.width + (baslikK.visible ? baslikK.width + 10 : 0) > width
                Row {
                    id: solAracYer
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 4
                }
                Column {
                    id: baslikK
                    readonly property real yer: solKap.width - x
                    visible: p.baslikGoster && yer >= 48
                    anchors.verticalCenter: parent.verticalCenter
                    x: solAracYer.width + (solAracYer.width ? 10 : 0)
                    Text { text: p.title; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 14; font.weight: Font.Bold
                           width: Math.min(implicitWidth, baslikK.yer); elide: Text.ElideRight }
                    Text { visible: p.altBaslik !== ""; text: p.altBaslik; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 11
                           width: Math.min(implicitWidth, baslikK.yer); elide: Text.ElideRight }
                }
            }
            Row {
                id: aracYer
                // Sağa yaslı; sığmazsa sol araçların başlangıcını geçmez (taşan kısım pencere kenarında kırpılır)
                x: Math.max(ust.solBas, ust.width - width - 12)
                anchors.verticalCenter: parent.verticalCenter
                spacing: 6
            }
            Rectangle { width: parent.width; height: 1; anchors.bottom: parent.bottom; color: Tema.cizgi; opacity: 0.6 }
        }

        // Dar pencerede kenar çubuğunu açan düğme (trafik ışıklarının yanında)
        SimgeDugme {
            id: kenarDugme
            z: 4
            visible: p.dar
            x: isik.visible ? isik.x + isik.width + 12 : 10; y: (p.ustYukseklik - height) / 2
            width: p.tabletKipi ? 40 : 30; height: p.tabletKipi ? 36 : 28
            kod: 0xF06FD; boyut: p.tabletKipi ? 22 : 18
            secili: p.kenarAcik
            ad: p.kenarAcik ? "Kenar çubuğunu gizle" : "Kenar çubuğunu göster"
            ipucu: p.tabletKipi ? "" : ad          // dokunmatikte üzerinde kalan ipucu etiketi çıkmasın
            onTiklandi: p.kenarAcik = !p.kenarAcik
        }

        Isiklar {
            id: isik
            z: 4
            visible: !p.tabletKipi
            x: 18; y: (p.ustYukseklik - height) / 2
            aktif: p.active
            onKapat: p.close()
            onKucult: p.showMinimized()
            onBuyut: p.buyutKucult()
        }

        Item {
            id: icerikYer
            x: ust.x; y: p.ustYukseklik
            width: ust.width; height: parent.height - p.ustYukseklik
            clip: true
        }
    }

    // Kenarlardan boyutlandırma
    Repeater {
        model: p.buyuk || p.tabletKipi ? [] : [
            [Qt.LeftEdge, 0, 6, 6, -12, Qt.SizeHorCursor], [Qt.RightEdge, -6, 6, 6, -12, Qt.SizeHorCursor],
            [Qt.TopEdge, 6, 0, -12, 5, Qt.SizeVerCursor], [Qt.BottomEdge, 6, -6, -12, 6, Qt.SizeVerCursor],
            [Qt.TopEdge | Qt.LeftEdge, 0, 0, 10, 10, Qt.SizeFDiagCursor], [Qt.TopEdge | Qt.RightEdge, -10, 0, 10, 10, Qt.SizeBDiagCursor],
            [Qt.BottomEdge | Qt.LeftEdge, 0, -10, 10, 10, Qt.SizeBDiagCursor], [Qt.BottomEdge | Qt.RightEdge, -10, -10, 10, 10, Qt.SizeFDiagCursor]]
        MouseArea {
            required property var modelData
            x: modelData[1] < 0 ? p.width + modelData[1] : modelData[1]
            y: modelData[2] < 0 ? p.height + modelData[2] : modelData[2]
            width: modelData[3] <= 0 ? p.width + modelData[3] : modelData[3]
            height: modelData[4] <= 0 ? p.height + modelData[4] : modelData[4]
            cursorShape: modelData[5]
            onPressed: p.startSystemResize(modelData[0])
        }
    }

    // Tablet: iPad gibi ekran klavyesi. Yazı alanı ya da düğme dışında bir yere dokununca alan odağı bırakır (Qt yazı
    // girişini kapatır → klavye iner). Odaklı alana yeniden dokununca klavye gizlenmişse yeniden açılır (kabuk ana
    // ekrana dönerken ya da "klavyeyi gizle" ile kapatılmış olabilir). Dokunuşu yalnız izler, kimseden almaz.
    function _yaziAlani(o) { return o && o.cursorPosition !== undefined && o.readOnly !== undefined && !o.readOnly }
    function _klavyeDokunus(x, y) {
        var o = null, k = p.contentItem.children
        for (var i = k.length - 1; i >= 0 && !o; i--) {
            var c = k[i]
            if (c === klavyeIzci || !c.visible) continue
            var q = c.mapFromItem(p.contentItem, x, y)
            if (!c.contains(q)) continue
            o = c
            for (var r = o.childAt(q.x, q.y); r; r = o.childAt(q.x, q.y)) { q = r.mapFromItem(o, q.x, q.y); o = r }
        }
        for (var a = o; a; a = a.parent) {
            if (p._yaziAlani(a)) { if (a === p.activeFocusItem) Sistem.klavyeGoster(true); return }
            if (a.pressAndHoldInterval !== undefined && a.enabled) return       // MouseArea: düğme, liste satırı…
        }
        if (p._yaziAlani(p.activeFocusItem)) p.contentItem.forceActiveFocus()
    }
    Item {
        id: klavyeIzci
        anchors.fill: parent
        z: 1e6
        // Masaüstü Modunda da (yalnız dokunmatikte; fare/klavye etkilenmez): parmakla boş yere dokununca klavye iner
        visible: p._mobil
        TapHandler {
            acceptedDevices: PointerDevice.TouchScreen
            gesturePolicy: TapHandler.DragThreshold
            grabPermissions: PointerHandler.ApprovesTakeOverByAnything
            onTapped: (nokta) => p._klavyeDokunus(nokta.position.x, nokta.position.y)
        }
    }
}
