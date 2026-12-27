import QtQuick
import QtQuick.Controls.Basic as C
import QtWebEngine
import Angora

// Okuma alanı: başlık, eylemler, ekler, ileti gövdesi. Gövde JavaScript'siz ve ağsız gösterilir (posta/web.py).
Rectangle {
    id: o
    property var ana
    property int kimlik: 0
    property var b: ({})
    property bool uzak: false
    property string hata: ""
    property string sonra: ""             // gövde inince yapılacak iş (yanitla | hepsi | ilet | taslak)
    readonly property bool hazir: kimlik !== 0 && b.bekle === false
    color: Tema.koyu ? "#1E1E20" : "#FFFFFF"

    function ac(k) { if (k === kimlik && hazir) return; kimlik = k; uzak = false; hata = ""; sonra = ""; yukle() }
    function birak() { kimlik = 0; b = ({}); hata = ""; okunduZaman.stop() }
    function yukle() {
        b = Posta.ac(kimlik, uzak, Tema.koyu, String(Tema.vurgu))
        if (!b.kimlik) { birak(); return }
        if (hazir) { if (b.url) w.url = b.url; if (!b.okundu && b.tur !== "taslak" && Posta.ayarlar.okunduSay) okunduZaman.restart()
                     if (sonra) { var t = sonra; sonra = ""; ana.yazma(Posta.yaz(t, kimlik)) } }
    }
    function geldi(k, h) { if (k !== kimlik) return; if (h) hata = h; else if (!hazir) yukle() }
    function yildizDegistir() { var y = !b.yildiz; Posta.yildizla([kimlik], y); b = Object.assign({}, b, { yildiz: y }) }
    function baglanti(u) {
        if (/^mailto:/i.test(u)) { ana.yazma(Posta.mailto(u)); return }
        if (!/^(https?|tel):/i.test(u)) return
        var s = (b.supheli || []).some(function (x) { return x === u || x + "/" === u || encodeURI(x) === u })
        if (!s) { Posta.baglantiAc(u); return }
        ana.iletisim.soru("Bu bağlantı yazdığından farklı bir siteye gidiyor", "Gerçek adres:\n" + u.slice(0, 300) + "\n\nOltalama e-postaları bunu sık yapar. Göndereni tanımıyorsanız açmayın.",
                          "Yine de Aç", function () { Posta.baglantiAc(u) }, { tehlike: true })
    }
    Timer { id: okunduZaman; interval: 700; onTriggered: if (o.kimlik) { Posta.okundu([o.kimlik], true); o.b = Object.assign({}, o.b, { okundu: true }) } }
    Connections { target: Tema; function onKoyuChanged() { if (o.hazir) o.yukle() } }

    Column {
        visible: o.kimlik === 0; anchors.centerIn: parent; spacing: 12
        Simge { anchors.horizontalCenter: parent.horizontalCenter; kod: 0xF01EF; boyut: 56; color: Tema.koyu ? "#3A3A3D" : "#D8D8DD" }
        Text { anchors.horizontalCenter: parent.horizontalCenter; text: o.ana.secililer.length > 1 ? o.ana.secililer.length + " ileti seçili" : "Okumak için bir ileti seçin"; color: Tema.metin3; font.family: Tema.yazi; font.pixelSize: Tema.yz(14) }
        Row { visible: o.ana.secililer.length > 1; anchors.horizontalCenter: parent.horizontalCenter; spacing: 8
            Dugme { yazi: "Okundu Yap"; onTiklandi: Posta.okundu(o.ana.secililer, true) }
            Dugme { yazi: "Arşivle"; onTiklandi: o.ana.tasi(o.ana.secililer.slice(), "arsiv") }
            Dugme { yazi: "Sil"; tehlike: true; onTiklandi: o.ana.sil(o.ana.secililer.slice()) } }
    }

    Column {
        id: ust
        visible: o.kimlik !== 0; width: parent.width
        Item {
            width: parent.width; height: baslik.height + 26
            Row {
                id: eylemler
                anchors.right: parent.right; anchors.rightMargin: 14; y: 14; spacing: 2
                Dugme { visible: o.b.tur === "taslak"; yazi: "Düzenle"; birincil: true; etkin: o.hazir; onTiklandi: o.ana.yanitla("taslak", o.kimlik) }
                SimgeDugme { visible: o.b.tur !== "taslak"; kod: 0xF045A; ipucu: "Yanıtla (Ctrl+R)"; etkin: o.hazir; onTiklandi: o.ana.yanitla("yanitla", o.kimlik) }
                SimgeDugme { visible: o.b.tur !== "taslak"; kod: 0xF045B; ipucu: "Tümünü yanıtla (Ctrl+Shift+R)"; etkin: o.hazir; onTiklandi: o.ana.yanitla("hepsi", o.kimlik) }
                SimgeDugme { visible: o.b.tur !== "taslak"; kod: 0xF028D; ipucu: "İlet (Ctrl+Shift+F)"; etkin: o.hazir; onTiklandi: o.ana.yanitla("ilet", o.kimlik) }
                Item { width: 8; height: 1 }
                SimgeDugme { visible: o.b.tur !== "arsiv" && o.b.tur !== "taslak"; kod: 0xF003C; ipucu: "Arşivle (E)"; onTiklandi: o.ana.tasi([o.kimlik], "arsiv") }
                SimgeDugme { kod: Tema.i.cop; ipucu: "Sil (Del)"; onTiklandi: o.ana.sil([o.kimlik]) }
                SimgeDugme { id: dahaDugme; kod: 0xF01D8; ipucu: "Diğer"; onTiklandi: {
                    var q = mapToItem(null, 0, height + 4), k = o.kimlik, t = o.ana.tasiMenusu([k], o.b.hesap), l = [
                        { yazi: o.b.yildiz ? "Yıldızı Kaldır" : "Yıldızla", simge: Tema.i.yildiz, kisayol: "S", eylem: o.yildizDegistir },
                        { yazi: "Okunmadı Yap", simge: 0xF01EE, kisayol: "U", eylem: function () { okunduZaman.stop(); Posta.okundu([k], false) } }]
                    if (t.length) l.push({ yazi: "Taşı", simge: 0xF1246, alt: t })
                    l.push(o.b.tur === "istenmeyen" ? { yazi: "İstenmeyen Değil", simge: 0xF0687, eylem: function () { o.ana.tasi([k], "gelen") } }
                                                   : { yazi: "İstenmeyen Olarak Bildir", simge: 0xF0CE6, eylem: function () { o.ana.tasi([k], "istenmeyen") } })
                    if (o.b.abonelik) l.push({ ayrac: true }, { yazi: "Aboneliği İptal Et…", simge: 0xF0156, eylem: function () {
                        o.ana.iletisim.soru("Bu listeden çıkılsın mı?", /^mailto:/.test(o.b.abonelik) ? "Gönderene bir iptal e-postası hazırlanır." : "Gönderenin iptal sayfası tarayıcınızda açılır.", "Devam", function () { o.baglanti(o.b.abonelik) }) } })
                    o.ana.menu.goster(q.x - 190, q.y, l) } }
            }
            Column {
                id: baslik
                x: 24; y: 16; width: parent.width - 48; spacing: 14
                TextEdit { width: parent.width - eylemler.width - 12; text: o.b.konu || ""; textFormat: TextEdit.PlainText; readOnly: true; selectByMouse: true; wrapMode: TextEdit.Wrap; color: Tema.metin; selectionColor: Tema.secim
                           font.family: Tema.yazi; font.pixelSize: Tema.yz(20); font.weight: Font.Bold; Accessible.role: Accessible.Heading; Accessible.name: text }
                Item {
                    width: parent.width; height: Math.max(40, kisi.height)
                    Rectangle { id: av; width: 40; height: 40; radius: 20; color: o.b.renk || Tema.gri; Text { anchors.centerIn: parent; text: o.b.harf || ""; color: "white"; font.family: Tema.yazi; font.pixelSize: 17; font.weight: Font.DemiBold } }
                    Column {
                        id: kisi
                        anchors.left: av.right; anchors.leftMargin: 12; anchors.right: tr.left; anchors.rightMargin: 12; spacing: 2
                        // Görünen ad taklit edilebilir: gerçek adres her zaman yanında yazar
                        TextEdit { width: parent.width; height: implicitHeight; clip: true; readOnly: true; selectByMouse: true; selectionColor: Tema.secim; wrapMode: TextEdit.WrapAnywhere; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: Tema.yz(13); font.weight: Font.DemiBold; textFormat: TextEdit.PlainText
                                   text: (o.b.kimden || "") + (o.b.adres && o.b.adres !== o.b.kimden ? "  <" + o.b.adres + ">" : "") }
                        Text { width: parent.width; elide: Text.ElideRight; maximumLineCount: kt.containsMouse ? 8 : 1; wrapMode: Text.Wrap; textFormat: Text.PlainText; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: Tema.yz(12)
                               text: "Kime: " + (o.b.kime || "") + (o.b.cc ? "   Bilgi: " + o.b.cc : ""); MouseArea { id: kt; anchors.fill: parent; hoverEnabled: true; acceptedButtons: Qt.NoButton } }
                    }
                    Text { id: tr; anchors.right: parent.right; y: 2; text: o.b.tarih || ""; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: Tema.yz(12) }
                }
                Flow {
                    visible: (o.b.ekler || []).length > 0; width: parent.width; spacing: 8
                    Repeater {
                        model: o.b.ekler || []
                        Rectangle {
                            id: ek
                            required property var modelData
                            width: Math.min(260, ea.implicitWidth + 58); height: 44; radius: 9; color: em.containsMouse ? Tema.yuzey2 : Tema.koyu ? "#29292C" : "#F5F5F7"; border.color: Tema.cizgi
                            Accessible.role: Accessible.Button; Accessible.name: "Ek: " + modelData.ad; Accessible.onPressAction: ek.ac()
                            function ac() { if (modelData.tehlikeli) o.ana.iletisim.soru("“" + modelData.ad + "” bu pencereden açılmaz", "Bu tür dosyalar bilgisayarda program çalıştırabilir. Göndereni tanıyorsanız kaydedip oradan açabilirsiniz.", "Kaydet", function () { Posta.ekKaydet(o.kimlik, ek.modelData.sira) })
                                            else Posta.ekAc(o.kimlik, modelData.sira) }
                            Simge { x: 11; anchors.verticalCenter: parent.verticalCenter; boyut: 22; color: ek.modelData.tehlikeli ? Tema.turuncu : Tema.vurgu
                                    kod: ek.modelData.tehlikeli ? 0xF0026 : /^image\//.test(ek.modelData.tur) ? Tema.i.resim : /pdf$/.test(ek.modelData.tur) ? 0xF0226 : /zip|compress|rar/.test(ek.modelData.tur) ? Tema.i.zip : Tema.i.belge }
                            Text { id: ea; x: 42; y: 6; width: Math.min(implicitWidth, 206); text: ek.modelData.ad; textFormat: Text.PlainText; elide: Text.ElideMiddle; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: Tema.yz(12); font.weight: Font.Medium }
                            Text { x: 42; y: 23; text: ek.modelData.boyutYazi; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: Tema.yz(11) }
                            MouseArea { id: em; anchors.fill: parent; hoverEnabled: true; acceptedButtons: Qt.LeftButton | Qt.RightButton
                                        onClicked: (m) => { if (m.button === Qt.LeftButton) { ek.ac(); return }
                                            var q = mapToItem(null, m.x, m.y); o.ana.menu.goster(q.x, q.y, [{ yazi: "Aç", devre: ek.modelData.tehlikeli, eylem: ek.ac }, { yazi: "İndirilenler'e Kaydet", simge: Tema.i.indir, eylem: function () { Posta.ekKaydet(o.kimlik, ek.modelData.sira) } }]) } }
                        }
                    }
                    SimgeDugme { width: 44; height: 44; kod: Tema.i.indir; boyut: 20; ipucu: "Ekleri İndirilenler'e kaydet"; onTiklandi: Posta.ekKaydet(o.kimlik, -1) }
                }
            }
        }
        Rectangle { width: parent.width; height: 1; color: Tema.cizgi }
        Rectangle {
            visible: o.hazir && o.b.uzak > 0; width: parent.width; height: visible ? 40 : 0; color: Tema.koyu ? "#29292C" : "#F5F5F7"
            Simge { id: us; x: 24; anchors.verticalCenter: parent.verticalCenter; kod: Tema.i.kalkan; boyut: 16; color: Tema.metin2 }
            Text { anchors.left: us.right; anchors.leftMargin: 9; anchors.right: ud.left; anchors.rightMargin: 10; anchors.verticalCenter: parent.verticalCenter; elide: Text.ElideRight; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: Tema.yz(12)
                   text: "Uzak resimler engellendi" }
            Row { id: ud; anchors.right: parent.right; anchors.rightMargin: 14; anchors.verticalCenter: parent.verticalCenter; spacing: 6
                Dugme { visible: o.width > 620 && o.b.tur !== "istenmeyen"; yazi: "Bu Gönderenden Hep Göster"; onTiklandi: { Posta.resimGuven(o.b.adres); o.uzak = true; o.yukle() } }
                Dugme { yazi: "Göster"; onTiklandi: { o.uzak = true; o.yukle() } } }
            Rectangle { width: parent.width; height: 1; anchors.bottom: parent.bottom; color: Tema.cizgi }
        }
    }
    WebEngineView {
        id: w
        visible: o.hazir
        anchors.top: ust.bottom; anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom; anchors.bottomMargin: 1; anchors.rightMargin: 1
        profile: Posta.profil
        backgroundColor: o.b.duz && Tema.koyu ? "#1E1E20" : "#FFFFFF"
        settings.javascriptEnabled: false
        settings.localContentCanAccessFileUrls: false
        settings.localContentCanAccessRemoteUrls: false
        settings.pluginsEnabled: false
        settings.localStorageEnabled: false
        settings.webGLEnabled: false
        settings.hyperlinkAuditingEnabled: false
        settings.dnsPrefetchEnabled: false
        settings.autoLoadIconsForPage: false
        settings.focusOnNavigationEnabled: false
        zoomFactor: Tema.olcek
        onNavigationRequested: (i) => { var u = String(i.url); if (/^angora-posta:/.test(u)) return; i.reject(); if (i.navigationType === WebEngineNavigationRequest.LinkClickedNavigation) o.baglanti(u) }
        onNewWindowRequested: (i) => o.baglanti(String(i.requestedUrl))
        onPermissionRequested: (i) => i.deny()
        onLinkHovered: (u) => { adres.text = /^angora-posta:/.test(u) ? "" : u }
        onContextMenuRequested: (i) => {
            i.accepted = true
            var l = [], q = w.mapToItem(null, i.position.x, i.position.y), u = String(i.linkUrl)
            if (u && !/^angora-posta:/.test(u)) l.push({ yazi: "Bağlantıyı Aç", eylem: function () { o.baglanti(u) } }, { yazi: "Bağlantıyı Kopyala", eylem: function () { w.triggerWebAction(WebEngineView.CopyLinkToClipboard) } }, { ayrac: true })
            l.push({ yazi: "Kopyala", kisayol: "Ctrl+C", devre: !i.selectedText, eylem: function () { w.triggerWebAction(WebEngineView.Copy) } }, { yazi: "Tümünü Seç", eylem: function () { w.triggerWebAction(WebEngineView.SelectAll) } })
            o.ana.menu.goster(q.x, q.y, l)
        }
        // Bağlantının gerçek adresi (tarayıcılardaki gibi sol altta)
        Rectangle { visible: adres.text !== ""; anchors.left: parent.left; anchors.bottom: parent.bottom; width: Math.min(parent.width * 0.8, adres.implicitWidth + 20); height: 24; topRightRadius: 6; color: Tema.koyu ? "#F22C2C2E" : "#F2F0F0F2"; border.color: Tema.cizgi
                    Text { id: adres; x: 10; width: parent.width - 20; anchors.verticalCenter: parent.verticalCenter; elide: Text.ElideMiddle; textFormat: Text.PlainText; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 12 } }
    }
    Text { visible: o.kimlik !== 0 && !o.hazir; anchors.centerIn: parent; width: parent.width - 80; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.WordWrap; text: o.hata || "İleti indiriliyor…"; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: Tema.yz(13) }
}
