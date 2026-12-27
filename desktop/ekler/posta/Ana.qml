import QtQuick
import QtQuick.Controls.Basic as C
import Angora

// Posta: solda hesaplar ve klasörler, ortada ileti listesi, sağda okuma alanı. Arka uç 'Posta' (posta/arka.py) hep yerel
// depodan okur; sunucuyla eşitleme arkada sürer. Yazma her ileti için ayrı penceredir (Yazma.qml).
Pencere {
    id: p
    title: !hesapVar ? "Posta" : arama !== "" ? "Arama" : klasorAdi
    altBaslik: !hesapVar ? "" : arama !== "" ? klasorAdi + " içinde" : secililer.length > 1 ? secililer.length + " ileti seçili" : okunmamisSayi > 0 ? okunmamisSayi + " okunmamış" : ""
    width: 1240; height: 780
    minimumWidth: 620; minimumHeight: 440
    kenarCubuguVar: Posta.hesaplar.length > 0
    kenarGenislik: 232

    property string klasor: "gelen:*"
    property string suzgec: ""
    property string arama: ""
    property var secililer: []
    property int odak: 0
    property int _capa: -1
    property var yazmalar: []
    readonly property bool hesapVar: Posta.hesaplar.length > 0
    // Dar pencerede liste ve okuma alanı yan yana sığmaz: ileti açılınca okuma alanı listenin yerini alır
    readonly property bool tekSutun: icerikKok.width < 720
    readonly property var klasorKaydi: Posta.klasorler.find(function (k) { return k.id === klasor }) || null
    readonly property string klasorTuru: klasorKaydi ? klasorKaydi.tur : klasor === "gelen:*" ? "gelen" : ""
    readonly property string klasorAdi: klasor === "gelen:*" ? "Gelen Kutusu" : klasor === "yildiz:*" ? "Yıldızlı" : klasorKaydi ? klasorKaydi.ad : "Posta"
    readonly property int okunmamisSayi: klasor === "yildiz:*" ? 0 : klasorKaydi ? klasorKaydi.okunmamis
                                         : Posta.klasorler.reduce(function (t, k) { return t + (k.tur === "gelen" ? k.okunmamis : 0) }, 0)

    function simge(tur) {
        return ({ gelen: 0xF0687, gonderilen: 0xF048A, taslak: 0xF0CB6, arsiv: 0xF003C, istenmeyen: 0xF0CE6, cop: Tema.i.cop, tumu: 0xF06EE })[tur] || 0xF0256
    }
    function klasorSec(k) { if (k === klasor && arama === "") { Posta.esitle(""); return }
                            aramaAlani.text = ""; arama = ""; suzgec = ""; klasor = k; temizle(); listele(); lv.positionViewAtBeginning() }
    function listele() { Posta.listele(klasor, suzgec, arama) }
    function temizle() { secililer = []; odak = 0; _capa = -1; okuma.birak() }
    function sec(satir, tus) {
        var k = Posta.model.kimlikte(satir)
        if (!k) return
        if (tus & Qt.ShiftModifier && _capa >= 0) {
            var l = []
            for (var i = Math.min(_capa, satir); i <= Math.max(_capa, satir); i++) l.push(Posta.model.kimlikte(i))
            secililer = l
        } else if (tus & Qt.ControlModifier) {
            secililer = secililer.indexOf(k) >= 0 ? secililer.filter(function (x) { return x !== k }) : secililer.concat([k])
            _capa = satir
        } else { secililer = [k]; _capa = satir }
        odak = k
        if (secililer.length === 1) { if (klasorTuru === "taslak" && !(tus & Qt.ControlModifier)) okuma.ac(secililer[0]); else okuma.ac(secililer[0]) }
        else okuma.birak()
    }
    function gez(yon, tus) {
        var i = Posta.model.satir(odak)
        var y = i < 0 ? 0 : Math.max(0, Math.min(Posta.model.sayi - 1, i + yon))
        sec(y, tus || 0); lv.positionViewAtIndex(y, ListView.Contain)
    }
    // Listeden kalkacak iletilerden sonrakine geç (macOS Mail gibi)
    function _sonrakine(idler) {
        var son = -1
        for (var i = 0; i < idler.length; i++) son = Math.max(son, Posta.model.satir(idler[i]))
        var aday = Posta.model.kimlikte(son + 1) || 0
        for (var j = son; !aday && j >= 0; j--) { var k = Posta.model.kimlikte(j); if (idler.indexOf(k) < 0) aday = k }
        return aday
    }
    function _git(aday) { if (aday && !tekSutun && Posta.model.satir(aday) >= 0) sec(Posta.model.satir(aday), 0); else temizle() }
    function tasi(idler, hedef) { if (!idler.length) return; var a = _sonrakine(idler), acik = idler.indexOf(odak) >= 0; Posta.tasi(idler, hedef); if (acik) _git(a) }
    function sil(idler) {
        if (!idler.length) return
        var a = _sonrakine(idler), acik = idler.indexOf(odak) >= 0
        if (Posta.sil(idler)) { if (acik) _git(a); return }
        iletisim.soru(idler.length === 1 ? "İleti kalıcı olarak silinsin mi?" : idler.length + " ileti kalıcı olarak silinsin mi?",
                      "Sunucudan da silinir. Bu işlem geri alınamaz.", "Sil", function () { Posta.kaliciSil(idler); if (acik) _git(a) }, { tehlike: true })
    }
    function okunduYap(idler, acik) { Posta.okundu(idler, acik) }
    function yazma(y) {
        if (!y || !y.no) return
        var c = Qt.createComponent("Yazma.qml")
        if (c.status !== Component.Ready) { console.warn("posta:", c.errorString()); return }
        var w = c.createObject(null, { y: y, ana: p })
        yazmalar = yazmalar.concat([w])
        w.kapandi.connect(function () { yazmalar = yazmalar.filter(function (x) { return x !== w }); w.destroy(400); if (!p.visible && !yazmalar.length) p.close() })
        w.requestActivate()
    }
    function yeni() { yazma(Posta.yaz("yeni", 0)) }
    function yanitla(tur, k) { if (okuma.hazir && okuma.kimlik === k) yazma(Posta.yaz(tur, k)); else { p.sec(Posta.model.satir(k), 0); okuma.sonra = tur } }
    function tasiMenusu(idler, hesap) {
        return Posta.klasorler.filter(function (k) { return k.hesap === hesap && k.id !== p.klasor && k.tur !== "tumu" && k.tur !== "taslak" && k.tur !== "gonderilen" })
            .map(function (k) { return { yazi: k.ad, simge: p.simge(k.tur), eylem: function () { p.tasi(idler, k.id) } } })
    }
    function hesapOf(k) { var b = okuma.kimlik === k ? okuma.b : null; return b ? b.hesap : p.klasorKaydi ? p.klasorKaydi.hesap : Posta.hesaplar.length === 1 ? Posta.hesaplar[0].kimlik : "" }
    function satirMenusu(k, okundu, yildiz, x, y) {
        var l = secililer.indexOf(k) >= 0 ? secililer.slice() : [k], tek = l.length === 1, h = hesapOf(k), t = h ? tasiMenusu(l, h) : []
        var o = []
        if (tek && klasorTuru === "taslak") o.push({ yazi: "Düzenle", simge: Tema.i.duzenle, eylem: function () { p.yanitla("taslak", k) } }, { ayrac: true })
        else if (tek) o.push({ yazi: "Yanıtla", simge: 0xF045A, kisayol: "Ctrl+R", eylem: function () { p.yanitla("yanitla", k) } },
                             { yazi: "Tümünü Yanıtla", simge: 0xF045B, kisayol: "Ctrl+Shift+R", eylem: function () { p.yanitla("hepsi", k) } },
                             { yazi: "İlet", simge: 0xF028D, kisayol: "Ctrl+Shift+F", eylem: function () { p.yanitla("ilet", k) } }, { ayrac: true })
        o.push({ yazi: okundu ? "Okunmadı Yap" : "Okundu Yap", simge: okundu ? 0xF01EE : 0xF01EF, eylem: function () { p.okunduYap(l, !okundu) } },
               { yazi: yildiz ? "Yıldızı Kaldır" : "Yıldızla", simge: Tema.i.yildiz, eylem: function () { Posta.yildizla(l, !yildiz) } }, { ayrac: true })
        if (klasorTuru !== "arsiv") o.push({ yazi: "Arşivle", simge: 0xF003C, kisayol: "E", eylem: function () { p.tasi(l, "arsiv") } })
        if (t.length) o.push({ yazi: "Taşı", simge: 0xF1246, alt: t })
        o.push(klasorTuru === "istenmeyen" ? { yazi: "İstenmeyen Değil", simge: 0xF0687, eylem: function () { p.tasi(l, "gelen") } }
                                          : { yazi: "İstenmeyen Olarak Bildir", simge: 0xF0CE6, eylem: function () { p.tasi(l, "istenmeyen") } },
               { yazi: "Sil", simge: Tema.i.cop, kisayol: "Del", tehlike: true, eylem: function () { p.sil(l) } })
        menu.goster(x, y, o)
    }
    function argumanlar(a) {
        if (!a || !a.length) return
        var i = a.indexOf("--ileti")
        if (i >= 0) { klasorSec("gelen:*"); _bildirim = [a[i + 1], Number(a[i + 2])]; _bildirimAc() }
        else if (/^mailto:/i.test(a[0]) && hesapVar) yazma(Posta.mailto(a[0]))
    }
    property var _bildirim: null
    function _bildirimAc() {
        if (!_bildirim) return
        var k = Posta.uidBul(_bildirim[0], _bildirim[1]), s = k ? Posta.model.satir(k) : -1
        if (s >= 0) { _bildirim = null; sec(s, 0); Qt.callLater(lv.goster, s) } else Posta.esitle("")
    }
    function alt(metin, no) { altCubuk.metin = metin; altCubuk.no = no || ""; altCubuk.acik = true; altZaman.interval = no ? (no.indexOf("giden:") === 0 ? Posta.ayarlar.geriAlSure * 1000 : 6000) : 4000; altZaman.restart() }

    onActiveChanged: Posta.onde(active)
    Component.onCompleted: { listele(); argumanlar(Uyg.argumanlar); Posta.yazilanlar().forEach(function (y) { p.yazma(y) }) }
    onClosing: (o) => {
        if (yazmalar.length) { o.accepted = false; p.hide(); return }       // yazılan ileti varsa yalnız ana pencere kapanır
        if (Posta.kapan()) { o.accepted = false; p.hide() }
    }
    Connections { target: Uyg; function onIstendi(a) { Posta.kapanmaktanVazgec(); if (!p.visible) p.show(); p.argumanlar(a) } }
    Connections {
        target: Posta
        function onListeYenilendi() { p._bildirimAc() }
        function onIletiHazir(k, hata) { okuma.geldi(k, hata) }
        function onBilgi(m) { p.alt(m) }
        function onGeriAlinabilir(m, no) { p.alt(m, no) }
        function onCikabilir() { Uyg.cik() }
        function onAramaBitti(n) { aramaSuruyor = false; p.alt(n ? "Sunucuda " + n + " sonuç bulundu" : "Sunucuda sonuç yok") }
        function onHesaplarDegisti() { if (!p.hesapVar) p.temizle() }
    }
    property bool aramaSuruyor: false

    menuler: [
        { baslik: "Dosya", ogeler: [{ yazi: "Yeni İleti", kisayol: "Ctrl+N", eylem: p.yeni, devre: !p.hesapVar }, { yazi: "Postayı Yenile", kisayol: "F5", eylem: Posta.hepsiniEsitle },
                                    { ayrac: true }, { yazi: "Hesap Ekle…", eylem: function () { hesapEkle.ac(null) } }, { yazi: "Ayarlar…", kisayol: "Ctrl+,", eylem: function () { ayarlar.open() } },
                                    { ayrac: true }, { yazi: "Kapat", kisayol: "Ctrl+W", eylem: p.close }] },
        { baslik: "İleti", ogeler: [{ yazi: "Yanıtla", kisayol: "Ctrl+R", devre: !okuma.hazir, eylem: function () { p.yanitla("yanitla", p.odak) } },
                                    { yazi: "Tümünü Yanıtla", kisayol: "Ctrl+Shift+R", devre: !okuma.hazir, eylem: function () { p.yanitla("hepsi", p.odak) } },
                                    { yazi: "İlet", kisayol: "Ctrl+Shift+F", devre: !okuma.hazir, eylem: function () { p.yanitla("ilet", p.odak) } }, { ayrac: true },
                                    { yazi: "Arşivle", kisayol: "E", devre: !p.secililer.length, eylem: function () { p.tasi(p.secililer, "arsiv") } },
                                    { yazi: "Sil", kisayol: "Del", devre: !p.secililer.length, eylem: function () { p.sil(p.secililer) } }] }]

    Shortcut { sequence: "Ctrl+Q"; onActivated: p.close() }
    Shortcut { sequence: "Ctrl+N"; enabled: p.hesapVar; onActivated: p.yeni() }
    Shortcut { sequences: ["F5", "Ctrl+Shift+N"]; onActivated: Posta.hepsiniEsitle() }
    Shortcut { sequence: "Ctrl+F"; onActivated: { aramaAlani.forceActiveFocus(); aramaAlani.selectAll() } }
    Shortcut { sequence: "Ctrl+R"; enabled: okuma.hazir; onActivated: p.yanitla("yanitla", p.odak) }
    Shortcut { sequence: "Ctrl+Shift+R"; enabled: okuma.hazir; onActivated: p.yanitla("hepsi", p.odak) }
    Shortcut { sequence: "Ctrl+Shift+F"; enabled: okuma.hazir; onActivated: p.yanitla("ilet", p.odak) }
    Shortcut { sequence: "Ctrl+,"; onActivated: ayarlar.open() }
    Shortcut { sequence: "Ctrl+Z"; enabled: altCubuk.acik && altCubuk.no !== ""; onActivated: altCubuk.geriAl() }

    solAraclar: [ SimgeDugme { visible: p.tekSutun && okuma.kimlik !== 0; kod: Tema.i.geri; boyut: 22; ipucu: "Listeye dön"; onTiklandi: p.temizle() } ]
    araclar: [
        SimgeDugme { visible: p.hesapVar; kod: 0xF0450; ipucu: "Postayı yenile"; onTiklandi: Posta.hepsiniEsitle() },
        SimgeDugme { visible: p.hesapVar; kod: Tema.i.ayar; ipucu: "Ayarlar"; onTiklandi: ayarlar.open() },
        SimgeDugme { visible: p.hesapVar; kod: 0xF090C; ipucu: "Yeni ileti (Ctrl+N)"; onTiklandi: p.yeni() }
    ]

    // ── Kenar çubuğu ───────────────────────────────────────────
    component KlasorSatiri: Rectangle {
        id: ks
        property string k
        property string ad
        property int kod
        property int sayi: 0
        property bool vurgulu: false
        property string hedefHesap: ""
        width: parent ? parent.width : 200; height: Tema.yz(30); radius: 7
        readonly property bool secili: p.klasor === k
        color: birak.containsDrag ? Tema.saydam(Tema.vurgu, 0.35) : secili ? (Tema.koyu ? "#26FFFFFF" : "#17000000") : ka.containsMouse ? Tema.uzerinde : "transparent"
        Accessible.role: Accessible.Button; Accessible.name: ad + (sayi ? ", " + sayi + " okunmamış" : ""); Accessible.onPressAction: p.klasorSec(k)
        activeFocusOnTab: true
        Keys.onReturnPressed: p.klasorSec(k)
        Keys.onSpacePressed: p.klasorSec(k)
        OdakHalkasi { }
        Simge { id: ksi; x: 9; anchors.verticalCenter: parent.verticalCenter; boyut: 17; kod: ks.kod; color: ks.secili ? Tema.vurgu : Tema.metin2 }
        Text { anchors.left: ksi.right; anchors.leftMargin: 9; anchors.right: kss.left; anchors.rightMargin: 6; anchors.verticalCenter: parent.verticalCenter
               text: ks.ad; textFormat: Text.PlainText; elide: Text.ElideRight; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: Tema.yz(13); font.weight: ks.secili ? Font.DemiBold : Font.Normal }
        Text { id: kss; anchors.right: parent.right; anchors.rightMargin: 9; anchors.verticalCenter: parent.verticalCenter; text: ks.sayi > 0 ? ks.sayi : ""
               color: ks.vurgulu ? Tema.vurgu : Tema.metin3; font.family: Tema.yazi; font.pixelSize: Tema.yz(12); font.weight: ks.vurgulu ? Font.DemiBold : Font.Normal }
        MouseArea { id: ka; anchors.fill: parent; hoverEnabled: true; onClicked: p.klasorSec(ks.k) }
        DropArea { id: birak; anchors.fill: parent; keys: ["posta-ileti"]; enabled: /^\d+$/.test(ks.k); onDropped: (d) => p.tasi(d.source.tasinan, ks.k) }
    }
    kenarIcerik: Item {
        anchors.fill: parent
        Flickable {
            anchors.fill: parent; anchors.bottomMargin: gidenKutu.visible ? gidenKutu.height + 16 : 8
            contentHeight: kk.height + 16; clip: true; boundsBehavior: Flickable.StopAtBounds
            Column {
                id: kk
                x: 10; width: parent.width - 20; spacing: 1; topPadding: 4
                KlasorSatiri { k: "gelen:*"; ad: Posta.hesaplar.length > 1 ? "Tüm Gelen Kutuları" : "Gelen Kutusu"; kod: p.simge("gelen"); vurgulu: true
                               sayi: Posta.klasorler.reduce(function (t, x) { return t + (x.tur === "gelen" ? x.okunmamis : 0) }, 0) }
                KlasorSatiri { k: "yildiz:*"; ad: "Yıldızlı"; kod: Tema.i.yildiz }
                Repeater {
                    model: Posta.hesaplar
                    Column {
                        id: hs
                        required property var modelData
                        required property int index
                        property bool kapali: false
                        width: kk.width; spacing: 1
                        Item {
                            width: parent.width; height: Tema.yz(36)
                            Rectangle { x: 10; y: parent.height - 17; width: 8; height: 8; radius: 4; color: hs.modelData.renk; visible: Posta.hesaplar.length > 1 }
                            Text { x: Posta.hesaplar.length > 1 ? 25 : 9; width: parent.width - x - 30; anchors.bottom: parent.bottom; anchors.bottomMargin: 6; text: hs.modelData.etiket; textFormat: Text.PlainText; elide: Text.ElideRight
                                   color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: Tema.yz(11); font.weight: Font.DemiBold }
                            // Hesapta sorun varsa: neden ve çözüm tek tıkta
                            Simge { visible: hs.modelData.durum === "giris" || hs.modelData.durum === "cevrimdisi"; anchors.right: parent.right; anchors.rightMargin: 9; anchors.bottom: parent.bottom; anchors.bottomMargin: 5
                                    kod: hs.modelData.durum === "giris" ? 0xF0026 : 0xF0164; boyut: 15; color: hs.modelData.durum === "giris" ? Tema.turuncu : Tema.metin3 }
                            MouseArea { anchors.fill: parent; onClicked: {
                                if (hs.modelData.durum === "giris") iletisim.soru("“" + hs.modelData.eposta + "” hesabına girilemedi", hs.modelData.metin, "Yeniden Gir", function () { hesapEkle.ac(hs.modelData) })
                                else if (hs.modelData.durum === "cevrimdisi") { p.alt(hs.modelData.metin || "Çevrimdışı"); Posta.hepsiniEsitle() }
                                else hs.kapali = !hs.kapali } }
                        }
                        Repeater {
                            model: hs.kapali ? [] : Posta.klasorler.filter(function (k) { return k.hesap === hs.modelData.kimlik && !(k.tur === "gelen" && Posta.hesaplar.length === 1) })
                            KlasorSatiri { required property var modelData; k: modelData.id; ad: modelData.ad; kod: p.simge(modelData.tur); vurgulu: modelData.tur === "gelen"
                                           sayi: modelData.tur === "taslak" ? modelData.toplam : modelData.tur === "cop" || modelData.tur === "gonderilen" ? 0 : modelData.okunmamis }
                        }
                    }
                }
            }
        }
        // Giden: gönderilemeyen ya da bağlantı bekleyen iletiler
        Rectangle {
            id: gidenKutu
            readonly property var l: Posta.giden.filter(function (g) { return g.hata !== "" })
            visible: l.length > 0
            anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom; anchors.margins: 10
            height: gk.height + 22; radius: 10; color: Tema.koyu ? "#33FF9F0A" : "#26FF9F0A"
            Column {
                id: gk
                x: 12; y: 11; width: parent.width - 24; spacing: 7
                readonly property var g: gidenKutu.l[0] || ({})
                Text { width: parent.width; text: gk.g.durum === "hata" ? "Gönderilemedi" : "Gönderilmeyi bekliyor"; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: Tema.yz(12); font.weight: Font.DemiBold }
                Text { width: parent.width; text: (gk.g.konu || "") + "\n" + (gk.g.hata || ""); textFormat: Text.PlainText; wrapMode: Text.Wrap; maximumLineCount: 5; elide: Text.ElideRight; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: Tema.yz(11) }
                Row { spacing: 6
                    Dugme { yazi: "Şimdi Dene"; onTiklandi: Posta.yenidenGonder(gk.g.no) }
                    Dugme { yazi: "Düzenle"; onTiklandi: p.yazma(Posta.gidenDuzenle(gk.g.no)) } }
            }
        }
    }

    // ── İçerik ─────────────────────────────────────────────────
    Item {
        id: icerikKok
        anchors.fill: parent
        Rectangle {
            id: listePanel
            visible: p.hesapVar && (!p.tekSutun || okuma.kimlik === 0)
            width: p.tekSutun ? parent.width : Math.max(300, Math.min(400, parent.width * 0.36)); height: parent.height
            color: Tema.koyu ? "#202022" : "#FAFAFC"
            Rectangle { width: 1; height: parent.height; anchors.right: parent.right; color: Tema.cizgi; z: 2 }
            Alan {
                id: aramaAlani
                x: 12; y: 10; width: parent.width - 24; simge: Tema.i.ara; placeholderText: p.klasorAdi + " içinde ara"
                onTextChanged: aramaZaman.restart()
                Keys.onEscapePressed: { text = ""; lv.forceActiveFocus() }
                Keys.onDownPressed: lv.forceActiveFocus()
                Timer { id: aramaZaman; interval: 180; onTriggered: { p.arama = aramaAlani.text.trim(); p.listele() } }
            }
            Row {
                id: suzgecler
                x: 12; anchors.top: aramaAlani.bottom; anchors.topMargin: 8; spacing: 6
                Repeater {
                    model: [["", "Tümü"], ["okunmamis", "Okunmamış"], ["yildiz", "Yıldızlı"], ["ek", "Ekli"]]
                    Rectangle {
                        required property var modelData
                        readonly property bool secili: p.suzgec === modelData[0]
                        width: st.implicitWidth + 20; height: Tema.yz(24); radius: height / 2
                        color: secili ? Tema.saydam(Tema.vurgu, Tema.koyu ? 0.28 : 0.14) : sa.containsMouse ? Tema.uzerinde : "transparent"
                        Accessible.role: Accessible.Button; Accessible.name: modelData[1]; Accessible.onPressAction: sa.clicked(null)
                        Text { id: st; anchors.centerIn: parent; text: parent.modelData[1]; color: parent.secili ? (Tema.koyu ? "#8CC4FF" : Qt.darker(Tema.vurgu, 1.25)) : Tema.metin2; font.family: Tema.yazi; font.pixelSize: Tema.yz(12); font.weight: Font.Medium }
                        MouseArea { id: sa; anchors.fill: parent; hoverEnabled: true; onClicked: { p.suzgec = parent.modelData[0]; p.listele() } }
                    }
                }
            }
            ListView {
                id: lv
                anchors.top: suzgecler.bottom; anchors.topMargin: 6; anchors.bottom: parent.bottom; width: parent.width - 1
                clip: true; boundsBehavior: Flickable.StopAtBounds; model: Posta.model; reuseItems: true; cacheBuffer: 400
                activeFocusOnTab: true
                // Listenin başındayken gelen yeni ileti yukarıda gizli kalmasın
                Connections {
                    target: Posta.model
                    function onRowsInserted(ust, ilk, son) { if (ilk === 0 && lv.contentY - lv.originY < 60) Qt.callLater(lv.positionViewAtBeginning) }
                }
                function goster(i) { forceLayout(); if (i < 3) positionViewAtBeginning(); else positionViewAtIndex(i, ListView.Center) }
                Accessible.role: Accessible.List; Accessible.name: p.klasorAdi
                C.ScrollBar.vertical: C.ScrollBar { policy: lv.contentHeight > lv.height ? C.ScrollBar.AsNeeded : C.ScrollBar.AlwaysOff }
                onAtYEndChanged: if (atYEnd && count > 0) Posta.dahaFazla()
                Keys.onPressed: (o) => {
                    o.accepted = true
                    if (o.key === Qt.Key_Down || o.key === Qt.Key_J) p.gez(1, o.modifiers & Qt.ShiftModifier)
                    else if (o.key === Qt.Key_Up || o.key === Qt.Key_K) p.gez(-1, o.modifiers & Qt.ShiftModifier)
                    else if (o.key === Qt.Key_Delete || o.key === Qt.Key_Backspace) p.sil(p.secililer.slice())
                    else if (o.key === Qt.Key_E && !o.modifiers) p.tasi(p.secililer.slice(), "arsiv")
                    else if (o.key === Qt.Key_U && !o.modifiers) { p.okunduYap(p.secililer.slice(), false) }
                    else if (o.key === Qt.Key_S && !o.modifiers && okuma.kimlik) okuma.yildizDegistir()
                    else if (o.key === Qt.Key_A && o.modifiers & Qt.ControlModifier) { var l = []; for (var i = 0; i < Posta.model.sayi; i++) l.push(Posta.model.kimlikte(i)); p.secililer = l; okuma.birak() }
                    else if (o.key === Qt.Key_Escape) p.temizle()
                    else if (o.key === Qt.Key_Return && p.klasorTuru === "taslak" && p.odak) p.yanitla("taslak", p.odak)
                    else o.accepted = false
                }
                section.property: "bolum"
                section.delegate: Text { required property string section; text: section; leftPadding: 18; topPadding: 12; bottomPadding: 5; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: Tema.yz(11); font.weight: Font.DemiBold }
                delegate: Item {
                    id: s
                    required property int index
                    required property int kimlik
                    required property string kimden
                    required property string adres
                    required property string konu
                    required property string ozet
                    required property string tarih
                    required property bool okundu
                    required property bool yildiz
                    required property bool ek
                    required property bool yanitlandi
                    required property string harf
                    required property string renk
                    required property string hesapRenk
                    required property string yer
                    readonly property bool secili: p.secililer.indexOf(kimlik) >= 0
                    readonly property var tasinan: secili ? p.secililer.slice() : [kimlik]
                    readonly property bool vurgulu: secili && p.active
                    readonly property color yaziRenk: vurgulu ? "white" : Tema.metin
                    readonly property color solukRenk: vurgulu ? "#D9FFFFFF" : Tema.metin2
                    width: lv.width; height: Tema.yz(74)
                    Accessible.role: Accessible.ListItem
                    Accessible.name: (okundu ? "" : "Okunmamış. ") + kimden + ", " + konu + ", " + tarih
                    Rectangle {
                        anchors.fill: parent; anchors.leftMargin: 8; anchors.rightMargin: 8; anchors.topMargin: 1; anchors.bottomMargin: 1; radius: 9
                        color: s.secili ? (s.vurgulu ? Tema.vurgu : Tema.koyu ? "#48484A" : "#DCDCE0") : sm.containsMouse ? Tema.uzerinde : "transparent"
                    }
                    Rectangle { visible: !s.okundu; x: 14; y: 22; width: 8; height: 8; radius: 4; color: s.vurgulu ? "white" : Tema.vurgu }
                    Rectangle {
                        id: av
                        x: 28; y: 11; width: 34; height: 34; radius: 17; color: s.renk
                        Text { anchors.centerIn: parent; text: s.harf; color: "white"; font.family: Tema.yazi; font.pixelSize: 15; font.weight: Font.DemiBold }
                        Rectangle { visible: s.hesapRenk !== ""; width: 11; height: 11; radius: 6; color: s.hesapRenk; border.width: 2; border.color: s.vurgulu ? Tema.vurgu : listePanel.color; anchors.right: parent.right; anchors.bottom: parent.bottom; anchors.margins: -2 }
                    }
                    Text { id: sk; anchors.left: av.right; anchors.leftMargin: 11; y: 10; anchors.right: st2.left; anchors.rightMargin: 8; text: s.kimden; textFormat: Text.PlainText; elide: Text.ElideRight
                           color: s.yaziRenk; font.family: Tema.yazi; font.pixelSize: Tema.yz(13); font.weight: s.okundu ? Font.Medium : Font.Bold }
                    Row {
                        id: st2
                        anchors.right: parent.right; anchors.rightMargin: 20; anchors.verticalCenter: sk.verticalCenter; spacing: 5; visible: !hizli.visible
                        Simge { visible: s.yanitlandi; kod: 0xF045A; boyut: 13; color: s.solukRenk; anchors.verticalCenter: parent.verticalCenter }
                        Simge { visible: s.ek; kod: 0xF03E2; boyut: 13; color: s.solukRenk; anchors.verticalCenter: parent.verticalCenter }
                        Simge { visible: s.yildiz; kod: Tema.i.yildiz; boyut: 13; color: s.vurgulu ? "white" : Tema.turuncu; anchors.verticalCenter: parent.verticalCenter }
                        Text { text: s.tarih; color: s.solukRenk; font.family: Tema.yazi; font.pixelSize: Tema.yz(11) }
                    }
                    Text { id: skn; anchors.left: sk.left; anchors.right: parent.right; anchors.rightMargin: 20; anchors.top: sk.bottom; anchors.topMargin: 2; text: s.konu; textFormat: Text.PlainText; elide: Text.ElideRight; maximumLineCount: 1
                           color: s.yaziRenk; font.family: Tema.yazi; font.pixelSize: Tema.yz(12); font.weight: s.okundu ? Font.Normal : Font.DemiBold }
                    Text { anchors.left: sk.left; anchors.right: parent.right; anchors.rightMargin: 20; anchors.top: skn.bottom; anchors.topMargin: 2; text: (s.yer ? s.yer + "  " : "") + s.ozet; textFormat: Text.PlainText; elide: Text.ElideRight; maximumLineCount: 1
                           color: s.solukRenk; font.family: Tema.yazi; font.pixelSize: Tema.yz(12) }
                    Item { id: tasici; property var tasinan: s.tasinan; width: 1; height: 1; Drag.active: sm.drag.active; Drag.keys: ["posta-ileti"]; Drag.source: s; Drag.hotSpot: Qt.point(0, 0)
                        parent: sm.drag.active ? icerikKok.parent : s; z: 100
                        Rectangle { visible: sm.drag.active; width: tt.implicitWidth + 24; height: 28; radius: 14; color: Tema.vurgu; x: 10; y: 6
                                    Text { id: tt; anchors.centerIn: parent; text: s.tasinan.length === 1 ? "1 ileti" : s.tasinan.length + " ileti"; color: "white"; font.family: Tema.yazi; font.pixelSize: 12; font.weight: Font.Medium } } }
                    MouseArea {
                        id: sm
                        anchors.fill: parent; hoverEnabled: true; acceptedButtons: Qt.LeftButton | Qt.RightButton
                        drag.target: tasici; drag.threshold: 8
                        onPressed: (m) => { var q = mapToItem(icerikKok.parent, m.x, m.y); tasici.x = q.x; tasici.y = q.y }
                        onReleased: if (drag.active) tasici.Drag.drop()
                        onClicked: (m) => {
                            lv.forceActiveFocus()
                            if (m.button === Qt.RightButton) { if (!s.secili) p.sec(s.index, 0); var q = mapToItem(null, m.x, m.y); p.satirMenusu(s.kimlik, s.okundu, s.yildiz, q.x, q.y) }
                            else p.sec(s.index, m.modifiers)
                        }
                        onDoubleClicked: if (p.klasorTuru === "taslak") p.yanitla("taslak", s.kimlik)
                        Row {
                            id: hizli
                            visible: sm.containsMouse && !sm.drag.active && !s.secili
                            anchors.right: parent.right; anchors.rightMargin: 14; y: 5; spacing: 0
                            SimgeDugme { width: 26; height: 24; kod: Tema.i.yildiz; boyut: 15; ad: "Yıldızla"; onTiklandi: Posta.yildizla([s.kimlik], !s.yildiz) }
                            SimgeDugme { width: 26; height: 24; kod: 0xF003C; boyut: 15; ad: "Arşivle"; onTiklandi: p.tasi([s.kimlik], "arsiv") }
                            SimgeDugme { width: 26; height: 24; kod: Tema.i.cop; boyut: 15; ad: "Sil"; onTiklandi: p.sil([s.kimlik]) }
                        }
                    }
                }
                footer: Column {
                    width: lv.width; topPadding: 10; bottomPadding: 16; spacing: 8; visible: p.arama !== "" && lv.count > 0
                    Dugme { anchors.horizontalCenter: parent.horizontalCenter; yazi: p.aramaSuruyor ? "Aranıyor…" : "Sunucuda da Ara"; etkin: !p.aramaSuruyor; onTiklandi: { p.aramaSuruyor = true; Posta.sunucudaAra(p.arama) } }
                }
                Column {
                    visible: lv.count === 0
                    anchors.centerIn: parent; width: parent.width - 60; spacing: 10
                    readonly property bool yukleniyor: p.arama === "" && p.suzgec === "" && Posta.hesaplar.some(function (h) { return h.durum === "baglaniyor" })
                    Simge { anchors.horizontalCenter: parent.horizontalCenter; kod: p.arama !== "" ? Tema.i.ara : 0xF0687; boyut: 40; color: Tema.metin3 }
                    Text { width: parent.width; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.WordWrap; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: Tema.yz(13)
                           text: parent.yukleniyor ? "İletiler indiriliyor…" : p.arama !== "" ? "Bu bilgisayardaki iletilerde sonuç yok" : p.suzgec !== "" ? "Bu süzgece uyan ileti yok" : p.klasorTuru === "gelen" ? "Gelen kutunuz boş" : "Bu klasör boş" }
                    Dugme { visible: p.arama !== ""; anchors.horizontalCenter: parent.horizontalCenter; yazi: p.aramaSuruyor ? "Aranıyor…" : "Sunucuda Ara"; etkin: !p.aramaSuruyor; onTiklandi: { p.aramaSuruyor = true; Posta.sunucudaAra(p.arama) } }
                }
            }
        }
        Okuma {
            id: okuma
            visible: p.hesapVar && (!p.tekSutun || kimlik !== 0)
            x: p.tekSutun ? 0 : listePanel.width; width: parent.width - x; height: parent.height
            ana: p
        }
        HesapEkle { id: hesapEkle; anchors.fill: parent; ana: p; karsilama: !p.hesapVar }

        // Alt çubuk: sonuç ve "Geri Al"
        Rectangle {
            id: altCubuk
            property string metin
            property string no
            property bool acik: false
            function geriAl() { acik = false; if (no.indexOf("giden:") === 0) p.yazma(Posta.gidenDuzenle(Number(no.slice(6)))); else Posta.geriAl(no) }
            z: 20
            anchors.horizontalCenter: parent.horizontalCenter
            y: parent.height - (acik ? height + 18 : -4); opacity: acik ? 1 : 0; visible: opacity > 0
            Behavior on y { NumberAnimation { duration: Tema.sure(180); easing.type: Easing.OutCubic } }
            Behavior on opacity { NumberAnimation { duration: Tema.sure(140) } }
            width: Math.min(parent.width - 40, ar.width + 32); height: Math.max(40, ar.height + 14); radius: 12
            color: Tema.koyu ? "#F2424246" : "#F22B2B2E"
            Accessible.role: Accessible.AlertMessage; Accessible.name: metin
            Row {
                id: ar
                anchors.centerIn: parent; spacing: 14
                Text { anchors.verticalCenter: parent.verticalCenter; width: Math.min(implicitWidth, icerikKok.width - 160); text: altCubuk.metin; textFormat: Text.PlainText; wrapMode: Text.Wrap; color: "white"; font.family: Tema.yazi; font.pixelSize: Tema.yz(13) }
                Text { visible: altCubuk.no !== ""; anchors.verticalCenter: parent.verticalCenter; text: "Geri Al"; color: "#6DB8FF"; font.family: Tema.yazi; font.pixelSize: Tema.yz(13); font.weight: Font.DemiBold
                       Accessible.role: Accessible.Button; Accessible.name: text; Accessible.onPressAction: altCubuk.geriAl()
                       MouseArea { anchors.fill: parent; anchors.margins: -10; cursorShape: Qt.PointingHandCursor; onClicked: altCubuk.geriAl() } }
            }
            Timer { id: altZaman; onTriggered: altCubuk.acik = false }
        }
    }
    Ayarlar { id: ayarlar; ana: p; hesapEkle: hesapEkle }
    AcilirMenu { id: menu; genislik: 230; parent: C.Overlay.overlay }
    Iletisim { id: iletisim; parent: C.Overlay.overlay }
    property alias menu: menu
    property alias iletisim: iletisim
}
