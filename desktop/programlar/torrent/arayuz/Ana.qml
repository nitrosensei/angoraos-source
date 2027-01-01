import QtQuick
import QtQuick.Controls.Basic as C
import QtQuick.Dialogs
import QtCore
import Angora
import "bicim.js" as B

// Angora Torrent. Veriler 'T' arka ucundan gelir (angora_torrent/arka.py), saniyede bir tazelenir.
Pencere {
    id: p
    title: sayfa === "genel" ? "Genel Bakış" : sayfa === "gunluk" ? "Günlük" : etiket !== "" ? B.guvenli(etiket) : ({ hepsi: "Bütün Torrentler", iniyor: "İndirilenler", paylasim: "Paylaşılanlar", bitti: "Tamamlananlar", durdu: "Durdurulanlar", hata: "Sorunlular" })[suzgec]
    width: 1180; height: 760
    minimumWidth: 560; minimumHeight: 420
    kenarCubuguVar: true
    visible: !gizliBasla

    property string sayfa: "liste"
    property string suzgec: "hepsi"
    property string etiket: ""
    property var secili: ({})
    property string son: ""
    readonly property var o: T.ozet
    readonly property var kler: Object.keys(secili)
    readonly property bool var_: kler.length > 0
    readonly property var kolonSecenek: [{ k: "ad", ad: "Ad", g: 0, orta: true }, { k: "oran", ad: "İlerleme", g: 120, cubuk: true }, { k: "durumYazi", ad: "Durum", g: 104 }, { k: "ind", ad: "İndirme", g: 92, sag: true }, { k: "yuk", ad: "Yükleme", g: 92, sag: true },
        { k: "boyut", ad: "Boyut", g: 82, sag: true }, { k: "kalan", ad: "Kalan", g: 100, sag: true }, { k: "tohum", ad: "Tohum", g: 74, sag: true }, { k: "es", ad: "Eş", g: 74, sag: true }, { k: "paylasim", ad: "Oran", g: 60, sag: true },
        { k: "verilen", ad: "Verilen", g: 82, sag: true }, { k: "sira", ad: "Sıra", g: 54, sag: true }, { k: "etiket", ad: "Etiket", g: 100 }, { k: "eklenme", ad: "Eklenme", g: 124 }]
    Settings { id: gorunum; category: "torrent"; property string gizli: "verilen,sira,etiket,eklenme"; property real bolme: 0.52 }

    onClosing: function (e) {
        if (T.arkaplandaKal()) { e.accepted = false; T.gizlendi(true); p.visible = false }
        else T.cik()
    }
    function goster() { p.visible = true; if (p.visibility === Window.Minimized) p.showNormal(); T.gizlendi(false); p.raise(); p.requestActivate() }
    function suz(k, e) { sayfa = "liste"; suzgec = k; etiket = e; secimiBirak(); T.suz(k, e) }
    function secimiBirak() { secili = {}; son = ""; T.sec("") }
    function sec(k, sira, dg) {
        var s = {}
        if (dg & Qt.ControlModifier) { s = Object.assign({}, secili); if (s[k]) delete s[k]; else s[k] = true }
        else if ((dg & Qt.ShiftModifier) && son) {
            var l = tablo.liste, m = T.torrentler, a = -1
            for (var i = 0; i < m.sayi; i++) if (satir(i).id === son) a = i
            for (i = Math.min(a, sira); i <= Math.max(a, sira) && a >= 0; i++) s[satir(i).id] = true
        } else s[k] = true
        secili = s
        if (!(dg & Qt.ShiftModifier)) son = k
        T.sec(s[k] ? k : Object.keys(s)[0] || "")
    }
    function satir(i) { return T.torrentler.data(T.torrentler.index(i, 0), 257) || {} }
    function hepsiniSec() { var s = {}; for (var i = 0; i < T.torrentler.sayi; i++) s[satir(i).id] = true; secili = s }
    function oynat(yon) {
        var n = T.torrentler.sayi, i = 0
        for (; i < n; i++) if (satir(i).id === son) break
        i = i >= n ? 0 : Math.max(0, Math.min(n - 1, i + yon))
        if (n) { sec(satir(i).id, i, 0); tablo.liste.positionViewAtIndex(i, ListView.Contain) }
    }
    function silSor() {
        if (!var_) return
        var l = kler, ad = l.length > 1 ? l.length + " torrent" : "“" + B.guvenli(T.detay.ad || "Seçili torrent") + "”"
        iletisim.soru("Torrenti kaldır", ad + " listeden kaldırılacak. Dosyalarını da silerseniz geri alınamaz.", "Listeden Kaldır", function () { T.sil(l, false); p.secimiBirak() },
                      { ekYazi: "Dosyalarıyla Sil", ekFn: function () { T.sil(l, true); p.secimiBirak() } })
    }
    function magnetSor() {
        iletisim.soru("Magnet ekle", "Magnet bağlantısını ya da 40 haneli torrent özetini yapıştırın.", "Ekle", function (m) { T.ac([m]) }, { alan: true, varsayilan: T.panodakiMagnet() })
    }
    function torrentMenu(x, y) {
        var l = kler, d = T.detay, tek = l.length === 1, i = function (n) { return function () { T.islem(l, n) } }, et = (o.etiketler || []).map(function (e) {
            var a = e.ad; return { yazi: B.guvenli(a), tik: tek && d.etiket === a, eylem: function () { T.etiketle(l, a) } } })
        menu.goster(x, y, [{ yazi: "Başlat", eylem: i("baslat") }, { yazi: "Sırayı Beklemeden Başlat", eylem: i("zorla") }, { yazi: "Durdur", eylem: i("durdur") }, { ayrac: true },
            { yazi: "Klasörünü Aç", devre: !tek, eylem: function () { T.klasorunuAc(l[0]) } }, { yazi: "Magnet Bağlantısını Kopyala", eylem: function () { T.magnetKopyala(l) } },
            { yazi: "Torrent Dosyasını Kaydet…", devre: !tek || !d.ustveri, eylem: function () { kaydet.k = l[0]; kaydet.open() } }, { ayrac: true },
            { yazi: "Sırayla İndir", tik: tek && d.sirali, eylem: function () { T.sirali(l, !(tek && d.sirali)) } },
            { yazi: "Sınırlar…", eylem: function () { sinir.ac(l) } },
            { yazi: "Etiket", alt: et.concat(et.length ? [{ ayrac: true }] : [], [{ yazi: "Yeni Etiket…", eylem: function () { iletisim.soru("Etiket", "Torrentleri gruplamak için bir ad", "Tamam", function (m) { T.etiketle(l, m) }, { alan: true }) } }, { yazi: "Etiketi Kaldır", eylem: function () { T.etiketle(l, "") } }]) },
            { yazi: "Sıra", alt: [{ yazi: "En Başa", eylem: i("ust") }, { yazi: "Yukarı", eylem: i("yukari") }, { yazi: "Aşağı", eylem: i("asagi") }, { yazi: "En Sona", eylem: i("alt") }] }, { ayrac: true },
            { yazi: "Dosyaları Taşı…", eylem: function () { tasi.l = l; tasi.open() } }, { yazi: "Dosyaları Yeniden Denetle", eylem: i("denetle") }, { yazi: "İzleyicilere Sor", eylem: i("sor") }, { ayrac: true },
            { yazi: "Kaldır…", eylem: p.silSor }])
    }

    menuler: [
        { baslik: "Dosya", ogeler: [{ yazi: "Torrent Dosyası Ekle…", kisayol: "Ctrl+O", eylem: function () { dosyaSec.open() } }, { yazi: "Magnet Ekle…", kisayol: "Ctrl+M", eylem: p.magnetSor }, { yazi: "Torrent Oluştur…", kisayol: "Ctrl+N", eylem: function () { olustur.open() } },
            { ayrac: true }, { yazi: "Ayarlar…", kisayol: "Ctrl+,", eylem: function () { ayarlar.open() } }, { ayrac: true }, { yazi: "Çık", kisayol: "Ctrl+Q", eylem: function () { T.cik() } }] },
        { baslik: "Torrent", ogeler: [{ yazi: "Başlat", devre: !p.var_, eylem: function () { T.islem(p.kler, "baslat") } }, { yazi: "Durdur", devre: !p.var_, eylem: function () { T.islem(p.kler, "durdur") } }, { yazi: "Kaldır…", kisayol: "Delete", devre: !p.var_, eylem: p.silSor },
            { ayrac: true }, { yazi: "Hepsini Başlat", eylem: function () { T.hepsi("baslat") } }, { yazi: "Hepsini Durdur", eylem: function () { T.hepsi("durdur") } }, { ayrac: true }, { yazi: "Yavaş Kip", tik: T.ayar.yavasKip === true, eylem: function () { T.ayarla("yavasKip", !T.ayar.yavasKip) } }] }]
    Shortcut { sequence: "Ctrl+O"; onActivated: dosyaSec.open() }
    Shortcut { sequence: "Ctrl+M"; onActivated: p.magnetSor() }
    Shortcut { sequence: "Ctrl+N"; onActivated: olustur.open() }
    Shortcut { sequence: "Ctrl+,"; onActivated: ayarlar.open() }
    Shortcut { sequence: "Ctrl+Q"; onActivated: T.cik() }
    Shortcut { sequence: "Ctrl+F"; onActivated: ara.forceActiveFocus() }

    Connections {
        target: T
        function onBilgi(b, m) { p.goster(); iletisim.bilgi(b, B.guvenli(m)) }
        function onGosterIstendi() { p.goster() }
    }

    // ── Araç çubuğu ──
    araclar: [
        SimgeDugme { kod: 0xF040A; boyut: 20; etkin: p.var_; ipucu: "Başlat"; onTiklandi: T.islem(p.kler, "baslat") },
        SimgeDugme { kod: 0xF03E4; boyut: 20; etkin: p.var_; ipucu: "Durdur"; onTiklandi: T.islem(p.kler, "durdur") },
        SimgeDugme { kod: Tema.i.cop; etkin: p.var_; ipucu: "Kaldır"; onTiklandi: p.silSor() },
        Item { width: 4; height: 1 },
        Alan { id: ara; width: p.width > 900 ? 190 : 120; simge: Tema.i.ara; placeholderText: "Ara"; onTextChanged: T.ara(text); Keys.onEscapePressed: { text = ""; tablo.liste.forceActiveFocus() } },
        Dugme { id: ekleD; yazi: p.width > 760 ? "Ekle" : ""; erisimAdi: "Torrent ekle"; implicitWidth: p.width > 760 ? 84 : 40; simge: Tema.i.arti; birincil: true
                onTiklandi: { var q = mapToItem(null, 0, height + 4); menu.goster(q.x, q.y, [{ yazi: "Torrent Dosyası…", eylem: function () { dosyaSec.open() } }, { yazi: "Magnet Bağlantısı…", eylem: p.magnetSor }, { ayrac: true }, { yazi: "Torrent Oluştur…", eylem: function () { olustur.open() } }]) } }
    ]

    // ── Kenar çubuğu ──
    kenarIcerik: Item {
        anchors.fill: parent
        component Oge: Rectangle {
            id: og
            property int kod
            property string yazi
            property string sag: ""
            property bool sec: false
            property color renk: Tema.metin2
            signal tik
            x: 10; width: parent.width - 20; height: Tema.yz(30); radius: 7
            color: sec ? Tema.secim : ofa.containsMouse ? Tema.uzerinde : "transparent"
            activeFocusOnTab: true; Accessible.role: Accessible.Button; Accessible.name: yazi + (sag ? ", " + sag : ""); Accessible.onPressAction: tik(); Keys.onSpacePressed: tik(); Keys.onReturnPressed: tik()
            OdakHalkasi { }
            Simge { id: osi; x: 9; anchors.verticalCenter: parent.verticalCenter; kod: og.kod; boyut: 16; color: og.sec ? "white" : og.renk }
            Yz { x: 33; width: parent.width - x - osa.width - 16; height: parent.height; boy: 13; text: og.yazi; color: og.sec ? "white" : Tema.metin }
            Yz { id: osa; anchors.right: parent.right; anchors.rightMargin: 10; height: parent.height; boy: 11.5; text: og.sag; color: og.sec ? "#E6FFFFFF" : Tema.metin2 }
            MouseArea { id: ofa; anchors.fill: parent; hoverEnabled: true; onClicked: og.tik() }
        }
        component Bas: Yz { x: 19; boy: 11; font.weight: Font.DemiBold; color: Tema.metin2; topPadding: 10; bottomPadding: 3 }
        Flickable {
            anchors.fill: parent; anchors.bottomMargin: hizKart.height + 20; contentHeight: kc.height; clip: true; boundsBehavior: Flickable.StopAtBounds
            Column {
                id: kc
                width: parent.width; spacing: 1
                Repeater {
                    model: [{ k: "hepsi", ad: "Hepsi", s: Tema.i.liste }, { k: "iniyor", ad: "İndiriliyor", s: 0xF0045 }, { k: "paylasim", ad: "Paylaşılıyor", s: 0xF005D }, { k: "bitti", ad: "Tamamlandı", s: Tema.i.tik }, { k: "durdu", ad: "Durduruldu", s: 0xF03E4 }, { k: "hata", ad: "Sorunlu", s: 0xF0026 }]
                    Oge { required property var modelData; readonly property int n: p.o.sayi ? p.o.sayi[modelData.k] : 0; kod: modelData.s; yazi: modelData.ad; sag: n ? String(n) : ""; renk: modelData.k === "hata" && n ? Tema.kirmizi : Tema.metin2
                          sec: p.sayfa === "liste" && p.suzgec === modelData.k && p.etiket === ""; onTik: p.suz(modelData.k, "") }
                }
                Bas { visible: etr.count > 0; text: "Etiketler" }
                Repeater { id: etr; model: p.o.etiketler ? p.o.etiketler.length : 0
                    Oge { required property int index; readonly property var e: p.o.etiketler[index] || { ad: "", sayi: 0 }; kod: 0xF04F9; yazi: e.ad; sag: String(e.sayi); sec: p.sayfa === "liste" && p.etiket !== "" && p.etiket === e.ad; onTik: p.suz("hepsi", e.ad) } }
                Bas { text: "Araçlar" }
                Oge { kod: 0xF0127; yazi: "Genel Bakış"; sec: p.sayfa === "genel"; onTik: p.sayfa = "genel" }
                Oge { kod: Tema.i.belge; yazi: "Günlük"; sec: p.sayfa === "gunluk"; onTik: { p.secimiBirak(); p.sayfa = "gunluk" } }
                Oge { kod: Tema.i.ayar; yazi: "Ayarlar"; onTik: ayarlar.open() }
            }
        }
        Rectangle {
            id: hizKart
            x: 10; width: parent.width - 20; height: hc.height + 20; anchors.bottom: parent.bottom; anchors.bottomMargin: 10; radius: 10
            color: Tema.koyu ? "#12FFFFFF" : "#80FFFFFF"; border.color: Tema.cizgi
            Column {
                id: hc
                x: 12; y: 10; width: parent.width - 24; spacing: 5
                Row { width: parent.width
                    Yz { width: parent.width / 2; color: B.IND; font.weight: Font.DemiBold; text: "↓ " + B.hiz0(p.o.ind || 0) }
                    Yz { width: parent.width / 2; color: B.yuk(Tema); font.weight: Font.DemiBold; horizontalAlignment: Text.AlignRight; text: "↑ " + B.hiz0(p.o.yuk || 0) } }
                Grafik { width: parent.width; height: 38; sade: true; saniye: 90 }
                Row { width: parent.width; spacing: 8
                    Yz { width: parent.width - ya.width - 8; height: ya.height; color: Tema.metin2; boy: 11.5; text: p.o.takvimde ? "Yavaş kip (takvim)" : "Yavaş kip" }
                    Anahtar { id: ya; ad: "Yavaş kip"; acik: T.ayar.yavasKip === true; onDegisti: function (v) { T.ayarla("yavasKip", v); acik = Qt.binding(function () { return T.ayar.yavasKip === true }) } } }
            }
        }
    }

    // ── İçerik ──
    Item {
        id: govde
        anchors.fill: parent
        Rectangle {
            id: uyari
            visible: p.o.arabirimYok === true; width: parent.width; height: visible ? uy.implicitHeight + 16 : 0; color: Qt.alpha(Tema.turuncu, 0.18); z: 2
            Yz { id: uy; x: 14; y: 8; width: parent.width - 28; wrapMode: Text.WordWrap; text: "Seçtiğiniz ağ arabirimi (" + (T.ayar.arabirim || "") + ") şu an yok. Bağlanana kadar hiçbir şey inmez ve paylaşılmaz." }
        }
        Item {
            visible: p.sayfa === "liste"; anchors.fill: parent; anchors.topMargin: uyari.height
            Tablo {
                id: tablo
                width: parent.width; height: p.o.toplam ? Math.round(parent.height * gorunum.bolme) : parent.height
                visible: p.o.toplam > 0
                model: T.torrentler; ad: "Torrentler"; secili: p.secili; siralanir: true; sirala: p.o.sirala || ""; azalan: p.o.azalan === true
                bosYazi: ara.text ? "Aramaya uyan torrent yok" : "Burada torrent yok"
                kolonlar: p.kolonSecenek.filter(function (k) { return gorunum.gizli.split(",").indexOf(k.k) < 0 })
                cubuk: function (v) { return { oran: v.oran, renk: B.renk(Tema, v.durum), yazi: B.yuzde(v.oran) } }
                hucre: function (v, k) {
                    switch (k) {
                    case "ind": case "yuk": return B.hiz(v[k])
                    case "boyut": case "verilen": return v[k] ? B.boyut(v[k]) : "—"
                    case "kalan": return B.sure(v.kalan)
                    case "tohum": return v.tohum + (v.tohumTop >= 0 ? " (" + v.tohumTop + ")" : "")
                    case "es": return v.es + (v.esTop >= 0 ? " (" + v.esTop + ")" : "")
                    case "paylasim": return B.ondalik(v.paylasim, 2)
                    case "sira": return v.sira >= 0 ? String(v.sira + 1) : ""
                    case "eklenme": return B.tarih(v.eklenme)
                    }
                    return v[k]
                }
                renk: function (v, k) { return k === "ad" ? Tema.metin : k === "ind" ? B.IND : k === "yuk" ? B.yuk(Tema) : k === "durumYazi" && v.durum === "hata" ? Tema.kirmizi : Tema.metin2 }
                onBaslikSec: function (k) { T.sirala(k) }
                onBaslikMenu: function (x, y) {
                    var g = gorunum.gizli.split(",").filter(Boolean)
                    menu.goster(x, y, p.kolonSecenek.slice(1).map(function (k) { var v = g.indexOf(k.k) < 0; return { yazi: k.ad, tik: v, eylem: function () { gorunum.gizli = (v ? g.concat([k.k]) : g.filter(function (a) { return a !== k.k })).join(",") } } }))
                }
                onTikla: function (v, i, tus, dg, x, y) {
                    liste.forceActiveFocus()
                    var k = v.id
                    if (tus === Qt.RightButton) { if (!p.secili[k]) p.sec(k, i, 0); p.torrentMenu(x, y) } else p.sec(k, i, dg)
                }
                onCiftTikla: function (v) { T.klasorunuAc(v.id) }
                liste.focus: true
                Keys.onDownPressed: p.oynat(1)
                Keys.onUpPressed: p.oynat(-1)
                Keys.onDeletePressed: p.silSor()
                Keys.onSpacePressed: T.islem(p.kler, T.detay.durum === "durdu" || T.detay.durum === "hata" ? "baslat" : "durdur")
                Keys.onPressed: function (e) { if (e.key === Qt.Key_A && (e.modifiers & Qt.ControlModifier)) { p.hepsiniSec(); e.accepted = true } }
            }
            Rectangle {
                id: bolme
                visible: tablo.visible; y: tablo.height; width: parent.width; height: 1; color: Tema.cizgi
                MouseArea { y: -4; width: parent.width; height: 9; cursorShape: Qt.SizeVerCursor; preventStealing: true
                            onPositionChanged: function (e) { var q = mapToItem(bolme.parent, e.x, e.y); gorunum.bolme = Math.max(0.2, Math.min(0.8, q.y / bolme.parent.height)) } }
            }
            Ayrinti { visible: tablo.visible; y: tablo.height + 1; width: parent.width; height: parent.height - y; menu: menu; iletisim: iletisim }
            Column {
                visible: !tablo.visible; anchors.centerIn: parent; width: Math.min(440, parent.width - 60); spacing: 14
                UygSimge { anchors.horizontalCenter: parent.horizontalCenter; ad: "angora-torrent"; boyut: 84 }
                Yz { width: parent.width; horizontalAlignment: Text.AlignHCenter; boy: 18; font.weight: Font.Bold; text: "Henüz torrent yok" }
                Yz { width: parent.width; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.WordWrap; boy: 13; color: Tema.metin2; text: "Bir .torrent dosyasını buraya sürükleyin ya da magnet bağlantısı ekleyin." }
                Row { anchors.horizontalCenter: parent.horizontalCenter; spacing: 10; Dugme { yazi: "Torrent Dosyası…"; birincil: true; onTiklandi: dosyaSec.open() } Dugme { yazi: "Magnet Ekle…"; onTiklandi: p.magnetSor() } }
            }
        }
        GenelBakis { visible: p.sayfa === "genel"; anchors.fill: parent; anchors.topMargin: uyari.height }
        Gunluk { visible: p.sayfa === "gunluk"; anchors.fill: parent; anchors.topMargin: uyari.height }
        DropArea {
            id: birak
            anchors.fill: parent
            onDropped: function (e) { var l = []; if (e.hasUrls) for (var i = 0; i < e.urls.length; i++) l.push(e.urls[i].toString()); else if (e.hasText) l = e.text.split(/\s+/); e.accept(); T.ac(l) }
            Rectangle { anchors.fill: parent; anchors.margins: 8; radius: 10; visible: birak.containsDrag; color: Qt.alpha(Tema.vurgu, 0.14); border.color: Tema.vurgu; border.width: 2
                        Yz { anchors.centerIn: parent; boy: 16; font.weight: Font.DemiBold; text: "Eklemek için bırakın" } }
        }
    }

    EklePaneli { }
    OlusturPaneli { id: olustur }
    AyarPaneli { id: ayarlar }
    Panel {
        id: sinir
        property var l: []
        baslik: "Sınırlar"; en: 420; boy: 300
        function ac(x) { l = x; var d = T.detay, t = x.length === 1; si.text = t ? String(d.indSinir) : "0"; sy.text = t ? String(d.yukSinir) : "0"; so.text = t && d.oranSinir >= 0 ? String(d.oranSinir).replace(".", ",") : ""; open(); si.forceActiveFocus() }
        Column {
            x: 20; y: 50; width: parent.width - 40; spacing: 10
            component Sr: Item { property string yazi; default property alias ic: yer.data; width: parent.width; height: 32; Yz { height: parent.height; text: parent.yazi } Row { id: yer; anchors.right: parent.right } }
            Sr { yazi: "İndirme (KB/sn, 0 sınırsız)"; Alan { id: si; width: 110; ad: "İndirme sınırı"; validator: IntValidator { bottom: 0; top: 10000000 } } }
            Sr { yazi: "Yükleme (KB/sn, 0 sınırsız)"; Alan { id: sy; width: 110; ad: "Yükleme sınırı"; validator: IntValidator { bottom: 0; top: 10000000 } } }
            Sr { yazi: "Paylaşım oranı (0 sınırsız)"; Alan { id: so; width: 110; ad: "Oran sınırı"; placeholderText: "Genel ayar" } }
        }
        Row { anchors.right: parent.right; anchors.bottom: parent.bottom; anchors.margins: 16; spacing: 8
              Dugme { yazi: "Vazgeç"; onTiklandi: sinir.close() }
              Dugme { yazi: "Uygula"; birincil: true; onTiklandi: { var r = Number(so.text.replace(",", ".")); T.sinirla(sinir.l, Number(si.text) || 0, Number(sy.text) || 0, so.text.trim() === "" || isNaN(r) ? -1 : Math.max(0, r)); sinir.close() } } }
    }
    AcilirMenu { id: menu; genislik: 220; parent: C.Overlay.overlay }
    Iletisim { id: iletisim; parent: C.Overlay.overlay }
    FileDialog { id: dosyaSec; title: "Torrent dosyası seçin"; fileMode: FileDialog.OpenFiles; nameFilters: ["Torrent (*.torrent)"]
                 onAccepted: { var l = []; for (var i = 0; i < selectedFiles.length; i++) l.push(selectedFiles[i].toString()); T.ac(l) } }
    FolderDialog { id: tasi; property var l: []; title: "Dosyaların taşınacağı klasör"; onAccepted: T.tasi(l, selectedFolder.toString()) }
    FileDialog { id: kaydet; property string k: ""; title: "Torrent dosyasını kaydet"; fileMode: FileDialog.SaveFile; defaultSuffix: "torrent"; nameFilters: ["Torrent (*.torrent)"]; onAccepted: T.torrentKaydet(k, selectedFile.toString()) }
}
