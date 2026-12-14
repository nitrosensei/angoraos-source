import QtQuick
import Angora

// Bul / Değiştir çubuğu (macOS bul çubuğu gibi belgenin üstünde). Eşleşmelerin hepsi soluk sarı, etkin olan
// belirgin sarı vurgulanır. Büyük/küçük harf duyarsızken Türkçe kurallı: "istanbul" → "İstanbul", "ılık" → "ILIK".
Rectangle {
    id: c
    required property Renkler renk
    property var belge: null
    property bool degistirAcik: false
    property bool bk: false                 // büyük/küçük harf duyarlı
    property bool tam: false                // tam sözcük
    property var sonuc: ({ sayi: 0, etkin: -1, s: -1, e: -1 })
    readonly property bool buyuk: !!belge && belge.buyuk
    property int buyukSatir: -1
    readonly property alias sorgu: aranan.text
    signal kapandi
    height: visible ? icerik.height + 16 : 0
    color: renk.serit
    Accessible.role: Accessible.ToolBar
    Accessible.name: degistirAcik ? "Bul ve değiştir" : "Bul"

    function ac(degistir) {
        degistirAcik = degistir
        visible = true
        if (belge && !buyuk) {
            var t = belge.duzenleyici
            if (t.selectionStart !== t.selectionEnd && t.selectedText.indexOf(String.fromCharCode(0x2029)) < 0 && t.selectedText.length < 200)
                aranan.text = t.selectedText
        }
        aranan.forceActiveFocus(); aranan.selectAll()
        ara()
    }
    function kapat() {
        if (!visible) return
        visible = false
        if (belge && !buyuk) {
            Metin.aramaTemizle(belge.belge())
            if (sonuc.s >= 0) belge.duzenleyici.select(sonuc.s, sonuc.e)
            belge.odakla()
        }
        sonuc = { sayi: 0, etkin: -1, s: -1, e: -1 }
        kapandi()
    }
    function ara() {
        if (!visible || !belge) return
        if (buyuk) { buyukSatir = -1; return }
        var t = belge.duzenleyici
        sonuc = Metin.ara(belge.belge(), aranan.text, bk, tam, Math.min(t.selectionStart, t.cursorPosition))
        if (sonuc.s >= 0) belge.konumaGit(sonuc.s, sonuc.e, false)
    }
    function adim(yon) {
        if (!belge) return
        if (buyuk) { buyukSatir = belge.buyukBul(aranan.text, yon < 0, bk); return }
        if (sonuc.sayi === 0) { ara(); return }
        sonuc = Metin.aramaAdim(belge.belge(), yon)
        if (sonuc.s >= 0) belge.konumaGit(sonuc.s, sonuc.e, false)
    }
    function degistir() {
        if (!belge || buyuk || sonuc.s < 0 || !belge.yazilabilirMi()) return
        var s = sonuc.s
        Metin.degistir(belge.belge(), sonuc.s, sonuc.e, yeni.text)
        belge.duzenleyici.cursorPosition = s + yeni.text.length
        ara()
    }
    function tumunu() {
        if (!belge || buyuk || !aranan.text) return
        var n = Metin.tumunuDegistir(belge.belge(), aranan.text, yeni.text, bk, tam)
        ara()
        bildirim.text = n === 0 ? "Eşleşme yok" : n + " yer değiştirildi"
        bildirimZaman.restart()
    }
    onBkChanged: ara()
    onTamChanged: ara()
    onBelgeChanged: if (visible) ara()
    Timer { id: yenidenZaman; interval: 250; onTriggered: c.ara() }
    Connections { target: c.visible && c.belge ? c.belge : null; ignoreUnknownSignals: true
                  function onMetinDegisti() { yenidenZaman.restart() } }
    Timer { id: bildirimZaman; interval: 2500; onTriggered: bildirim.text = "" }

    Column {
        id: icerik
        x: 12; y: 8; width: parent.width - 24
        spacing: 6
        Row {
            spacing: 6; width: parent.width
            Alan {
                id: aranan
                width: parent.width - durum.width - 6 * 6 - 30 * 4 - bitti.width
                simge: Tema.i.ara
                placeholderText: "Bul"
                ad: "Aranacak metin"
                rightPadding: sayiYazi.implicitWidth + 16
                onTextChanged: yenidenZaman.restart()
                Keys.onReturnPressed: (e) => c.adim(e.modifiers & Qt.ShiftModifier ? -1 : 1)
                Keys.onEnterPressed: (e) => c.adim(e.modifiers & Qt.ShiftModifier ? -1 : 1)
                Keys.onEscapePressed: c.kapat()
                Keys.onDownPressed: c.adim(1)
                Keys.onUpPressed: c.adim(-1)
                Text {
                    id: sayiYazi
                    anchors.right: parent.right; anchors.rightMargin: 10; anchors.verticalCenter: parent.verticalCenter
                    visible: aranan.text !== ""
                    color: !c.buyuk && c.sonuc.sayi === 0 ? (Tema.koyu ? Tema.kirmizi : Qt.darker(Tema.kirmizi, 1.35)) : Tema.metin2
                    font.family: Tema.yazi; font.pixelSize: Tema.yz(12)
                    text: c.buyuk ? (c.buyukSatir >= 0 ? "Satır " + (c.buyukSatir + 1) : "")
                          : c.sonuc.sayi === 0 ? "Bulunamadı"
                          : (c.sonuc.etkin + 1) + " / " + c.sonuc.sayi + (c.sonuc.tasti ? "+" : "")
                }
            }
            SimgeDugme { kod: Tema.i.yukari; ipucu: "Önceki (Shift+F3)"; onTiklandi: c.adim(-1); anchors.verticalCenter: parent.verticalCenter }
            SimgeDugme { kod: Tema.i.asagi; ipucu: "Sonraki (F3)"; onTiklandi: c.adim(1); anchors.verticalCenter: parent.verticalCenter }
            SimgeDugme { kod: 0xF0B34; ipucu: "Büyük/küçük harfe duyarlı"; secili: c.bk; onTiklandi: c.bk = !c.bk; anchors.verticalCenter: parent.verticalCenter }
            SimgeDugme { kod: 0xF0FB9; ipucu: "Yalnız tam sözcükler"; secili: c.tam; enabled: !c.buyuk; onTiklandi: c.tam = !c.tam; anchors.verticalCenter: parent.verticalCenter }
            Item { id: durum; width: 1; height: 1 }
            Dugme { id: bitti; yazi: "Bitti"; implicitHeight: 28; onTiklandi: c.kapat(); anchors.verticalCenter: parent.verticalCenter }
        }
        Row {
            visible: c.degistirAcik && !c.buyuk
            spacing: 6; width: parent.width
            Alan {
                id: yeni
                width: aranan.width
                simge: 0xF06D4
                placeholderText: "Şununla değiştir"
                ad: "Yeni metin"
                onAccepted: c.degistir()
                Keys.onEscapePressed: c.kapat()
            }
            Dugme { yazi: "Değiştir"; implicitHeight: 28; etkin: c.sonuc.s >= 0; onTiklandi: c.degistir(); anchors.verticalCenter: parent.verticalCenter }
            Dugme { yazi: "Tümünü Değiştir"; implicitHeight: 28; etkin: c.sonuc.sayi > 0; onTiklandi: c.tumunu(); anchors.verticalCenter: parent.verticalCenter }
            Text { id: bildirim; anchors.verticalCenter: parent.verticalCenter; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: Tema.yz(12) }
        }
    }
    Rectangle { width: parent.width; height: 1; anchors.bottom: parent.bottom; color: Tema.cizgi }
}
