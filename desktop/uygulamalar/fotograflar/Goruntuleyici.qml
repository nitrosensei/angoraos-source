import QtQuick
import QtQuick.Window
import Angora

// Tam ekran görüntüleyici (iPadOS Fotoğraflar): ızgaradaki kareden büyüyerek açılır, aşağı kaydırınca küçülerek
// kareye geri döner. Yana kaydırarak geçiş, iki parmakla / çift dokunarak yakınlaştırma, yukarı kaydırınca bilgi.
// Tek dokunuş arayüzü gizler (zemin siyaha döner). Alt şeritte küçük resimlerle hızlı gezinti.
Item {
    id: v
    anchors.fill: parent
    visible: false
    z: 50
    property var p: null                  // Ana pencere (eylemler)
    property var model: null
    property int indeks: -1
    property var oge: ({})
    property bool arayuz: true
    property bool acik: false
    property bool silinenler: false
    property var hucreBul: null           // function(indeks) → ızgaradaki kare (dönüş animasyonu için)
    property string geriYazi: "Kitaplık"
    property real karartma: 0
    property Item _kaynakHucre: null
    readonly property bool tablet: p ? p.tabletKipi : false
    readonly property real ustH: tablet ? 60 : 54
    readonly property Item sayfa: lv.currentItem

    function oranli(oran) {
        var w = v.width, h = v.height
        if (oran <= 0) oran = 1
        return oran >= w / h ? Qt.rect(0, (h - w / oran) / 2, w, w / oran) : Qt.rect((w - h * oran) / 2, 0, h * oran, h)
    }
    function ac(model_, i, hucre) {
        if (!model_ || i < 0) return
        model = model_
        indeks = i
        oge = model.oge(i)
        arayuz = true
        visible = true
        acik = true
        lv.positionViewAtIndex(i, ListView.Beginning)
        lv.currentIndex = i
        lv.opacity = 0
        var hedef = oranli(oge.oran)
        hero.kaynak = oge.kucuk
        if (hucre && !Tema.azHareket) {
            var r = hucre.mapToItem(v, 0, 0, hucre.width, hucre.height)
            _kaynakHucre = hucre
            hucre.opacity = 0
            hero.x = r.x; hero.y = r.y; hero.width = r.width; hero.height = r.height
        } else {
            hero.x = hedef.x + hedef.width * 0.04; hero.y = hedef.y + hedef.height * 0.04
            hero.width = hedef.width * 0.92; hero.height = hedef.height * 0.92
        }
        hero.visible = true
        hAnim.hedef = hedef
        hAnim.kapaniyor = false
        hAnim.restart()
        v.forceActiveFocus()
    }
    function kapat() {
        if (!acik) return
        acik = false
        if (sayfa && sayfa.videoDurdur) sayfa.videoDurdur()
        var bas = sayfa ? sayfa.gorunenAlan() : oranli(oge.oran)
        hero.kaynak = oge.kucuk
        hero.x = bas.x; hero.y = bas.y; hero.width = bas.width; hero.height = bas.height
        hero.visible = true
        lv.opacity = 0
        var c = hucreBul ? hucreBul(indeks) : null
        if (c && !Tema.azHareket) {
            var r = c.mapToItem(v, 0, 0, c.width, c.height)
            _kaynakHucre = c
            c.opacity = 0
            hAnim.hedef = r
        } else {
            hAnim.hedef = Qt.rect(bas.x + bas.width * 0.1, bas.y + bas.height * 0.1, bas.width * 0.8, bas.height * 0.8)
            hAnim.soluk = true
        }
        hAnim.kapaniyor = true
        hAnim.restart()
        bilgiPaneli.kapat()
    }
    function bilgiAc() { bilgiPaneli.ac() }
    function git(i) { if (model && i >= 0 && i < model.sayi) lv.currentIndex = i }

    Keys.onEscapePressed: kapat()
    Keys.onLeftPressed: git(lv.currentIndex - 1)
    Keys.onRightPressed: git(lv.currentIndex + 1)
    Keys.onSpacePressed: if (sayfa && sayfa.videoOynatDurdur) sayfa.videoOynatDurdur()
    Keys.onDeletePressed: if (p) p.silSor([oge.yol])
    Keys.onPressed: (e) => {
        if (e.key === Qt.Key_I && !e.modifiers) { bilgiPaneli.degistir(); e.accepted = true }
        else if (e.key === Qt.Key_Period) { p.favoriDegistir([oge.yol], !oge.favori); e.accepted = true }
        else if (e.key === Qt.Key_Return && !silinenler && !oge.video) { p.duzenle(oge.yol); e.accepted = true }
    }

    Rectangle {
        anchors.fill: parent
        color: v.arayuz ? Tema.zemin : "black"
        opacity: v.karartma
        Behavior on color { ColorAnimation { duration: 200 } }
    }

    ListView {
        id: lv
        anchors.fill: parent
        model: v.model
        orientation: ListView.Horizontal
        snapMode: ListView.SnapOneItem
        highlightRangeMode: ListView.StrictlyEnforceRange
        preferredHighlightBegin: 0; preferredHighlightEnd: width
        highlightMoveDuration: 240
        boundsBehavior: Flickable.StopAtBounds
        spacing: 24
        cacheBuffer: width + 24
        interactive: v.acik && !(currentItem && (currentItem.yakin || currentItem.dikeyAktif))
        flickDeceleration: 4000
        onCurrentIndexChanged: if (v.acik && currentIndex >= 0 && v.model) {
            v.indeks = currentIndex
            v.oge = v.model.oge(currentIndex)
        }
        onCountChanged: if (v.acik && count === 0) v.kapat()
        delegate: Sayfa { v_: v; liste: lv }
    }

    // Açılış/kapanış geçişinde kareden büyüyen ya da kareye küçülen resim
    Item {
        id: hero
        property string kaynak
        visible: false
        clip: true
        z: 3
        Image {
            anchors.fill: parent
            source: hero.kaynak
            fillMode: Image.PreserveAspectCrop
            sourceSize.width: 512; sourceSize.height: 512
            asynchronous: false
        }
    }
    ParallelAnimation {
        id: hAnim
        property rect hedef
        property bool kapaniyor: false
        property bool soluk: false
        NumberAnimation { target: hero; property: "x"; to: hAnim.hedef.x; duration: Tema.sure(330); easing.type: Easing.OutQuint }
        NumberAnimation { target: hero; property: "y"; to: hAnim.hedef.y; duration: Tema.sure(330); easing.type: Easing.OutQuint }
        NumberAnimation { target: hero; property: "width"; to: hAnim.hedef.width; duration: Tema.sure(330); easing.type: Easing.OutQuint }
        NumberAnimation { target: hero; property: "height"; to: hAnim.hedef.height; duration: Tema.sure(330); easing.type: Easing.OutQuint }
        NumberAnimation { target: v; property: "karartma"; to: hAnim.kapaniyor ? 0 : 1; duration: Tema.sure(280); easing.type: Easing.OutCubic }
        NumberAnimation { target: hero; property: "opacity"; from: 1; to: hAnim.soluk ? 0 : 1; duration: Tema.sure(300) }
        onFinished: {
            if (v._kaynakHucre) { v._kaynakHucre.opacity = 1; v._kaynakHucre = null }
            hero.visible = false; hero.opacity = 1; hAnim.soluk = false
            if (hAnim.kapaniyor) { v.visible = false; v.model = null; v.indeks = -1; if (v.p) v.p.goruntuleyiciKapandi() }
            else lv.opacity = 1
        }
    }

    // ── Üst çubuk ──────────────────────────────────────────────
    Rectangle {
        id: ust
        width: parent.width; height: v.ustH
        color: Tema.koyu ? "#E61E1E20" : "#EDF5F5F7"
        opacity: v.arayuz && v.acik ? 1 : 0
        visible: opacity > 0
        Behavior on opacity { NumberAnimation { duration: 180 } }
        Rectangle { width: parent.width; height: 1; anchors.bottom: parent.bottom; color: Tema.cizgi; opacity: 0.6 }
        DragHandler { target: null; enabled: !v.tablet; onActiveChanged: if (active && v.p) v.p.startSystemMove() }
        Item {
            id: geri
            x: 8; height: parent.height
            width: geriSatir.width + 8
            Row {
                id: geriSatir
                anchors.verticalCenter: parent.verticalCenter
                Simge { kod: 0xF0141; boyut: 30; color: Tema.vurgu; anchors.verticalCenter: parent.verticalCenter }
                Text { text: v.geriYazi; color: Tema.vurgu; font.family: Tema.yazi; font.pixelSize: 16; anchors.verticalCenter: parent.verticalCenter
                       visible: v.width > 560; elide: Text.ElideRight; width: Math.min(implicitWidth, 140) }
            }
            MouseArea { anchors.fill: parent; onClicked: v.kapat() }
            Accessible.role: Accessible.Button; Accessible.name: "Geri: " + v.geriYazi
        }
        Column {
            anchors.centerIn: parent
            width: Math.max(0, Math.min(parent.width - 2 * Math.max(geri.width + 20, sagAraclar.width + 20), 360))
            Text { width: parent.width; horizontalAlignment: Text.AlignHCenter; elide: Text.ElideRight
                   text: v.oge.gunYazi || ""; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 15; font.weight: Font.Bold }
            Text { width: parent.width; horizontalAlignment: Text.AlignHCenter; elide: Text.ElideRight
                   text: v.silinenler ? (v.oge.kalan + " gün sonra silinecek") : (v.oge.saatYazi || "")
                   color: v.silinenler ? Tema.kirmizi : Tema.metin2; font.family: Tema.yazi; font.pixelSize: 12 }
        }
        Row {
            id: sagAraclar
            anchors.right: parent.right; anchors.rightMargin: 10; anchors.verticalCenter: parent.verticalCenter
            spacing: v.tablet ? 8 : 4
            component Eylem: SimgeDugme {
                width: v.tablet ? 44 : 34; height: v.tablet ? 44 : 32; boyut: v.tablet ? 23 : 19
            }
            Eylem { visible: !v.silinenler; kod: Tema.i.paylas; ad: "Paylaş"; ipucu: v.tablet ? "" : "Paylaş"
                    onTiklandi: { var q = mapToItem(null, 0, height + 4); v.p.paylasMenusu([v.oge.yol], q.x, q.y) } }
            Eylem { visible: !v.silinenler; kod: v.oge.favori ? 0xF02D1 : 0xF02D5; ad: v.oge.favori ? "Favorilerden çıkar" : "Favorilere ekle"
                    ipucu: v.tablet ? "" : ad
                    onTiklandi: { v.p.favoriDegistir([v.oge.yol], !v.oge.favori); v.oge = v.model.oge(v.indeks) } }
            Eylem { kod: 0xF02FC; secili: bilgiPaneli.acik; ad: "Bilgi"; ipucu: v.tablet ? "" : "Bilgi (I)"; onTiklandi: bilgiPaneli.degistir() }
            Eylem { visible: !v.silinenler && !v.oge.video && v.p && v.p.duzenlemeVar; kod: 0xF062E; ad: "Düzenle"; ipucu: v.tablet ? "" : "Düzenle"
                    onTiklandi: v.p.duzenle(v.oge.yol) }
            Eylem { visible: !v.silinenler; kod: Tema.i.cop; ad: "Sil"; ipucu: v.tablet ? "" : "Sil"; onTiklandi: v.p.silSor([v.oge.yol]) }
            Dugme { visible: v.silinenler; yazi: "Kurtar"; anchors.verticalCenter: parent.verticalCenter; onTiklandi: Fotograflar.kurtar([v.oge.yol]) }
            Dugme { visible: v.silinenler; yazi: "Sil"; tehlike: true; anchors.verticalCenter: parent.verticalCenter; onTiklandi: v.p.kaliciSor([v.oge.yol]) }
        }
    }

    // ── Alt şerit: küçük resimlerle gezinti ────────────────────
    Rectangle {
        id: serit
        anchors.bottom: parent.bottom
        width: parent.width; height: 64
        color: Tema.koyu ? "#E61E1E20" : "#EDF5F5F7"
        opacity: v.arayuz && v.acik && v.model && v.model.sayi > 1 && !(v.sayfa && v.sayfa.video) ? 1 : 0
        visible: opacity > 0
        Behavior on opacity { NumberAnimation { duration: 180 } }
        Rectangle { width: parent.width; height: 1; color: Tema.cizgi; opacity: 0.6 }
        ListView {
            id: sl
            anchors.fill: parent; anchors.topMargin: 10; anchors.bottomMargin: 10
            orientation: ListView.Horizontal
            model: serit.visible ? v.model : null
            spacing: 2
            onModelChanged: Qt.callLater(function () { sl.currentIndex = v.indeks; sl.positionViewAtIndex(v.indeks, ListView.Center) })
            Connections { target: v; function onIndeksChanged() { if (!sl.moving) sl.currentIndex = v.indeks } }
            highlightRangeMode: ListView.StrictlyEnforceRange
            preferredHighlightBegin: width / 2 - 22; preferredHighlightEnd: width / 2 + 22
            highlightMoveDuration: 200
            onCurrentIndexChanged: if (moving || dragging) v.git(currentIndex)
            onMovementEnded: v.git(currentIndex)
            delegate: Item {
                id: sk
                required property int index
                required property string kucuk
                readonly property bool cari: index === v.indeks
                width: cari ? 44 : 30; height: sl.height
                Behavior on width { NumberAnimation { duration: 160 } }
                Image {
                    anchors.fill: parent; anchors.leftMargin: sk.cari ? 4 : 0; anchors.rightMargin: sk.cari ? 4 : 0
                    source: sk.kucuk; fillMode: Image.PreserveAspectCrop; asynchronous: true
                    sourceSize.width: 192; sourceSize.height: 192; clip: true
                }
                MouseArea { anchors.fill: parent; onClicked: v.git(sk.index) }
            }
        }
    }

    BilgiPaneli {
        id: bilgiPaneli
        v_: v
        yol: v.oge.yol || ""
    }
}
