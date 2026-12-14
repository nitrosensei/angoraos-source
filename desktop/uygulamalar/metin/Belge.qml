import QtQuick
import QtQuick.Controls.Basic as C
import Angora

// Bir sekmedeki belge: satır numaraları + düzenleme alanı (QML TextEdit, belge arka uçta QTextDocument) +
// isteğe bağlı Markdown ön izlemesi. Çok büyük dosyalar salt okunur, satır satır (yalın) görünümde açılır.
Item {
    id: b
    required property Renkler renk
    property var ayar: ({})                 // Ana'dan: aile, boyut, kaydirma, satirNo, sekme, bosluk, yazim, satirVurgu, onizleme
    property bool pencereEtkin: true
    property string kimlik: ""
    property string yol: ""
    property string adsizAd: "Adsız"
    readonly property string ad: yol !== "" ? Metin.dosyaAdi(yol) : adsizAd
    property string kodlama: "utf-8"
    property string satirSonu: "LF"
    property string dil: "duz"
    property bool zengin: false
    property bool buyuk: false
    property var buyukModel: null
    property bool yazilabilir: true
    property bool farkliKaydetGerek: false  // biçim değişti: eski uzantıyla kaydedilemez
    property bool disaridanDegisti: false
    property bool silindi: false
    property bool kurtarildi: false
    property bool ikiliUyari: false
    property real mtime: 0
    property int sira: 0
    property var ist: ({ sozcuk: 0, karakter: 0 })
    property var konum: [1, 1]
    property var bicimDurum: ({})
    readonly property bool degisti: !buyuk && te.textDocument.modified
    readonly property bool bos: !buyuk && yol === "" && te.length === 0 && !degisti
    readonly property bool renkAcik: _renkAcik
    property bool _renkAcik: true
    readonly property alias duzenleyici: te
    readonly property bool markdown: dil === "markdown" && !zengin && !buyuk
    readonly property bool onizlemeAcik: markdown && ayar.onizleme === true
    readonly property string aile: zengin ? Tema.yazi : (ayar.aile || Tema.mono)
    readonly property int boyut: ayar.boyut || 14
    readonly property bool kaydirma: zengin || ayar.kaydirma !== false
    readonly property bool satirNoGoster: !zengin && ayar.satirNo !== false
    signal metinDegisti
    signal baglamIstegi(real gx, real gy)

    function belge() { return te.textDocument }
    function odakla() { if (buyuk) buyukListe.forceActiveFocus(); else te.forceActiveFocus() }
    function yazilabilirMi() { return !buyuk }

    // ── Açma / yükleme ──────────────────────────────────────────
    // Dönüş: "" başarı, değilse kullanıcıya açıklama
    function ac(y, kod, zenginZorla) {
        var bi = Metin.bilgi(y)
        if (!bi.var) return "Dosya bulunamadı; taşınmış ya da silinmiş olabilir."
        if (bi.klasor) return "Bu bir klasör."
        if (bi.hata) return bi.hata
        yol = bi.yol
        yazilabilir = bi.yazilabilir
        dil = bi.dil
        buyuk = bi.buyuk
        mtime = bi.mtime
        disaridanDegisti = false; silindi = false
        if (buyuk) {
            if (buyukModel) Metin.modelBirak(buyukModel)
            buyukModel = Metin.buyukModel(bi.yol, kod || "")
            kodlama = buyukModel ? buyukModel.kodlama : "utf-8"
            satirSonu = buyukModel ? buyukModel.satirSonuYazi : "LF"
            return buyukModel ? "" : "Dosya okunamadı."
        }
        zengin = !!zenginZorla || bi.zengin
        var r = Metin.yukle(te.textDocument, bi.yol, kod || "", zengin)
        if (!r.tamam) return r.hata
        kodlama = r.kodlama; satirSonu = r.satirSonu; mtime = r.mtime
        renklendir()
        te.cursorPosition = 0
        akis.contentY = 0; akis.contentX = 0
        istatistikZaman.restart()
        return ""
    }
    function yenidenYukle(kod) {
        var k = te.cursorPosition, y = akis.contentY
        var h = ac(yol, kod === undefined ? kodlama : kod, zengin)
        if (h === "" && !buyuk) { te.cursorPosition = Math.min(k, te.length); akis.contentY = Math.min(y, Math.max(0, akis.contentHeight - akis.height)) }
        return h
    }
    function taslaktan(v) {
        yol = v.yol || ""; adsizAd = v.adsizAd || "Adsız"
        kodlama = v.kodlama || "utf-8"; satirSonu = v.satirSonu || "LF"; dil = v.dil || "duz"
        zengin = !!v.zengin; farkliKaydetGerek = !!v.farkliKaydetGerek
        kimlik = v.kimlik
        var ok = Metin.taslakYukle(te.textDocument, v.kimlik)
        if (yol !== "") { var bi = Metin.bilgi(yol); mtime = bi.mtime || 0; yazilabilir = bi.var ? bi.yazilabilir : true; if (bi.var) Metin.izle(yol) }
        kurtarildi = ok
        renklendir()
        return ok
    }
    function taslakBilgisi() {
        return { yol: yol, adsizAd: adsizAd, kodlama: kodlama, satirSonu: satirSonu, dil: dil,
                 farkliKaydetGerek: farkliKaydetGerek, sira: sira }
    }
    function renklendir() {
        if (buyuk) return
        Metin.vurgula(te.textDocument, dil, ayar.yazim !== false, zengin)
        _renkAcik = Metin.renkAcik(te.textDocument)
    }
    function dilDegistir(d) { dil = d; renklendir() }
    function onizlemeYenile() {
        onYazi.text = Metin.markdownHtml(te.text, { baglanti: String(renk.sozdizimi.baglanti), kodZemin: String(Tema.saydam(Tema.metin, Tema.koyu ? 0.08 : 0.05)),
                                                 cizgi: String(Tema.cizgi), soluk: String(Tema.metin2) })
    }

    // Düz ↔ zengin metin (TextEdit'teki gibi "Düz Metne Dönüştür")
    function duzeDonustur() {
        if (!zengin) return
        var t = Metin.duzMetin(te.textDocument)
        zengin = false
        Metin.duzYukle(te.textDocument, t)
        if (yol !== "" && /\.(rtf|html?)$/i.test(yol)) farkliKaydetGerek = true
        dil = yol !== "" ? Metin.dilBul(yol.replace(/\.(rtf|html?)$/i, ".txt"), "") : "duz"
        renklendir()
    }
    function zengineDonustur() {
        if (zengin) return
        var t = Metin.duzMetin(te.textDocument)
        var html = dil === "html" && /<\w+/.test(t)
        zengin = true
        Metin.zenginYukle(te.textDocument, t, html)
        if (yol !== "" && !/\.(rtf|html?)$/i.test(yol)) farkliKaydetGerek = true
        renklendir()
    }

    // ── Gezinme ─────────────────────────────────────────────────
    function gorunurYap(r, orta) {
        var ust = r.y, alt = r.y + r.height
        if (orta && (ust < akis.contentY || alt > akis.contentY + akis.height))
            akis.contentY = Math.max(0, Math.min(akis.contentHeight - akis.height, ust - akis.height / 3))
        else if (ust < akis.contentY) akis.contentY = Math.max(0, ust - 8)
        else if (alt > akis.contentY + akis.height) akis.contentY = Math.min(akis.contentHeight - akis.height, alt - akis.height + 12)
        if (!b.kaydirma) {
            if (r.x < akis.contentX + 30) akis.contentX = Math.max(0, r.x - 60)
            else if (r.x > akis.contentX + akis.width - 30) akis.contentX = Math.min(akis.contentWidth - akis.width, r.x - akis.width + 80)
        }
    }
    function konumaGit(s, e, sec) {
        if (sec) te.select(s, e); else te.cursorPosition = e
        gorunurYap(te.positionToRectangle(s), true)
    }
    function satiraGit(n) {
        if (buyuk) { buyukListe.currentIndex = n - 1; buyukListe.positionViewAtIndex(n - 1, ListView.Center); buyukListe.forceActiveFocus(); return }
        var k = Metin.satirBasi(te.textDocument, n)
        te.cursorPosition = k
        gorunurYap(te.positionToRectangle(k), true)
        te.forceActiveFocus()
    }
    function satirSayisi() { return buyuk ? (buyukModel ? buyukModel.satirSayisi() : 0) : Metin.satirSayisi(te.textDocument) }

    // ── Zengin biçim ────────────────────────────────────────────
    function bicimDurumYenile() { if (zengin && !buyuk) bicimDurum = Metin.durum(te.textDocument, te.selectionStart, te.selectionEnd) }
    function bicimUygula(islem) {
        if (!zengin || buyuk) return
        var s = te.selectionStart, e = te.selectionEnd
        if (s === e && islem.indexOf("aile:") === 0) {
            var fa = te.cursorSelection.font
            fa.family = islem.substring(5)
            te.cursorSelection.font = fa
        } else if (s === e && ["kalin", "italik", "alti", "ustu"].indexOf(islem) >= 0) {
            // Seçim yokken imlecin yazacağı biçim (TextSelection, Qt 6.7+)
            var f = te.cursorSelection.font
            if (islem === "kalin") f.bold = !f.bold
            else if (islem === "italik") f.italic = !f.italic
            else if (islem === "alti") f.underline = !f.underline
            else f.strikeout = !f.strikeout
            te.cursorSelection.font = f
        } else {
            Metin.bicim(te.textDocument, s, e, islem)
            te.select(s, e)
        }
        te.forceActiveFocus()
        bicimDurumYenile()
    }

    // ── Düzenleme ───────────────────────────────────────────────
    readonly property int _sekme: ayar.sekme || 4
    readonly property int _bosluk: ayar.bosluk === false ? 0 : _sekme
    function yorumYap() {
        if (zengin || buyuk || !te.textDocument) return
        var r = Metin.yorumDegistir(te.textDocument, te.selectionStart, te.selectionEnd, dil)
        if (te.selectionStart !== te.selectionEnd) te.select(r[0], r[1])
    }
    function girintiKaydir(yon) {
        var r = Metin.girintiKaydir(te.textDocument, te.selectionStart, te.selectionEnd, yon, b._bosluk)
        te.select(r[0], r[1])
    }

    // ── Zamanlayıcılar ──────────────────────────────────────────
    Timer { id: istatistikZaman; interval: te.length > 500000 ? 1500 : 350
            onTriggered: if (!b.buyuk) b.ist = Metin.istatistik(te.textDocument) }
    Timer { id: satirZaman; interval: 0; onTriggered: oluk.yenile() }
    Connections { target: b.renk; function onKoyuChanged() { satirZaman.restart() } }
    onAyarChanged: { renklendir(); satirZaman.restart() }

    Rectangle { anchors.fill: parent; color: b.renk.kagit }

    // ── Bilgi şeritleri ─────────────────────────────────────────
    Column {
        id: seritler
        width: parent.width
        z: 2
        Serit {
            visible: b.disaridanDegisti && !b.silindi
            renk: b.renk; uyari: true; simge: 0xF0450
            yazi: b.degisti ? "Dosya başka bir yerde değişti. Yeniden yüklerseniz buradaki değişiklikleriniz kaybolur."
                            : "Dosya başka bir yerde değişti."
            dugmeler: [{ yazi: "Yok Say", eylem: function () { b.disaridanDegisti = false; b.mtime = Metin.mtime(b.yol) } },
                       { yazi: "Yeniden Yükle", birincil: true, eylem: function () { b.yenidenYukle() } }]
        }
        Serit {
            visible: b.silindi
            renk: b.renk; uyari: true; simge: 0xF0A7A
            yazi: "Dosya silindi ya da taşındı. Belge açık kalır; kaydederseniz yeniden oluşturulur."
            dugmeler: [{ yazi: "Tamam", eylem: function () { b.silindi = false; b.disaridanDegisti = false } }]
        }
        Serit {
            visible: b.kurtarildi
            renk: b.renk; simge: 0xF006F
            yazi: "Kaydedilmemiş değişiklikleriniz geri getirildi."
            dugmeler: [{ yazi: "Tamam", eylem: function () { b.kurtarildi = false } }]
        }
        Serit {
            visible: b.buyuk
            renk: b.renk; simge: Tema.i.bilgi
            yazi: "Bu dosya çok büyük olduğu için donmaması adına salt okunur ve sade görünümde açıldı. Arama ve satıra git çalışır."
        }
        Serit {
            visible: !b.buyuk && !b.yazilabilir && b.yol !== ""
            renk: b.renk; simge: Tema.i.kilit
            yazi: "Bu dosyayı değiştirme izniniz yok. Değişikliklerinizi Farklı Kaydet ile başka bir yere kaydedebilirsiniz."
        }
        Serit {
            visible: !b.buyuk && !b._renkAcik && !b.zengin && b.dil !== "duz"
            renk: b.renk; simge: Tema.i.bilgi
            yazi: "Dosya büyük olduğu için renklendirme kapalı; yazarken akıcı kalsın diye."
        }
    }

    // ── Satır numaraları ────────────────────────────────────────
    Item {
        id: oluk
        visible: b.satirNoGoster && !b.buyuk
        anchors.top: seritler.bottom; anchors.bottom: parent.bottom
        width: visible ? Math.max(3, String(_toplam).length) * olcu.advanceWidth("0") + 26 : 0
        clip: true
        property int _toplam: 1
        property var satirlar: []
        property int etkin: b.konum[0]
        function yenile() {
            if (!visible || !te.textDocument) return
            _toplam = Metin.satirSayisi(te.textDocument)
            satirlar = Metin.gorunurSatirlar(te.textDocument, akis.contentY - te.topPadding, akis.contentY + akis.height)
        }
        onVisibleChanged: satirZaman.restart()
        Rectangle { anchors.fill: parent; color: b.renk.oluk }
        Repeater {
            model: oluk.satirlar
            Text {
                required property var modelData
                width: oluk.width - 12
                y: modelData[1] + te.topPadding - akis.contentY
                height: modelData[2]
                horizontalAlignment: Text.AlignRight; verticalAlignment: Text.AlignVCenter
                text: modelData[0]
                color: modelData[0] === oluk.etkin ? b.renk.satirNoEtkin : b.renk.satirNo
                font.family: Tema.mono; font.pixelSize: Math.max(9, Math.round(b.boyut * 0.86))
                font.features: ({ "tnum": 1 })
            }
        }
    }
    FontMetrics { id: olcu; font.family: Tema.mono; font.pixelSize: Math.max(9, Math.round(b.boyut * 0.86)) }
    FontMetrics { id: yaziOlcu; font.family: b.aile; font.pixelSize: b.boyut }

    // ── Düzenleme alanı ─────────────────────────────────────────
    Flickable {
        id: akis
        visible: !b.buyuk
        anchors.top: seritler.bottom; anchors.bottom: parent.bottom
        anchors.left: oluk.right
        width: (b.onizlemeAcik ? bolucu.x : b.width) - oluk.width
        contentWidth: b.kaydirma ? width : Math.max(width, te.implicitWidth)
        contentHeight: Math.max(height, te.height)
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        flickableDirection: b.kaydirma ? Flickable.VerticalFlick : Flickable.HorizontalAndVerticalFlick
        pixelAligned: true
        C.ScrollBar.vertical: Cubuk { renk: b.renk }
        C.ScrollBar.horizontal: Cubuk { renk: b.renk; orientation: Qt.Horizontal }
        onContentYChanged: satirZaman.restart()
        onHeightChanged: satirZaman.restart()
        onWidthChanged: satirZaman.restart()

        // Geçerli satır vurgusu
        Rectangle {
            visible: b.ayar.satirVurgu !== false && !b.zengin && te.selectionStart === te.selectionEnd
            x: 0; width: akis.contentWidth
            y: te.cursorRectangle.y; height: te.cursorRectangle.height
            color: b.renk.gecerliSatir
        }

        TextEdit {
            id: te
            width: b.kaydirma ? akis.width : Math.max(akis.width, implicitWidth)
            height: Math.max(akis.height, implicitHeight)
            leftPadding: b.zengin ? Math.max(28, (akis.width - 820) / 2) : (b.satirNoGoster ? 6 : 16)
            rightPadding: b.zengin ? leftPadding : 18
            topPadding: b.zengin ? 22 : 8
            bottomPadding: Math.max(40, akis.height * 0.25)
            textFormat: b.zengin ? TextEdit.RichText : TextEdit.PlainText
            wrapMode: b.kaydirma ? TextEdit.Wrap : TextEdit.NoWrap
            font.family: b.aile; font.pixelSize: b.boyut
            font.features: b.zengin ? ({}) : ({ "liga": 0, "calt": 0 })
            color: b.renk.metin
            selectionColor: b.pencereEtkin ? b.renk.secim : b.renk.secimPasif
            selectedTextColor: b.renk.secimMetin
            selectByMouse: true
            persistentSelection: true
            tabStopDistance: Math.max(8, yaziOlcu.advanceWidth(" ") * b._sekme)
            activeFocusOnPress: true
            Accessible.role: Accessible.EditableText
            Accessible.name: b.ad + (b.degisti ? ", düzenlendi" : "")
            Accessible.description: "Metin düzenleme alanı"
            Accessible.multiLine: true
            Accessible.editable: true
            cursorDelegate: Rectangle {
                id: imlec
                width: 2; color: b.renk.imlec
                visible: te.activeFocus && te.selectionStart === te.selectionEnd
                SequentialAnimation on opacity {
                    id: yanip
                    running: te.activeFocus && !Tema.azHareket
                    loops: Animation.Infinite
                    PropertyAction { value: 1 }
                    PauseAnimation { duration: 530 }
                    PropertyAction { value: 0 }
                    PauseAnimation { duration: 530 }
                }
                Connections { target: te; function onCursorPositionChanged() { imlec.opacity = 1; if (yanip.running) yanip.restart() } }
            }
            onTextChanged: { b.metinDegisti(); istatistikZaman.restart(); satirZaman.restart() }
            onCursorPositionChanged: { b.konum = Metin.satirSutun(te.textDocument, cursorPosition); b.bicimDurumYenile() }
            onSelectionStartChanged: b.bicimDurumYenile()
            onSelectionEndChanged: b.bicimDurumYenile()
            onCursorRectangleChanged: if (activeFocus) b.gorunurYap(cursorRectangle, false)
            onContentHeightChanged: satirZaman.restart()

            Keys.onPressed: (e) => {
                var ctrl = e.modifiers & Qt.ControlModifier, shift = e.modifiers & Qt.ShiftModifier, alt = e.modifiers & Qt.AltModifier
                if ((e.key === Qt.Key_Return || e.key === Qt.Key_Enter) && !b.zengin && !ctrl && !alt) {
                    if (te.selectionStart !== te.selectionEnd) te.remove(te.selectionStart, te.selectionEnd)
                    var ek = Metin.yeniSatir(te.textDocument, te.cursorPosition, b.dil, b._bosluk)
                    if (ek === "\u0000") {         // boş madde işaretli satır: işareti kaldır
                        var bas = Metin.satirBasi(te.textDocument, b.konum[0])
                        te.remove(bas, te.cursorPosition)
                    } else te.insert(te.cursorPosition, ek)
                    e.accepted = true
                } else if (e.key === Qt.Key_Tab && !ctrl && !b.zengin) {
                    if (Metin.metinAl(te.textDocument, te.selectionStart, te.selectionEnd).indexOf("\n") >= 0) b.girintiKaydir(1)
                    else { if (te.selectionStart !== te.selectionEnd) te.remove(te.selectionStart, te.selectionEnd)
                           te.insert(te.cursorPosition, b._bosluk > 0 ? " ".repeat(b._bosluk - ((b.konum[1] - 1) % b._bosluk)) : "\t") }
                    e.accepted = true
                } else if (e.key === Qt.Key_Backtab && !b.zengin) {
                    b.girintiKaydir(-1); e.accepted = true
                } else if (ctrl && (e.key === Qt.Key_Slash || e.key === Qt.Key_Asterisk) && !b.zengin) {
                    b.yorumYap(); e.accepted = true
                } else if (ctrl && !shift && b.zengin && e.key === Qt.Key_B) { b.bicimUygula("kalin"); e.accepted = true }
                else if (ctrl && !shift && b.zengin && e.key === Qt.Key_I) { b.bicimUygula("italik"); e.accepted = true }
                else if (ctrl && !shift && b.zengin && e.key === Qt.Key_U) { b.bicimUygula("alti"); e.accepted = true }
                else if (e.key === Qt.Key_Escape && te.selectionStart !== te.selectionEnd) { te.deselect(); e.accepted = true }
            }
            TapHandler {
                acceptedButtons: Qt.RightButton
                onTapped: (ep) => {
                    var x = ep.position.x, y = ep.position.y
                    var k = te.positionAt(x, y)
                    if (te.selectionStart === te.selectionEnd || k < te.selectionStart || k > te.selectionEnd) te.cursorPosition = k
                    te.forceActiveFocus()
                    var q = te.mapToItem(null, x, y)
                    b.baglamIstegi(q.x, q.y)
                }
            }
            HoverHandler { cursorShape: Qt.IBeamCursor }
        }
        // Metnin altındaki boş alana tıklayınca sona git
        MouseArea {
            z: -1
            width: akis.contentWidth; height: akis.contentHeight
            onClicked: { te.forceActiveFocus(); te.cursorPosition = te.length }
        }
    }

    // ── Markdown ön izlemesi ────────────────────────────────────
    Rectangle {
        id: bolucu
        visible: b.onizlemeAcik
        x: Math.round(b.width * oran); width: 1
        anchors.top: seritler.bottom; anchors.bottom: parent.bottom
        color: Tema.cizgi
        property real oran: 0.5
        MouseArea {
            anchors.fill: parent; anchors.margins: -4
            cursorShape: Qt.SplitHCursor
            onPositionChanged: (m) => { if (pressed) bolucu.oran = Math.max(0.25, Math.min(0.75, (bolucu.x + m.x) / b.width)) }
        }
    }
    Rectangle {
        visible: b.onizlemeAcik
        anchors.left: bolucu.right; anchors.right: parent.right
        anchors.top: seritler.bottom; anchors.bottom: parent.bottom
        color: Tema.koyu ? Tema.yuzey : Tema.zemin
        Accessible.role: Accessible.Pane
        Accessible.name: "Ön izleme"
        Flickable {
            id: onAkis
            anchors.fill: parent
            contentHeight: onYazi.height + 48
            clip: true; boundsBehavior: Flickable.StopAtBounds
            C.ScrollBar.vertical: Cubuk { renk: b.renk }
            Text {
                id: onYazi
                x: 24; y: 20; width: onAkis.width - 48
                textFormat: Text.RichText
                wrapMode: Text.Wrap
                color: Tema.metin
                linkColor: b.renk.sozdizimi.baglanti
                font.family: Tema.yazi; font.pixelSize: Math.max(12, b.boyut)
                lineHeight: 1.15
                onLinkActivated: (l) => Qt.openUrlExternally(l)
                HoverHandler { cursorShape: onYazi.hoveredLink ? Qt.PointingHandCursor : Qt.ArrowCursor }
            }
        }
        Timer {
            id: onZaman; interval: 300; running: false
            onTriggered: b.onizlemeYenile()
        }
        Connections { target: te; enabled: b.onizlemeAcik; function onTextChanged() { onZaman.restart() } }
        onVisibleChanged: if (visible) b.onizlemeYenile()
        Connections { target: b.renk; function onArkaPaletChanged() { if (b.onizlemeAcik) b.onizlemeYenile() } }
    }

    // ── Büyük dosya: satır satır, salt okunur ───────────────────
    ListView {
        id: buyukListe
        visible: b.buyuk
        anchors.top: seritler.bottom; anchors.bottom: parent.bottom; anchors.left: parent.left; anchors.right: parent.right
        model: b.buyuk ? b.buyukModel : null
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        reuseItems: true
        activeFocusOnTab: true
        keyNavigationEnabled: true
        highlightMoveDuration: 0
        cacheBuffer: 400
        Accessible.role: Accessible.List
        Accessible.name: b.ad + ", salt okunur"
        C.ScrollBar.vertical: Cubuk { renk: b.renk; policy: C.ScrollBar.AlwaysOn }
        readonly property int noGenislik: String(count).length * olcu.advanceWidth("0") + 26
        onCurrentIndexChanged: b.konum = [currentIndex + 1, 1]
        delegate: Item {
            id: bs
            required property int index
            required property string metin
            width: buyukListe.width; height: Math.ceil(yaziOlcu.height * 1.35)
            Rectangle { anchors.fill: parent; visible: buyukListe.currentIndex === bs.index; color: b.renk.gecerliSatir }
            Text {
                width: buyukListe.noGenislik - 12; height: parent.height
                horizontalAlignment: Text.AlignRight; verticalAlignment: Text.AlignVCenter
                text: bs.index + 1
                color: buyukListe.currentIndex === bs.index ? b.renk.satirNoEtkin : b.renk.satirNo
                font.family: Tema.mono; font.pixelSize: olcu.font.pixelSize
            }
            TextEdit {
                x: buyukListe.noGenislik + 6; width: parent.width - x - 14; height: parent.height
                verticalAlignment: TextEdit.AlignVCenter
                readOnly: true; selectByMouse: true
                text: bs.metin
                textFormat: TextEdit.PlainText
                wrapMode: TextEdit.NoWrap
                clip: true
                color: b.renk.metin
                selectionColor: b.renk.secim; selectedTextColor: b.renk.secimMetin
                font.family: b.aile; font.pixelSize: b.boyut
                tabStopDistance: Math.max(8, yaziOlcu.advanceWidth(" ") * b._sekme)
                TapHandler { onTapped: buyukListe.currentIndex = bs.index }
            }
        }
    }
    function buyukBul(sorgu, geri, bk) {
        if (!buyukModel) return -1
        var i = buyukModel.bul(sorgu, Math.max(0, buyukListe.currentIndex), geri, bk)
        if (i >= 0) { buyukListe.currentIndex = i; buyukListe.positionViewAtIndex(i, ListView.Center) }
        return i
    }

    Component.onDestruction: {
        if (buyukModel) Metin.modelBirak(buyukModel)
        if (te.textDocument) Metin.belgeBirak(te.textDocument)
    }
}
