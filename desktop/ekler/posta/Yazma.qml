import QtQuick
import QtQuick.Controls.Basic as C
import QtQuick.Dialogs
import QtCore
import Angora

// Yazma penceresi. y: Posta.yaz() / gidenDuzenle() / mailto() içeriği. Yazılan birkaç saniyede bir diske alınır.
Pencere {
    id: w
    property var y: ({})
    property var ana
    property var ekler: []
    property string hesap: ""
    property bool alintiVar: true
    property bool _hazir: false
    property bool _bitti: false
    property bool degisti: false
    property var bicim: ({})
    signal kapandi
    kayitAdi: "posta-yazma"
    title: konu.text.trim() || "Yeni İleti"
    width: 720; height: 620; minimumWidth: 480; minimumHeight: 380

    readonly property var h: Posta.hesaplar.find(function (x) { return x.kimlik === hesap }) || Posta.hesaplar[0] || ({})
    readonly property real ekBoyut: ekler.reduce(function (t, e) { return t + e.boyut }, 0)
    function topla() { return { no: y.no, hesap: h.kimlik || "", kime: kime.text, cc: cc.text, bcc: bcc.text, konu: konu.text, alinti: alintiVar ? y.alinti : "", ekler: ekler, yanitlanan: y.yanitlanan, referanslar: y.referanslar, taslak: y.taslak, yanit: y.yanit } }
    function islendi() { if (_hazir) { degisti = true; kayit.restart() } }
    function bos() { return !kime.text.trim() && !cc.text.trim() && !konu.text.trim() && !ekler.length && !te.getText(0, te.length).trim() }
    function bitir() { _bitti = true; kayit.stop(); w.close() }
    function gonder(zorla) {
        kime.oneriler = []
        if (!zorla && !konu.text.trim()) { iletisim.soru("Konu yazılmadı", "İleti konusuz gönderilsin mi?", "Gönder", function () { w.gonder(1) }); return }
        if (zorla !== 2 && !ekler.length && /\b(ekte|ektedir|ekteki|ekli|ekledim|ilişikte|attached|attachment)\b/i.test(te.getText(0, te.length))) {
            iletisim.soru("Ek eklemeyi unuttunuz mu?", "İletide ekten söz ediyorsunuz ama ek yok.", "Yine de Gönder", function () { w.gonder(2) }); return }
        var hata = Posta.gonder(topla(), te.textDocument)
        if (hata) iletisim.bilgi("Gönderilemedi", hata); else bitir()
    }
    function ekle(urller) { ekler = ekler.concat(Posta.ekHazirla(urller)); islendi() }
    function dur() { bicim = Posta.bicimDurumu(te.textDocument, te.selectionStart, te.selectionEnd) }
    function uygula(f) { var s = te.selectionStart, e = te.selectionEnd; f(s, e); te.select(s, e); te.forceActiveFocus(); dur(); islendi() }
    function baglantiSor() {
        var s = te.selectionStart, e = te.selectionEnd
        iletisim.soru("Bağlantı", s === e ? "Adres yazılan yere eklenir." : "Seçili metin bağlantıya dönüşür. Kaldırmak için alanı boşaltın.", "Tamam",
                      function (u) { Posta.baglanti(te.textDocument, s, e, u, String(Tema.vurgu)); w.islendi(); te.forceActiveFocus() }, { alan: true, varsayilan: bicim.baglanti || "" })
    }
    Component.onCompleted: {
        hesap = y.hesap; kime.text = y.kime; cc.text = y.cc; bcc.text = y.bcc; konu.text = y.konu; ekler = y.ekler || []
        te.text = y.govde || ""; te.cursorPosition = 0
        ccAcik = y.cc !== "" || y.bcc !== ""; w._hazir = true
        if (!y.kime) kime.odakla(); else te.forceActiveFocus()
    }
    property bool ccAcik: false
    onClosing: (o) => {
        if (_bitti || !degisti || bos()) { if (!_bitti) Posta.yazilanSil(y.no); w.kapandi(); return }
        o.accepted = false; kapatSor.open()
    }
    Timer { id: kayit; interval: 3000; onTriggered: Posta.yazilanKaydet(w.topla(), te.textDocument) }
    Shortcut { sequences: ["Ctrl+Return", "Ctrl+Enter"]; onActivated: w.gonder(0) }
    Shortcut { sequence: "Ctrl+B"; onActivated: w.uygula(function (s, e) { Posta.bicim(te.textDocument, s, e, "kalin") }) }
    Shortcut { sequence: "Ctrl+I"; onActivated: w.uygula(function (s, e) { Posta.bicim(te.textDocument, s, e, "italik") }) }
    Shortcut { sequence: "Ctrl+U"; onActivated: w.uygula(function (s, e) { Posta.bicim(te.textDocument, s, e, "alti") }) }
    Shortcut { sequence: "Ctrl+K"; onActivated: w.baglantiSor() }
    Shortcut { sequence: "Ctrl+S"; onActivated: { var r = Posta.taslakKaydet(w.topla(), te.textDocument); if (r) iletisim.bilgi("Kaydedilemedi", r); else w.bitir() } }

    araclar: [ SimgeDugme { kod: 0xF03E2; ipucu: "Dosya ekle"; onTiklandi: dosya.open() },
               Dugme { yazi: "Gönder"; simge: 0xF048A; birincil: true; etkin: kime.text.trim() !== "" || cc.text.trim() !== "" || bcc.text.trim() !== ""; onTiklandi: w.gonder(0) } ]

    Rectangle { anchors.fill: parent; anchors.bottomMargin: altYer.height; color: Tema.koyu ? "transparent" : "#FFFFFF" }
    Column {
        id: alanlar
        width: parent.width; z: 5
        AliciAlani { id: kime; z: 4; etiket: "Kime:"; onTextChanged: w.islendi()
            Text { visible: !w.ccAcik; anchors.verticalCenter: parent ? parent.verticalCenter : undefined; text: "Bilgi / Gizli"; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: Tema.yz(12); Accessible.role: Accessible.Button; Accessible.name: "Bilgi ve gizli alanlarını göster"
                   MouseArea { anchors.fill: parent; anchors.margins: -6; cursorShape: Qt.PointingHandCursor; onClicked: { w.ccAcik = true; cc.odakla() } } } }
        AliciAlani { id: cc; z: 3; visible: w.ccAcik; etiket: "Bilgi:"; onTextChanged: w.islendi() }
        AliciAlani { id: bcc; z: 2; visible: w.ccAcik; etiket: "Gizli:"; onTextChanged: w.islendi() }
        Item {
            width: parent.width; height: Tema.yz(38)
            Text { id: kl; x: 20; anchors.verticalCenter: parent.verticalCenter; text: "Konu:"; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: Tema.yz(13) }
            TextInput { id: konu; anchors.left: kl.right; anchors.leftMargin: 8; anchors.right: parent.right; anchors.rightMargin: 20; anchors.verticalCenter: parent.verticalCenter; clip: true; selectByMouse: true; activeFocusOnTab: true; color: Tema.metin; selectionColor: Tema.secim; selectedTextColor: "white"
                        font.family: Tema.yazi; font.pixelSize: Tema.yz(13); font.weight: Font.DemiBold; Accessible.name: "Konu"; onTextChanged: w.islendi(); onAccepted: te.forceActiveFocus(); KeyNavigation.tab: te }
            Rectangle { x: 20; width: parent.width - 40; height: 1; anchors.bottom: parent.bottom; color: Tema.cizgi; opacity: 0.7 }
        }
        Item {
            visible: Posta.hesaplar.length > 1; width: parent.width; height: visible ? Tema.yz(38) : 0
            Text { id: gl; x: 20; anchors.verticalCenter: parent.verticalCenter; text: "Kimden:"; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: Tema.yz(13) }
            Text { anchors.left: gl.right; anchors.leftMargin: 8; anchors.verticalCenter: parent.verticalCenter; text: (w.h.ad ? w.h.ad + " <" + w.h.eposta + ">" : w.h.eposta || "") + "  ▾"; textFormat: Text.PlainText; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: Tema.yz(13)
                   MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: { var q = mapToItem(null, 0, height + 6); menu.goster(q.x, q.y, Posta.hesaplar.map(function (x) { return { yazi: x.eposta, tik: x.kimlik === w.hesap, eylem: function () { w.hesap = x.kimlik; w.islendi() } } })) } } }
            Rectangle { x: 20; width: parent.width - 40; height: 1; anchors.bottom: parent.bottom; color: Tema.cizgi; opacity: 0.7 }
        }
    }
    Flickable {
        id: akis
        anchors.top: alanlar.bottom; anchors.bottom: altYer.top; width: parent.width; clip: true; boundsBehavior: Flickable.StopAtBounds
        contentWidth: width; contentHeight: te.height + (alinti.visible ? alinti.height + 24 : 0) + 20
        C.ScrollBar.vertical: C.ScrollBar { policy: akis.contentHeight > akis.height ? C.ScrollBar.AsNeeded : C.ScrollBar.AlwaysOff }
        TextEdit {
            id: te
            width: parent.width; height: Math.max(contentHeight + 32, akis.height - (alinti.visible ? alinti.height + 44 : 20)); leftPadding: 20; rightPadding: 20; topPadding: 16
            textFormat: TextEdit.RichText; wrapMode: TextEdit.Wrap; selectByMouse: true; persistentSelection: true; color: Tema.metin; selectionColor: Tema.secim; selectedTextColor: "white"
            font.family: Tema.yazi; font.pixelSize: Tema.yz(14); Accessible.name: "İleti metni"
            // Boş maddede Enter listeden çıkar
            Keys.onReturnPressed: (o) => { w.dur(); o.accepted = !!w.bicim.liste && !!w.bicim.bosSatir; if (o.accepted) w.uygula(function (s, e) { Posta.listeYap(te.textDocument, s, e, w.bicim.liste) }) }
            // Metin değişiminin içinden belgeye biçim yazılmaz: bir sonraki döngüde
            onTextChanged: { w.islendi(); Qt.callLater(function () { Posta.yazildi(te.textDocument, te.cursorPosition); w.dur() }) }
            onSelectionStartChanged: w.dur(); onSelectionEndChanged: w.dur()
            onCursorRectangleChanged: { var r = cursorRectangle; if (r.y < akis.contentY) akis.contentY = Math.max(0, r.y - 10); else if (r.y + r.height > akis.contentY + akis.height) akis.contentY = r.y + r.height - akis.height + 14 }
        }
        Rectangle {
            id: alinti
            visible: !!w.y.alinti; x: 20; y: te.height + 4; width: aq.width + 24; height: 30; radius: 8; color: Tema.koyu ? "#29292C" : "#F0F0F2"
            Row { id: aq; x: 12; anchors.verticalCenter: parent.verticalCenter; spacing: 8
                Simge { kod: w.alintiVar ? 0xF0132 : 0xF0131; boyut: 16; color: w.alintiVar ? Tema.vurgu : Tema.metin2; anchors.verticalCenter: parent.verticalCenter }
                Text { text: w.y.yanitlanan ? "Önceki iletiyi alıntıla" : "İletilen iletiyi ekle"; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: Tema.yz(12); anchors.verticalCenter: parent.verticalCenter } }
            Accessible.role: Accessible.CheckBox; Accessible.name: "Önceki iletiyi ekle"; Accessible.checked: w.alintiVar
            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: { w.alintiVar = !w.alintiVar; w.islendi() } }
        }
        DropArea { anchors.fill: parent; keys: ["text/uri-list"]; onDropped: (d) => { if (d.hasUrls) { w.ekle(d.urls); d.accept() } }
                   Rectangle { visible: parent.containsDrag; anchors.fill: parent; anchors.margins: 10; radius: 10; color: Tema.saydam(Tema.vurgu, 0.12); border.width: 2; border.color: Tema.vurgu
                               Text { anchors.centerIn: parent; text: "Eklemek için bırakın"; color: Tema.vurgu; font.family: Tema.yazi; font.pixelSize: 15; font.weight: Font.DemiBold } } }
    }
    Column {
        id: altYer
        anchors.bottom: parent.bottom; width: parent.width
        Flow {
            visible: w.ekler.length > 0; x: 20; width: parent.width - 40; spacing: 6; bottomPadding: 8
            Repeater { model: w.ekler
                Rectangle { required property var modelData; required property int index
                    width: en.width + 64; height: 30; radius: 8; color: Tema.koyu ? "#29292C" : "#F0F0F2"
                    Simge { x: 9; anchors.verticalCenter: parent.verticalCenter; kod: 0xF03E2; boyut: 15; color: Tema.metin2 }
                    Text { id: en; x: 30; anchors.verticalCenter: parent.verticalCenter; width: Math.min(implicitWidth, 240); elide: Text.ElideMiddle; textFormat: Text.PlainText; text: modelData.ad + "  " + modelData.boyutYazi; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: Tema.yz(12) }
                    SimgeDugme { anchors.right: parent.right; anchors.rightMargin: 3; anchors.verticalCenter: parent.verticalCenter; width: 24; height: 24; kod: Tema.i.kapat; boyut: 13; ad: "Eki kaldır"; onTiklandi: { w.ekler = w.ekler.filter(function (_e, i) { return i !== index }); w.islendi() } } } }
            Text { visible: w.ekBoyut > 20000000; width: parent.width; wrapMode: Text.WordWrap; text: "Ekler büyük; çoğu posta sunucusu 20-25 MB üstünü geri çevirir."; color: Tema.turuncu; font.family: Tema.yazi; font.pixelSize: Tema.yz(12) }
        }
        Rectangle { width: parent.width; height: 1; color: Tema.cizgi }
        Row {
            x: 14; height: 42; spacing: 3
            component B: SimgeDugme { anchors.verticalCenter: parent ? parent.verticalCenter : undefined }
            B { kod: 0xF0264; ipucu: "Kalın (Ctrl+B)"; secili: !!w.bicim.kalin; onTiklandi: w.uygula(function (s, e) { Posta.bicim(te.textDocument, s, e, "kalin") }) }
            B { kod: 0xF0277; ipucu: "İtalik (Ctrl+I)"; secili: !!w.bicim.italik; onTiklandi: w.uygula(function (s, e) { Posta.bicim(te.textDocument, s, e, "italik") }) }
            B { kod: 0xF0287; ipucu: "Altı çizili (Ctrl+U)"; secili: !!w.bicim.alti; onTiklandi: w.uygula(function (s, e) { Posta.bicim(te.textDocument, s, e, "alti") }) }
            B { kod: 0xF0279; ipucu: "Madde işareti"; secili: w.bicim.liste === "madde"; onTiklandi: w.uygula(function (s, e) { Posta.listeYap(te.textDocument, s, e, "madde") }) }
            B { kod: 0xF027B; ipucu: "Numaralı liste"; secili: w.bicim.liste === "sirali"; onTiklandi: w.uygula(function (s, e) { Posta.listeYap(te.textDocument, s, e, "sirali") }) }
            B { kod: 0xF0337; ipucu: "Bağlantı (Ctrl+K)"; secili: !!w.bicim.baglanti; onTiklandi: w.baglantiSor() }
        }
    }
    FileDialog { id: dosya; title: "Dosya Ekle"; fileMode: FileDialog.OpenFiles; currentFolder: StandardPaths.standardLocations(StandardPaths.HomeLocation)[0]; onAccepted: w.ekle(selectedFiles) }
    C.Popup {
        id: kapatSor
        parent: C.Overlay.overlay; modal: true; x: (parent.width - width) / 2; y: 60; width: 400; padding: 22; focus: true
        C.Overlay.modal: Rectangle { color: "#40000000" }
        background: Rectangle { radius: 12; color: Tema.koyu ? "#2C2C2E" : "#FFFFFF"; border.color: Tema.cizgi }
        contentItem: Column {
            spacing: 14
            Text { width: parent.width; wrapMode: Text.WordWrap; text: "Bu ileti taslak olarak kaydedilsin mi?"; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: Tema.yz(15); font.weight: Font.Bold }
            Text { width: parent.width; wrapMode: Text.WordWrap; text: "Taslaklar klasörünüzden, başka aygıtlardan da devam edebilirsiniz."; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: Tema.yz(13) }
            Row { anchors.right: parent.right; spacing: 8
                Dugme { yazi: "Kaydetme"; tehlike: true; onTiklandi: { Posta.yazilanSil(w.y.no); kapatSor.close(); w.bitir() } }
                Dugme { yazi: "Vazgeç"; onTiklandi: kapatSor.close() }
                Dugme { yazi: "Kaydet"; birincil: true; onTiklandi: { kapatSor.close(); var r = Posta.taslakKaydet(w.topla(), te.textDocument); if (r) iletisim.bilgi("Kaydedilemedi", r); else w.bitir() } } }
        }
    }
    AcilirMenu { id: menu; parent: C.Overlay.overlay }
    Iletisim { id: iletisim; parent: C.Overlay.overlay }
}
