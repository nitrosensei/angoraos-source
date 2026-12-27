import QtQuick
import QtQuick.Effects
import Angora

// Bir widget yuvası: cam / duvar malzemesi, yuvarlatılmış köşe maskesi, (masaüstünde) gölge ve tek renk solma,
// akıllı yığın, düzenleme kipinde titreme ve (−) düğmesi, sağ tık menüsü.
Item {
    id: yv
    property var oge: ({})            // { k, t, b, ic (yığın JSON), akilli }
    property string hedef: "merkez"
    property string ekranAd: ""       // masaüstü: widget'ın bulunduğu ekran (menü ve ayar sayfası orada açılır)
    property real olcek: 1
    property bool duzenleme: false
    property bool onizleme: false
    property bool gorunur: true
    property bool soluk: false        // masaüstü: bir uygulama öndeyken tek renk
    property string malzeme: "cam"    // "cam" | "duvar"
    property Item duvar: null         // malzeme "duvar" iken bulanık duvar kâğıdı
    property real duvarX: 0           // yuvanın duvar kâğıdındaki konumu
    property real duvarY: 0
    property bool golge: malzeme === "duvar" && !Tema.hafif      // Hafif kip: gölge katmanı (ayrı doku) yok
    property bool basili: false       // sürüklenirken hafif büyür

    readonly property bool yigin: oge.t === "yigin"
    readonly property var yiginOgeleri: yigin && oge.ic ? JSON.parse(oge.ic) : []
    readonly property var taban: kabuk.wd.tabanlar[oge.b] || [158, 158]
    readonly property real ra: 22 * olcek
    width: taban[0] * olcek; height: taban[1] * olcek
    scale: basili ? 1.04 : 1
    Behavior on scale { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }

    // ── Gölge (yalnız masaüstü; malzeme opak olduğu için altı görünmez) ──
    Rectangle {
        anchors.fill: govde; radius: yv.ra; color: "#000000"; visible: yv.golge
        layer.enabled: yv.golge
        layer.effect: MultiEffect { shadowEnabled: true; shadowColor: "#000000"; shadowOpacity: yv.basili ? 0.5 : 0.32
                                    shadowBlur: 1; blurMax: 32; shadowVerticalOffset: yv.basili ? 10 : 5; autoPaddingEnabled: true }
    }

    Item {
        id: govde
        anchors.fill: parent
        layer.enabled: true
        layer.smooth: true
        layer.effect: MultiEffect {
            maskEnabled: true; maskSource: maske; maskThresholdMin: 0.5; maskSpreadAtMin: 1.0
            saturation: yv.soluk ? -1.0 : 0.0
            brightness: yv.soluk ? (Tema.koyu ? -0.05 : 0.04) : 0
            Behavior on saturation { NumberAnimation { duration: 450 } }
        }

        // Malzeme: panellerde buzlu cam, masaüstünde duvar kâğıdının bulanığı + ton
        Rectangle {
            anchors.fill: parent
            visible: yv.malzeme !== "duvar" || !yv.duvar
            color: Tema.koyu ? "#F2262628" : "#F5FAFAFC"
        }
        ShaderEffectSource {
            anchors.fill: parent
            visible: yv.malzeme === "duvar" && !!yv.duvar
            sourceItem: visible ? yv.duvar : null
            sourceRect: Qt.rect(yv.duvarX, yv.duvarY, yv.width, yv.height)
            live: true
        }
        Rectangle {
            anchors.fill: parent
            visible: yv.malzeme === "duvar" && !!yv.duvar
            color: Tema.koyu ? Qt.rgba(0.10, 0.10, 0.11, yv.soluk ? 0.42 : 0.5) : Qt.rgba(1, 1, 1, yv.soluk ? 0.42 : 0.55)
        }

        WidgetIcerik {
            visible: !yv.yigin
            enabled: !yv.duzenleme
            k: yv.oge.k || ""; t: yv.oge.t || ""; b: yv.oge.b || "k"
            hedef: yv.hedef; ekranAd: yv.ekranAd; olcek: yv.olcek; gorunur: yv.gorunur && !yv.yigin; onizleme: yv.onizleme; arkaplanda: yv.soluk
        }

        // Akıllı Yığın: dikey kaydırarak widget'lar arasında geçilir
        ListView {
            id: yiginListe
            visible: yv.yigin
            anchors.fill: parent
            enabled: !yv.duzenleme
            model: yv.yiginOgeleri
            orientation: ListView.Vertical
            snapMode: ListView.SnapOneItem
            highlightRangeMode: ListView.StrictlyEnforceRange
            boundsBehavior: Flickable.StopAtBounds
            highlightMoveDuration: 380
            interactive: count > 1
            clip: true
            delegate: WidgetIcerik {
                required property var modelData
                required property int index
                k: modelData.k; t: modelData.t; b: yv.oge.b || "k"
                hedef: yv.hedef; ekranAd: yv.ekranAd; olcek: yv.olcek; onizleme: yv.onizleme; arkaplanda: yv.soluk
                gorunur: yv.gorunur && ListView.isCurrentItem
            }
            // Akıllı döndürme: panel her açıldığında günün saatine / çalan müziğe göre en uygun widget
            function akilliSec() {
                if (!yv.yigin || yv.oge.akilli === false || count < 2) return
                var l = yv.yiginOgeleri, sa = new Date().getHours(), tercih
                if (sa >= 6 && sa < 11) tercih = ["hava", "takvim", "namaz", "hatirlaticilar"]
                else if (sa >= 11 && sa < 18) tercih = ["takvim", "hatirlaticilar", "hava", "doviz"]
                else if (sa >= 18 && sa < 23) tercih = ["fotograflar", "muzik", "hava", "takvim"]
                else tercih = ["saat", "fotograflar", "takvim"]
                for (var i = 0; i < tercih.length; i++)
                    for (var j = 0; j < l.length; j++) if (l[j].t === tercih[i]) { positionViewAtIndex(j, ListView.Beginning); currentIndex = j; return }
            }
        }
        // Yığın sayfa noktaları (sağ kenar)
        Column {
            visible: yv.yigin && yiginListe.count > 1 && (yiginFare.containsMouse || yiginListe.moving)
            anchors.right: parent.right; anchors.rightMargin: 5 * yv.olcek; anchors.verticalCenter: parent.verticalCenter
            spacing: 4
            Repeater {
                model: yiginListe.count
                delegate: Rectangle { required property int index
                    width: 5; height: 5; radius: 2.5
                    color: index === yiginListe.currentIndex ? (Tema.koyu ? "#F0FFFFFF" : "#CC000000") : (Tema.koyu ? "#55FFFFFF" : "#40000000") }
            }
        }
        MouseArea { id: yiginFare; anchors.fill: parent; hoverEnabled: true; acceptedButtons: Qt.NoButton; visible: yv.yigin }
    }
    onGorunurChanged: if (gorunur) yiginListe.akilliSec()
    Component.onCompleted: yiginListe.akilliSec()

    Rectangle { id: maske; anchors.fill: parent; radius: yv.ra; visible: false; layer.enabled: true; antialiasing: true }
    // İnce kenar çizgisi (cam üzerinde derinlik)
    Rectangle {
        anchors.fill: parent; radius: yv.ra; color: "transparent"
        border.width: 1; border.color: Tema.koyu ? "#1AFFFFFF" : (yv.malzeme === "duvar" ? "#33FFFFFF" : "#12000000")
    }

    // ── Düzenleme kipi: titreme, (−), dokununca ayar ──
    SequentialAnimation on rotation {
        running: yv.duzenleme && !yv.basili
        loops: Animation.Infinite
        alwaysRunToEnd: false
        NumberAnimation { to: -0.7; duration: 120 + Math.random() * 40; easing.type: Easing.InOutSine }
        NumberAnimation { to: 0.7; duration: 120 + Math.random() * 40; easing.type: Easing.InOutSine }
        onRunningChanged: if (!running) yv.rotation = 0
    }
    MouseArea {
        anchors.fill: parent
        visible: yv.duzenleme
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        cursorShape: Qt.PointingHandCursor
        onClicked: (m) => {
            if (m.button === Qt.RightButton) { var p = mapToItem(null, m.x, m.y); yv.menu(p.x, p.y) }
            else kabuk.widgetAyarAc(yv.hedef, yv.oge.k, yv.ekranAd)
        }
    }
    Rectangle {
        visible: yv.duzenleme && !yv.basili
        x: -7; y: -7; width: 22; height: 22; radius: 11
        color: eksiFare.pressed ? (Tema.koyu ? "#6A6A6E" : "#C7C7CC") : (Tema.koyu ? "#545458" : "#E5E5EA")
        border.width: 0.5; border.color: Tema.koyu ? "#40000000" : "#26000000"
        Rectangle { width: 10; height: 2; radius: 1; anchors.centerIn: parent; color: Tema.koyu ? "#FFFFFF" : "#1D1D1F" }
        MouseArea { id: eksiFare; anchors.fill: parent; anchors.margins: -4; onClicked: kabuk.wd.kaldir(yv.hedef, yv.oge.k) }
    }

    // ── Sağ tık menüsü (normal kip) ──
    TapHandler {
        enabled: !yv.duzenleme && !yv.onizleme
        acceptedButtons: Qt.RightButton
        onTapped: (nokta) => { yv.menu(nokta.scenePosition.x, nokta.scenePosition.y) }
    }
    function menu(sx, sy) {
        if (onizleme || !oge.k) return
        var m = yigin ? null : kabuk.wd.manifest(oge.t)
        var boyutlar = yigin ? ["k", "o", "b"] : (m ? m.boyutlar : ["k"])
        var h = hedef, k = oge.k, ek = ekranAd
        var l = []
        if (yigin) l.push({ yazi: "Yığını Düzenle…", eylem: function () { kabuk.widgetAyarAc(h, k, ek) } })
        else if (m && (m.ayarlar || []).length) l.push({ yazi: "“" + m.ad + "” Widget'ını Düzenle…", eylem: function () { kabuk.widgetAyarAc(h, k, ek) } })
        if (boyutlar.length > 1) {
            l.push({ ayrac: true })
            boyutlar.forEach(function (b) {
                if (b === "cb" && h !== "masaustu") return
                l.push({ yazi: kabuk.wd.boyutAdlari[b], tik: oge.b === b, eylem: function () { kabuk.wd.boyutla(h, k, b) } })
            })
        }
        // Aynı boyuttaki bir widget'la yığın oluştur
        if (!yigin && h !== "masaustu") {
            var md = kabuk.wd.model(h), adaylar = []
            for (var i = 0; i < md.count; i++) {
                var o = md.get(i)
                if (o.k !== k && o.b === oge.b) {
                    var om = o.t === "yigin" ? { ad: "Akıllı Yığın" } : kabuk.wd.manifest(o.t)
                    ;(function (hk, ad) { adaylar.push({ yazi: ad, eylem: function () { kabuk.wd.yiginla(h, hk, k) } }) })(o.k, om ? om.ad : o.t)
                }
            }
            if (adaylar.length) l.push({ yazi: "Yığına Ekle", alt: adaylar })
        }
        l.push({ ayrac: true })
        l.push({ yazi: yigin ? "Yığını Kaldır" : "Widget'ı Kaldır", tehlike: true, eylem: function () { kabuk.wd.kaldir(h, k) } })
        l.push({ ayrac: true })
        l.push({ yazi: "Widget'ları Düzenle…", eylem: function () { kabuk.galeriAc(h, ek) } })
        kabuk.widgetMenu(sx, sy, l, h, ek)
    }
}
