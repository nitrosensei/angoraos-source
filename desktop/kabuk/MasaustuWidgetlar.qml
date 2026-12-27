import QtQuick
import QtQuick.Effects
import Angora

// Masaüstü widget'ları (macOS Sonoma): duvar kâğıdının bulanığından cam, 90 px ızgaraya oturan serbest yerleşim,
// sürükleyerek taşıma, bir uygulama öndeyken tek renk (ayar: widget_soluk). Galeri açıkken aynı katman
// Katman penceresinde düzenleme kipinde (titreme + (−)) çizilir.
Item {
    id: m
    property bool duzenleme: false
    property bool gorunur: true
    property string ekran: ""                 // bu katmanın ekranı (her ekranın kendi widget yerleşimi)
    readonly property string ekranAd: ekran || kabuk.anaEkran
    readonly property var model: kabuk.wd.masaustuModel(ekranAd)
    readonly property var izgaraBoyu: kabuk.wd.izgara(ekranAd)
    readonly property real x0: 24
    readonly property real y0: kabuk.ustYukseklik + 22
    readonly property int hucre: kabuk.wd.hucre
    readonly property bool soluk: !duzenleme && kabuk.a.widget_soluk !== false && !!kabuk.etkinPencere
    // Masaüstü simgeleri için: widget'ların kapladığı alanlar (pencere koordinatı)
    readonly property var alanlar: {
        var l = [], md = m.model, _ = kabuk.wd.surum
        for (var i = 0; i < md.count; i++) {
            var o = md.get(i), t = kabuk.wd.tabanlar[o.b] || [158, 158]
            l.push(Qt.rect(x0 + o.sx * hucre, y0 + o.sy * hucre, t[0], t[1]))
        }
        return l
    }
    onWidthChanged: Qt.callLater(izgara)
    onEkranAdChanged: Qt.callLater(izgara)
    onHeightChanged: Qt.callLater(izgara)
    function izgara() {
        if (width <= 0) return
        // Dock bu ekranda değilse alt boşluk küçük kalır (laptop + harici ekran)
        var dockVar = kabuk.a.dock_ekran === "tum" || ekranAd === kabuk.anaEkran
        kabuk.wd.izgaraAyarla(ekranAd, Math.max(2, Math.floor((width - x0 - 12) / hucre)),
                              Math.max(2, Math.floor((height - y0 - (dockVar ? kabuk.dockBoyut + 30 : 20)) / hucre)))
    }

    // Duvar kâğıdının küçültülüp bulanıklaştırılmış kopyası: widget camı buradan örneklenir.
    Image {
        id: kucukDuvar
        anchors.fill: parent
        visible: false
        // Hafif kip: bulanık kopya hiç yüklenmez, widget'lar opak malzemeyle çizilir
        source: !Tema.hafif && kabuk.duvar(m.ekranAd) ? "file://" + kabuk.duvar(m.ekranAd) : ""
        sourceSize.width: 640
        fillMode: Image.PreserveAspectCrop
        asynchronous: true
    }
    MultiEffect {
        id: bulanik
        anchors.fill: parent
        source: kucukDuvar
        blurEnabled: true; blur: 1.0; blurMax: 48
        saturation: 0.25; brightness: Tema.koyu ? -0.04 : 0.05
        visible: false
        layer.enabled: !Tema.hafif
    }

    // Sürüklerken oturacağı yer
    Rectangle {
        id: yerGosterge
        visible: false
        radius: 22
        color: Tema.saydam("white", 0.12)
        border.width: 1.5; border.color: Tema.saydam("white", 0.55)
    }

    Repeater {
        model: m.model
        delegate: WidgetYuva {
            id: yuva
            required property int index
            required property string k
            required property string t
            required property string b
            required property string ic
            required property bool akilli
            required property int sx
            required property int sy
            ekranAd: m.ekranAd
            visible: m.duzenleme || !kabuk.wd.gizli(t)      // donanımı yoksa (ör. pilsiz bilgisayarda Piller) gizli
            oge: ({ k: k, t: t, b: b, ic: ic, akilli: akilli })
            hedef: "masaustu"
            malzeme: "duvar"; duvar: Tema.hafif ? null : bulanik
            duvarX: yuva.x; duvarY: yuva.y
            duzenleme: m.duzenleme
            gorunur: m.gorunur
            soluk: m.soluk
            basili: dh.active
            readonly property real hedefX: m.x0 + sx * m.hucre
            readonly property real hedefY: m.y0 + sy * m.hucre
            property real surX: 0
            property real surY: 0
            Binding on x { value: dh.active ? yuva.surX : yuva.hedefX; restoreMode: Binding.RestoreNone }
            Binding on y { value: dh.active ? yuva.surY : yuva.hedefY; restoreMode: Binding.RestoreNone }
            Behavior on x { enabled: !dh.active; NumberAnimation { duration: 260; easing.type: Easing.OutCubic } }
            Behavior on y { enabled: !dh.active; NumberAnimation { duration: 260; easing.type: Easing.OutCubic } }
            z: dh.active ? 50 : 1
            DragHandler {
                id: dh
                target: null
                dragThreshold: 6
                property point bas
                onActiveChanged: {
                    if (active) { bas = Qt.point(yuva.hedefX, yuva.hedefY); yuva.surX = bas.x; yuva.surY = bas.y; return }
                    yerGosterge.visible = false
                    kabuk.wd.konumla(yuva.k, Math.round((yuva.surX - m.x0) / m.hucre), Math.round((yuva.surY - m.y0) / m.hucre))
                }
                onTranslationChanged: {
                    if (!active) return
                    yuva.surX = bas.x + translation.x; yuva.surY = bas.y + translation.y
                    var cx = Math.max(0, Math.min(m.izgaraBoyu[0] - kabuk.wd.hucreBoyu[yuva.b][0], Math.round((yuva.surX - m.x0) / m.hucre)))
                    var cy = Math.max(0, Math.min(m.izgaraBoyu[1] - kabuk.wd.hucreBoyu[yuva.b][1], Math.round((yuva.surY - m.y0) / m.hucre)))
                    yerGosterge.x = m.x0 + cx * m.hucre; yerGosterge.y = m.y0 + cy * m.hucre
                    yerGosterge.width = yuva.width; yerGosterge.height = yuva.height
                    yerGosterge.visible = true
                }
            }
        }
    }
}
