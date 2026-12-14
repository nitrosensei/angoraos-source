import QtQuick
import QtQuick.Controls.Basic as C

// Bağlam menüsü. Kullanım: menu.goster(x, y, [{yazi:"Aç", eylem: fn}, {ayrac:true}, {yazi:"Alt", alt:[...]}], hiza)
// Öğe alanları: yazi, eylem, simge (MDI kodu), uygSimge (tema adı), kisayol, devre (pasif), tik (onay işareti), alt (alt menü)
// Genişlik en uzun öğeye göre ölçülür (yazı boyutu ayarı dahil), ekrana sığmayan çok uzun yazılar ortadan "…" ile
// kısalır ve tam hâli ipucunda görünür. hiza (isteğe bağlı): { ortaX, altY } — menü ortaX'e ortalanır, alt kenarı altY'de
// durur (Dock gibi); verilmezse (x, y) sol üst köşedir. Her durumda ekran kenarlarından içeri kayar.
C.Popup {
    id: m
    property var ogeler: []
    property int genislik: 200                    // en küçük genişlik
    readonly property int satir: Math.max(26, Tema.yz(26))
    // Üst sınır: ekran genişliğinin ~%40'ı (en az 260 px), hiçbir koşulda ekrandan geniş değil
    readonly property int enCokGenislik: enCok()
    function enCok() { var g = parent ? parent.width : 800; return Math.min(Math.max(260, g * 0.4), g - 16) }
    padding: 5
    width: genislik
    closePolicy: C.Popup.CloseOnEscape | C.Popup.CloseOnPressOutside
    // Klavye: ↑/↓ öğeler arasında, Enter/Boşluk seçer, → alt menüyü açar, Esc kapatır. Sesli Anlatım odaktaki öğeyi okur.
    property int klavye: -1
    focus: true
    function ilerle(yon) {
        var n = ogeler.length
        for (var k = 1; k <= n; k++) {
            var i = ((klavye < 0 ? (yon > 0 ? -1 : n) : klavye) + yon * k + n * 2) % n
            if (!ogeler[i].ayrac && !ogeler[i].devre) { klavye = i; var o = tekrar.itemAt(i); if (o) o.forceActiveFocus(Qt.TabFocusReason); return }
        }
    }
    function etkinlestir(i) {
        if (i < 0 || i >= ogeler.length) return
        var o = ogeler[i]
        if (o.ayrac || o.devre) return
        if (o.alt) { var d = tekrar.itemAt(i); altMenu.goster(m.x + m.width - 4, m.y + (d ? d.y : 0), o.alt); return }
        m.close()
        if (o.eylem) o.eylem()
    }
    // Kısalan öğenin tam hâli: menüyle aynı görünüm, çok uzunsa satır kaydırır (ekrandan taşmaz)
    component Ipucu: C.ToolTip {
        id: ip
        padding: 6
        width: Math.min(implicitWidth, Math.max(240, (m.parent ? m.parent.width : 800) * 0.6))
        contentItem: Text { text: ip.text; font: ip.font; color: Tema.metin; wrapMode: Text.Wrap }
        background: Rectangle { radius: 7; color: Tema.koyu ? "#F22C2C2E" : "#F7F6F6F8"; border.color: Tema.koyu ? "#40FFFFFF" : "#22000000" }
    }
    // Yazı ölçümü: menü genişliği en uzun öğe + simge + kısayol / alt menü oku
    TextMetrics { id: olcYazi; font.family: Tema.yazi; font.pixelSize: Tema.yz(13) }
    TextMetrics { id: olcKisa; font.family: Tema.yazi; font.pixelSize: Tema.yz(12) }
    function olc(liste, enAz, enCok) {
        var g = 0
        for (var i = 0; i < liste.length; i++) {
            var o = liste[i]
            if (o.ayrac) continue
            olcYazi.text = o.yazi || ""
            var w = 22 + (o.uygSimge || o.simge ? Tema.yz(16) + 7 : 0) + olcYazi.advanceWidth + 16
            if (o.alt) w += Tema.yz(18)
            else if (o.kisayol) { olcKisa.text = o.kisayol; w += olcKisa.advanceWidth + 10 }
            g = Math.max(g, w)
        }
        return Math.ceil(Math.max(enAz, Math.min(enCok, g + 10)))
    }
    // Menü katmanı (layer-shell) yeni görünür olduğunda boyutunu bir an sonra alır: o zaman konum yeniden hesaplanır,
    // yoksa menü küçük ilk boyuta göre sıkıştırılıp yanlış yerde açılıyordu
    property var _istek: null
    Connections {
        target: m.parent
        function onWidthChanged() { m._yerlestir() }
        function onHeightChanged() { m._yerlestir() }
    }
    function _yerlestir() {
        if (!visible || !_istek) return
        var r = _istek, ust = parent
        width = olc(ogeler, genislik, enCok())        // üst sınır da katman boyutuna bağlı
        var px = r.hiza && r.hiza.ortaX !== undefined ? r.hiza.ortaX - width / 2 : r.gx
        var py = r.hiza && r.hiza.altY !== undefined ? r.hiza.altY - r.h : r.gy
        x = Math.max(8, Math.min(px, ust.width - width - 8))
        y = Math.max(8, Math.min(py, ust.height - r.h - 8))
    }
    function goster(gx, gy, liste, hiza) {
        klavye = -1
        ogeler = liste
        var ust = parent
        var w = olc(liste, genislik, enCok()), h = 0
        width = w
        for (var i = 0; i < liste.length; i++) h += liste[i].ayrac ? 9 : satir
        h += 10
        var px = hiza && hiza.ortaX !== undefined ? hiza.ortaX - w / 2 : gx
        var py = hiza && hiza.altY !== undefined ? hiza.altY - h : gy
        x = Math.max(8, Math.min(px, ust.width - w - 8))
        y = Math.max(8, Math.min(py, ust.height - h - 8))
        _istek = { gx: gx, gy: gy, hiza: hiza, h: h }
        open()
    }
    enter: Transition { NumberAnimation { property: "opacity"; from: 0; to: 1; duration: 90 } }
    exit: Transition { NumberAnimation { property: "opacity"; from: 1; to: 0; duration: 120 } }
    background: Cam { radius: 10 }
    onOpened: icerik.forceActiveFocus()
    contentItem: Column {
        id: icerik
        focus: true
        Accessible.role: Accessible.PopupMenu
        Keys.onDownPressed: m.ilerle(1)
        Keys.onUpPressed: m.ilerle(-1)
        Keys.onReturnPressed: m.etkinlestir(m.klavye)
        Keys.onEnterPressed: m.etkinlestir(m.klavye)
        Keys.onSpacePressed: m.etkinlestir(m.klavye)
        Keys.onRightPressed: if (m.klavye >= 0 && m.ogeler[m.klavye].alt) m.etkinlestir(m.klavye)
        Repeater {
            id: tekrar
            model: m.ogeler
            delegate: Item {
                id: oge
                required property var modelData
                required property int index
                width: m.width - 10
                height: modelData.ayrac ? 9 : m.satir
                Accessible.role: modelData.ayrac ? Accessible.Separator : Accessible.MenuItem
                Accessible.name: (modelData.yazi || "") + (modelData.kisayol ? ", " + modelData.kisayol : "")
                Accessible.checkable: modelData.tik !== undefined
                Accessible.checked: modelData.tik === true
                Accessible.focusable: !modelData.ayrac
                Accessible.onPressAction: m.etkinlestir(index)
                readonly property bool vurgulu: fa.containsMouse || (m.klavye === index && activeFocus)
                Rectangle { visible: !!oge.modelData.ayrac; width: parent.width - 16; x: 8; height: 1; anchors.verticalCenter: parent.verticalCenter; color: Tema.cizgi }
                Rectangle {
                    visible: !oge.modelData.ayrac
                    anchors.fill: parent; radius: 5
                    color: oge.vurgulu && !oge.modelData.devre ? Tema.vurgu : "transparent"
                    Simge { id: tik; visible: oge.modelData.tik === true; kod: Tema.i.tik; boyut: Tema.yz(13); x: 6; anchors.verticalCenter: parent.verticalCenter
                            color: oge.vurgulu ? "white" : Tema.metin }
                    Row {
                        id: solTaraf
                        x: 22; anchors.verticalCenter: parent.verticalCenter; spacing: 7
                        UygSimge { id: osim; visible: !!oge.modelData.uygSimge; ad: oge.modelData.uygSimge || ""; boyut: Tema.yz(16); anchors.verticalCenter: parent.verticalCenter }
                        Simge { id: osim2; visible: !!oge.modelData.simge; kod: oge.modelData.simge || 0; boyut: Tema.yz(15); anchors.verticalCenter: parent.verticalCenter
                                color: oge.modelData.renk ? oge.modelData.renk : oge.vurgulu && !oge.modelData.devre ? "white" : Tema.metin2 }   // renk: etiket rengi gibi sabit renkli simge
                        Text {
                            id: oyazi
                            text: oge.modelData.yazi || ""
                            // Sağdaki kısayol / ok için yer bırakılır; sığmazsa ortadan kısalır, tamamı ipucunda
                            width: Math.min(implicitWidth, oge.width - solTaraf.x - (osim.visible ? osim.width + 7 : 0)
                                            - (osim2.visible ? osim2.width + 7 : 0) - (sagYazi.text ? sagYazi.implicitWidth + 18 : 10))
                            elide: Text.ElideMiddle
                            color: oge.modelData.devre ? Tema.metin3 : (oge.vurgulu ? "white" : (oge.modelData.tehlike ? Tema.kirmizi : Tema.metin))
                            font.family: Tema.yazi; font.pixelSize: Tema.yz(13)
                            anchors.verticalCenter: parent.verticalCenter
                        }
                    }
                    Text {
                        id: sagYazi
                        anchors.right: parent.right; anchors.rightMargin: 10; anchors.verticalCenter: parent.verticalCenter
                        text: oge.modelData.alt ? Tema.ikon(Tema.i.ileri) : (oge.modelData.kisayol || "")
                        font.family: oge.modelData.alt ? Tema.mdi : Tema.yazi; font.pixelSize: oge.modelData.alt ? Tema.yz(15) : Tema.yz(12)
                        color: oge.vurgulu ? "white" : Tema.metin3
                    }
                    MouseArea {
                        id: fa; anchors.fill: parent; hoverEnabled: true
                        onContainsMouseChanged: if (containsMouse && oge.modelData.alt) altMenu.goster(m.x + m.width - 4, m.y + oge.y, oge.modelData.alt)
                        onClicked: {
                            if (oge.modelData.devre || oge.modelData.alt) return
                            m.close()
                            if (oge.modelData.eylem) oge.modelData.eylem()
                        }
                    }
                    Ipucu { visible: fa.containsMouse && oyazi.truncated; text: oyazi.text; delay: 500
                                font.family: Tema.yazi; font.pixelSize: Tema.yz(12) }
                }
            }
        }
    }
    onClosed: { _istek = null; if (altMenu.opened) altMenu.close() }
    property Item _altEbeveyn: parent
    C.Popup {
        id: altMenu
        parent: m.parent
        property var ogeler: []
        // Onay işareti (ör. Dock → Seçenekler → ✓ Dock'ta Tut); işaretli öğe varsa yazılar hizalı kayar
        readonly property bool tikliVar: ogeler.some(function (o) { return o.tik !== undefined })
        padding: 5; width: 200
        background: Cam { radius: 10 }
        function goster(gx, gy, liste) {
            ogeler = liste
            var w = m.olc(liste, 180, m.enCokGenislik) - (tikliVar ? 0 : 12)
            width = w
            var h = liste.length * m.satir + 10
            // Sağa sığmazsa ana menünün soluna açılır
            x = gx + w > m.parent.width - 8 ? Math.max(8, m.x - w + 4) : gx
            y = Math.max(8, Math.min(gy, m.parent.height - h - 8))
            open()
        }
        contentItem: Column {
            Repeater {
                model: altMenu.ogeler
                delegate: Rectangle {
                    id: aoge
                    required property var modelData
                    width: altMenu.width - 10; height: m.satir; radius: 5
                    color: afa.containsMouse && !modelData.devre ? Tema.vurgu : "transparent"
                    Simge { visible: modelData.tik === true; kod: Tema.i.tik; boyut: Tema.yz(13); x: 6; anchors.verticalCenter: parent.verticalCenter
                            color: afa.containsMouse ? "white" : Tema.metin }
                    Row {
                        id: asol
                        x: altMenu.tikliVar ? 22 : 10; anchors.verticalCenter: parent.verticalCenter; spacing: 7
                        UygSimge { id: asim; visible: !!modelData.uygSimge; ad: modelData.uygSimge || ""; boyut: Tema.yz(16); anchors.verticalCenter: parent.verticalCenter }
                        Simge { id: asim2; visible: !!modelData.simge; kod: modelData.simge || 0; boyut: Tema.yz(15); anchors.verticalCenter: parent.verticalCenter
                                color: modelData.renk ? modelData.renk : afa.containsMouse && !modelData.devre ? "white" : Tema.metin2 }
                        Text { id: ayazi; text: modelData.yazi; color: modelData.devre ? Tema.metin3 : (afa.containsMouse ? "white" : Tema.metin)
                               width: Math.min(implicitWidth, aoge.width - asol.x - 10 - (asim.visible ? asim.width + 7 : 0) - (asim2.visible ? asim2.width + 7 : 0))
                               elide: Text.ElideMiddle
                               font.family: Tema.yazi; font.pixelSize: Tema.yz(13); anchors.verticalCenter: parent.verticalCenter }
                    }
                    MouseArea { id: afa; anchors.fill: parent; hoverEnabled: true
                                onClicked: { if (modelData.devre) return; altMenu.close(); m.close(); if (modelData.eylem) modelData.eylem() } }
                    Ipucu { visible: afa.containsMouse && ayazi.truncated; text: ayazi.text; delay: 500
                                font.family: Tema.yazi; font.pixelSize: Tema.yz(12) }
                }
            }
        }
    }
}
