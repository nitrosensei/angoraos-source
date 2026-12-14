import QtQuick
import QtQuick.Controls.Basic as C
import Angora

// Not düzenleyici: Qt zengin metin (QTextDocument) üzerinde TextEdit. Biçim işlemleri arka uçta QTextCursor ile yapılır
// (Notlar.stil / bicim / listeYap …) — böylece geri al / yinele (Ctrl+Z / Ctrl+Shift+Z) her işlemde çalışır.
Item {
    id: d
    property var pencere
    property string kl: ""
    property string kimlik: ""
    property var bilgi: ({})
    property var bicim: ({})
    property bool _yukleniyor: false
    readonly property bool acik: kimlik !== ""
    readonly property bool yazilabilir: acik && !bilgi.silinmis && !bilgi.salt
    readonly property var belge: te.textDocument

    function ac(k, n, odak) {
        kl = k; kimlik = n
        bilgi = Notlar.bilgi(k, n)
        _yukleniyor = true
        Notlar.yukle(te.textDocument, k, n)
        _yukleniyor = false
        Notlar.acikNot(k, n)
        te.cursorPosition = odak ? 0 : 0
        akis.contentY = 0
        durumYenile()
        if (odak) te.forceActiveFocus()
    }
    function kaydetSimdi() {
        if (!acik || !kayitZaman.running) return
        kayitZaman.stop()
        Notlar.kaydet(te.textDocument, kl, kimlik)
    }
    function birak() {
        if (!acik) return
        kayitZaman.running ? kaydetSimdi() : null
        var k = kl, n = kimlik
        kl = ""; kimlik = ""; bilgi = ({})
        Notlar.acikNot("", "")
        _yukleniyor = true
        te.clear()
        _yukleniyor = false
        Notlar.bosIseTemizle(k, n)
    }
    function disaridanYenile() {
        // Başka aygıtta değişti; yerelde kaydedilmemiş yazı varsa o kazanır (eşitleme çakışan kopyayı saklar)
        if (kayitZaman.running) return
        var konum = te.cursorPosition, y = akis.contentY
        _yukleniyor = true
        Notlar.yukle(te.textDocument, kl, kimlik)
        _yukleniyor = false
        bilgi = Notlar.bilgi(kl, kimlik)
        te.cursorPosition = Math.min(konum, te.length)
        akis.contentY = y
    }
    function degisti() {
        if (_yukleniyor || !acik) return
        kayitZaman.restart()
        durumYenile()
    }
    function durumYenile() { if (acik) bicim = Notlar.durum(te.textDocument, te.selectionStart, te.selectionEnd) }
    function bas() { return te.selectionStart }
    function son() { return te.selectionEnd }
    function yenidenSec(s, e) { te.select(s, e); te.forceActiveFocus() }   // imlecin yazı biçimi yeni stile uysun
    function stil(t) { var s = bas(), e = son(); Notlar.stil(te.textDocument, s, e, t); degisti(); yenidenSec(s, e) }
    function bicimUygula(o) { var s = bas(), e = son(); Notlar.bicim(te.textDocument, s, e, o); degisti(); yenidenSec(s, e) }
    function listeYap(t) { if (!yazilabilir) return; var s = bas(), e = son(); Notlar.listeYap(te.textDocument, s, e, t); degisti(); yenidenSec(s, e) }
    function tabloEkle() { if (!yazilabilir) return; Notlar.tablo(te.textDocument, te.cursorPosition, 3, 3); degisti(); te.forceActiveFocus() }
    function tabloMenusu(oge) {
        var q = oge.mapToItem(null, 0, oge.height + 4)
        tmenu.goster(q.x - 60, q.y, [
            { yazi: "Alta Satır Ekle", simge: 0xF04F3, eylem: function () { d.tabloIslem("satirEkle") } },
            { yazi: "Sağa Sütun Ekle", simge: 0xF04EC, eylem: function () { d.tabloIslem("sutunEkle") } },
            { ayrac: true },
            { yazi: "Satırı Sil", simge: 0xF04F5, eylem: function () { d.tabloIslem("satirSil") } },
            { yazi: "Sütunu Sil", simge: 0xF04EE, eylem: function () { d.tabloIslem("sutunSil") } }])
    }
    function tabloIslem(i) { Notlar.tabloIslem(te.textDocument, te.cursorPosition, i); degisti() }
    function baglantiSor() {
        if (!yazilabilir) return
        var s = bas(), e = son()
        ileti.soru(bicim.baglanti ? "Bağlantıyı düzenle" : "Bağlantı ekle",
                   s === e ? "Adres yazılan yere eklenir." : "Seçili metin bağlantıya dönüşür. Kaldırmak için alanı boşaltın.",
                   "Tamam", function (url) { Notlar.baglanti(te.textDocument, s, e, url); d.degisti() },
                   { alan: true, varsayilan: bicim.baglanti || "" })
    }
    function resimEkle(url) {
        if (!yazilabilir) return
        if (Notlar.resimEkle(te.textDocument, te.cursorPosition, kl, kimlik, url)) degisti()
        else ileti.bilgi("Resim eklenemedi", "Dosya okunamadı ya da bir resim değil.")
    }
    function duzMetin() { return te.getText(0, te.length).split(String.fromCharCode(0x2028)).join("\n").split(String.fromCharCode(0xFFFC)).join("") }

    Timer { id: kayitZaman; interval: 700; onTriggered: Notlar.kaydet(te.textDocument, d.kl, d.kimlik) }

    Rectangle { anchors.fill: parent; color: Tema.koyu ? "#1C1C1E" : "#FFFFFF" }

    // Silinen notlar düzenlenemez (Apple Notlar gibi): geri alınca düzenlenir
    Rectangle {
        id: serit
        visible: d.acik && !!d.bilgi.silinmis
        width: parent.width; height: visible ? 40 : 0
        color: Tema.koyu ? "#2C2C2E" : "#F2F2F7"
        Text { anchors.left: parent.left; anchors.leftMargin: 18; anchors.verticalCenter: parent.verticalCenter
               text: "Silinen notlar düzenlenemez."; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 12 }
        Dugme { anchors.right: parent.right; anchors.rightMargin: 12; anchors.verticalCenter: parent.verticalCenter; yazi: "Geri Al"
                onTiklandi: { Notlar.geriAl(d.kl, d.kimlik) } }
        Rectangle { width: parent.width; height: 1; anchors.bottom: parent.bottom; color: Tema.cizgi }
    }

    Flickable {
        id: akis
        visible: d.acik
        anchors.top: serit.bottom; anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom
        contentWidth: width; contentHeight: Math.max(height, tarih.height + te.contentHeight + 120)
        clip: true; boundsBehavior: Flickable.StopAtBounds
        C.ScrollBar.vertical: C.ScrollBar { policy: akis.contentHeight > akis.height ? C.ScrollBar.AsNeeded : C.ScrollBar.AlwaysOff }
        function gorunur(r) {
            var ust = te.y + r.y, alt = ust + r.height
            if (ust < contentY) contentY = Math.max(0, ust - 12)
            else if (alt > contentY + height) contentY = alt - height + 24
        }

        Text {
            id: tarih
            y: 14; width: parent.width; horizontalAlignment: Text.AlignHCenter
            text: d.bilgi.tarih || ""; color: Tema.metin3; font.family: Tema.yazi; font.pixelSize: 12
        }
        TextEdit {
            id: te
            readonly property int kenar: Math.max(28, (akis.width - 760) / 2)
            x: kenar; y: tarih.y + tarih.height + 12
            width: akis.width - 2 * kenar
            height: Math.max(contentHeight, akis.height - y - 20)
            textFormat: TextEdit.RichText
            wrapMode: TextEdit.Wrap
            readOnly: !d.yazilabilir
            selectByMouse: true
            persistentSelection: true
            color: Tema.metin
            selectionColor: Tema.saydam(d.pencere ? d.pencere.sari : "#E5A800", 0.45)
            selectedTextColor: Tema.metin
            font.family: Tema.yazi; font.pixelSize: 15
            tabStopDistance: 32
            onTextChanged: d.degisti()
            onCursorRectangleChanged: if (activeFocus) akis.gorunur(cursorRectangle)
            onCursorPositionChanged: d.durumYenile()
            onSelectionStartChanged: d.durumYenile()
            onSelectionEndChanged: d.durumYenile()
            onActiveFocusChanged: if (!activeFocus) d.kaydetSimdi()

            Keys.onPressed: (e) => {
                var ctrl = e.modifiers & Qt.ControlModifier, shift = e.modifiers & Qt.ShiftModifier
                if ((e.key === Qt.Key_Return || e.key === Qt.Key_Enter) && !shift) {
                    var p = Notlar.enterIsle(te.textDocument, te.cursorPosition)
                    if (p >= 0) { te.cursorPosition = p; d.degisti(); e.accepted = true }
                } else if (e.key === Qt.Key_Tab || e.key === Qt.Key_Backtab) {
                    if (Notlar.girinti(te.textDocument, te.cursorPosition, e.key === Qt.Key_Backtab || shift ? -1 : 1)) { d.degisti(); e.accepted = true }
                } else if (e.matches(StandardKey.Paste) && Notlar.panodaResim()) {
                    if (Notlar.panodanResim(te.textDocument, te.cursorPosition, d.kl, d.kimlik)) d.degisti()
                    e.accepted = true
                } else if (ctrl && !shift && e.key === Qt.Key_B) { d.bicimUygula("kalin"); e.accepted = true }
                else if (ctrl && !shift && e.key === Qt.Key_I) { d.bicimUygula("italik"); e.accepted = true }
                else if (ctrl && !shift && e.key === Qt.Key_U) { d.bicimUygula("alti"); e.accepted = true }
                else if (ctrl && shift && e.key === Qt.Key_X) { d.bicimUygula("ustu"); e.accepted = true }
                else if (ctrl && shift && e.key === Qt.Key_L) { d.listeYap("onay"); e.accepted = true }
                else if (ctrl && shift && e.key === Qt.Key_T) { d.stil("baslik"); e.accepted = true }
                else if (ctrl && shift && e.key === Qt.Key_H) { d.stil("altbaslik"); e.accepted = true }
                else if (ctrl && shift && e.key === Qt.Key_J) { d.stil("ust"); e.accepted = true }
                else if (ctrl && shift && e.key === Qt.Key_B) { d.stil("govde"); e.accepted = true }
                else if (ctrl && shift && e.key === Qt.Key_M) { d.stil("es"); e.accepted = true }
                else if (ctrl && shift && e.key === Qt.Key_7) { d.listeYap("numara"); e.accepted = true }
                else if (ctrl && shift && e.key === Qt.Key_8) { d.listeYap("madde"); e.accepted = true }
                else if (ctrl && e.key === Qt.Key_K) { d.baglantiSor(); e.accepted = true }
            }

            // Onay kutusuna tıklayınca işaretle; Ctrl+tık bağlantıyı açar
            TapHandler {
                acceptedButtons: Qt.LeftButton
                onTapped: (ep, b) => {
                    var x = ep.position.x, y = ep.position.y
                    var l = te.linkAt(x, y)
                    if (l && (ep.modifiers & Qt.ControlModifier || te.readOnly)) { Qt.openUrlExternally(l); return }
                    if (!d.yazilabilir) return
                    var konum = te.positionAt(x, y)
                    if (!Notlar.onayli(te.textDocument, konum)) return
                    var r = te.positionToRectangle(Notlar.blokBasi(te.textDocument, konum))
                    if (x < r.x && x > r.x - 30 && y >= r.y - 4 && y <= r.y + r.height + 4) {
                        Notlar.onayDegistir(te.textDocument, konum); d.degisti()
                    }
                }
            }
            HoverHandler {
                id: uzerinde
                cursorShape: te.hoveredLink ? Qt.PointingHandCursor : Qt.IBeamCursor
            }
            C.ToolTip {
                visible: te.hoveredLink !== "" && uzerinde.hovered
                delay: 600
                text: te.hoveredLink + "\nAçmak için Ctrl tuşuna basılı tutup tıklayın"
            }
            // Sağ tık: kes / kopyala / yapıştır ve bağlam işlemleri
            TapHandler {
                acceptedButtons: Qt.RightButton
                onTapped: (ep) => {
                    var x = ep.position.x, y = ep.position.y
                    if (te.selectionStart === te.selectionEnd) te.cursorPosition = te.positionAt(x, y)
                    var q = te.mapToItem(null, x, y)
                    var l = te.linkAt(x, y)
                    var o = []
                    if (l) o.push({ yazi: "Bağlantıyı Aç", simge: 0xF03CC, eylem: function () { Qt.openUrlExternally(l) } },
                                  { yazi: "Bağlantıyı Kopyala", simge: Tema.i.kopyala, eylem: function () { Notlar.panoya(l) } }, { ayrac: true })
                    o.push({ yazi: "Kes", simge: Tema.i.kes, kisayol: "Ctrl+X", devre: !d.yazilabilir || te.selectionStart === te.selectionEnd, eylem: function () { te.cut() } },
                           { yazi: "Kopyala", simge: Tema.i.kopyala, kisayol: "Ctrl+C", devre: te.selectionStart === te.selectionEnd, eylem: function () { te.copy() } },
                           { yazi: "Yapıştır", simge: Tema.i.yapistir, kisayol: "Ctrl+V", devre: !d.yazilabilir, eylem: function () {
                               if (Notlar.panodaResim()) { if (Notlar.panodanResim(te.textDocument, te.cursorPosition, d.kl, d.kimlik)) d.degisti() } else te.paste() } },
                           { ayrac: true },
                           { yazi: "Onay Listesi", simge: 0xF0134, kisayol: "Ctrl+Shift+L", devre: !d.yazilabilir, tik: d.bicim.liste === "onay", eylem: function () { d.listeYap("onay") } },
                           { yazi: d.bicim.baglanti ? "Bağlantıyı Düzenle…" : "Bağlantı Ekle…", simge: 0xF0339, kisayol: "Ctrl+K", devre: !d.yazilabilir, eylem: function () { d.baglantiSor() } })
                    if (d.bicim.tablo) o.push({ ayrac: true },
                           { yazi: "Alta Satır Ekle", simge: 0xF04F3, eylem: function () { d.tabloIslem("satirEkle") } },
                           { yazi: "Sağa Sütun Ekle", simge: 0xF04EC, eylem: function () { d.tabloIslem("sutunEkle") } },
                           { yazi: "Satırı Sil", simge: 0xF04F5, eylem: function () { d.tabloIslem("satirSil") } },
                           { yazi: "Sütunu Sil", simge: 0xF04EE, eylem: function () { d.tabloIslem("sutunSil") } })
                    tmenu.goster(q.x, q.y, o)
                }
            }
        }
        // Boş alana tıklayınca yazmaya başla
        MouseArea {
            z: -1; anchors.fill: parent
            onClicked: { te.forceActiveFocus(); te.cursorPosition = te.length }
        }
    }

    // Resim sürükle-bırak (Dosyalar'dan, tarayıcıdan)
    DropArea {
        anchors.fill: parent
        enabled: d.yazilabilir
        keys: ["text/uri-list"]
        onDropped: (e) => {
            var konum = te.positionAt(e.x - te.x + akis.contentX, e.y - akis.y - te.y + akis.contentY)
            te.cursorPosition = konum
            var eklendi = 0
            for (var i = 0; i < e.urls.length; i++) {
                var u = e.urls[i].toString()
                if (Notlar.resimMi(u) && Notlar.resimEkle(te.textDocument, te.cursorPosition, d.kl, d.kimlik, u)) eklendi++
            }
            if (eklendi) { d.degisti(); e.acceptProposedAction() }
        }
        Rectangle { anchors.fill: parent; anchors.margins: 8; radius: 10; color: "transparent"; border.width: 2
                    border.color: d.pencere ? d.pencere.sari : "#E5A800"; visible: parent.containsDrag }
    }

    Text {
        visible: !d.acik
        anchors.centerIn: parent
        text: "Not seçilmedi"; color: Tema.metin3; font.family: Tema.yazi; font.pixelSize: 14
    }

    AcilirMenu { id: tmenu; genislik: 230; parent: C.Overlay.overlay }
    Iletisim { id: ileti; parent: C.Overlay.overlay }
}
