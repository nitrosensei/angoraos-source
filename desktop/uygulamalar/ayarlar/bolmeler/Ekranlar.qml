import QtQuick
import QtQuick.Window
import org.kde.layershell as LS
import Angora

// Ekranlar (macOS "Ekranlar" bölmesi gibi): ekranları sürükleyerek yerleştirme, ana ekran, yansıtma / genişletme,
// her ekran için çözünürlük, yenileme hızı, ölçek, döndürme; parlaklık ve gece ışığı.
// Bölme açılınca (ve "Ekranları Tanıt" ile) her ekranın sol üstünde numarası ve adı birkaç saniye görünür.
// Ayarlar kscreen-doctor ile uygulanır (KWin kalıcı olarak saklar); yansıtma angora-ekran-ayna ile.
// Çözünürlük, yenileme hızı, ölçek ve döndürme değişince 15 saniye içinde onaylanmazsa eski hâline döner.
Kaydirma {
    id: k
    property var ekranlar: []
    property var gece: Ayar.geceIsigi()
    property string hata: ""
    readonly property var olcekler: [1, 1.25, 1.5, 1.75, 2]
    readonly property var donmeler: [0, 90, 180, 270]
    readonly property var donmeAdlari: ({ 0: "none", 90: "left", 180: "inverted", 270: "right" })
    readonly property bool coklu: ekranlar.length > 1
    readonly property bool aynada: ekranlar.some(function (e) { return e.ayna !== "" })
    readonly property bool aynaVar: Sistem.durum.aynaVar === true

    // Tablet (AngoraOS Mobile): tek dahili ekran; yön ivmeölçerle döner, çözünürlük/ölçek sabit (kscreen yok).
    // Burada Ekran Boyutu (uygulama tarafı yakınlaştırma), Yazı Boyutu, parlaklık ve gece ışığı sunulur.
    readonly property bool mobil: Sistem.durum.mobil === true
    readonly property string boyut: Sistem.ayarlar.ekran_boyutu || "varsayilan"
    property string _acilistakiBoyut: ""
    Component.onCompleted: { _acilistakiBoyut = boyut; if (!mobil) { Sistem.ekranlariOku(); tanitBaslat() } }
    Connections { target: Sistem
        function onEkranListesi(l) { k.ekranlar = l }
        function onIslemBitti(tur, basari, ileti) { if (tur === "ekran") k.hata = basari ? "" : (ileti || "Ekran ayarı uygulanamadı") } }
    // Ekran takılıp çıkarılınca liste yenilenir
    Connections { target: Qt.application; function onScreensChanged() { okuma.restart() } }
    Timer { id: okuma; interval: 800; onTriggered: Sistem.ekranlariOku() }

    // ── Ekran adları: teknik bağlantı adı yerine sade ad ──
    function qtEkran(ad) {
        var l = Qt.application.screens
        for (var i = 0; i < l.length; i++) if (l[i].name === ad) return l[i]
        return null
    }
    function ekranAdi(e) {
        if (!e) return ""
        if (e.dahili) return "Dahili Ekran"
        var q = qtEkran(e.ad)
        var m = q ? ((q.manufacturer || "") + " " + (q.model || "")).trim() : ""
        return m || "Harici Ekran"
    }
    function numara(ad) { for (var i = 0; i < ekranlar.length; i++) if (ekranlar[i].ad === ad) return i + 1; return 0 }
    function hzYazi(h) { return (Math.abs(h - Math.round(h)) < 0.05 ? Math.round(h) : h.toFixed(2).replace(".", ",")) + " Hz" }

    // ── Onaylanmazsa geri alınan değişiklik ──
    property var geriAlinacak: null      // kscreen-doctor ayarları (eski değerler)
    property int kalanSure: 0
    function degistir(yeni, eski) {
        k.hata = ""
        Sistem.ekranlarAyarla(yeni)
        geriAlinacak = eski; kalanSure = 15; geriSayac.restart()
    }
    function kalsin() { geriAlinacak = null; geriSayac.stop() }
    function geriAl() { if (geriAlinacak) Sistem.ekranlarAyarla(geriAlinacak); kalsin() }
    Timer { id: geriSayac; interval: 1000; repeat: true
            onTriggered: { k.kalanSure--; if (k.kalanSure <= 0) k.geriAl() } }

    // ── Ekranları tanıt: her ekranda büyük numara ve ad ──
    property bool tanit: false
    function tanitBaslat() { tanit = true; tanitSure.restart() }
    Timer { id: tanitSure; interval: 5000; onTriggered: k.tanit = false }
    onVisibleChanged: if (!visible) tanit = false
    Instantiator {
        model: k.tanit && k.visible ? Qt.application.screens : []
        delegate: Window {
            id: tw
            readonly property var e: { var l = k.ekranlar; for (var i = 0; i < l.length; i++) if (l[i].ad === modelData.name) return l[i]; return null }
            screen: modelData
            visible: true
            color: "transparent"
            width: 340; height: 150
            title: "Angora Ekran Tanıtma"
            LS.Window.layer: LS.Window.LayerOverlay
            LS.Window.anchors: LS.Window.AnchorTop | LS.Window.AnchorLeft
            LS.Window.exclusionZone: -1
            LS.Window.keyboardInteractivity: LS.Window.KeyboardInteractivityNone
            LS.Window.scope: "angora-ekran-tanit"
            Rectangle {
                x: 24; y: 40; width: Math.max(160, tanitAd.implicitWidth + 40); height: 96; radius: 16
                color: "#D91C1C1E"; border.color: "#33FFFFFF"
                Text { x: 20; y: 8; text: k.numara(modelData.name) || "•"; color: "white"
                       font.family: Tema.yazi; font.pixelSize: 44; font.weight: Font.Bold }
                Text { id: tanitAd; x: 20; y: 62; text: tw.e ? k.ekranAdi(tw.e) : "Ekran"; color: "#E6FFFFFF"
                       font.family: Tema.yazi; font.pixelSize: 15; font.weight: Font.Medium }
            }
        }
    }

    // ── Yerleştirme: bırakılan ekran en yakın kenara yapışır, ekranlar arasında boşluk / çakışma kalmaz ──
    function cakisir(a, b) { return a.x < b.x + b.w && b.x < a.x + a.w && a.y < b.y + b.h && b.y < a.y + a.h }
    function yerlestir(ad, lx, ly) {
        var l = ekranlar.filter(function (e) { return e.etkin && e.ayna === "" })
        var d = null, digerleri = []
        l.forEach(function (e) {
            var r = { ad: e.ad, x: e.x, y: e.y, w: e.genislik, h: e.yukseklik }
            if (e.ad === ad) d = r; else digerleri.push(r)
        })
        if (!d || !digerleri.length) return
        var en = null, enU = 1e12
        function dene(x, y) {
            var a = { x: Math.round(x), y: Math.round(y), w: d.w, h: d.h }
            for (var i = 0; i < digerleri.length; i++) if (cakisir(a, digerleri[i])) return
            var u = (a.x - lx) * (a.x - lx) + (a.y - ly) * (a.y - ly)
            if (u < enU) { enU = u; en = a }
        }
        digerleri.forEach(function (o) {
            function kenar(v, alt, ust, yakin) {        // hizalama: yakınsa kenarlar aynı hizaya gelir
                v = Math.max(alt, Math.min(ust, v))
                for (var i = 0; i < yakin.length; i++) if (Math.abs(v - yakin[i]) < 60) return yakin[i]
                return v
            }
            var yy = kenar(ly, o.y - d.h + 1, o.y + o.h - 1, [o.y, o.y + o.h - d.h])
            var xx = kenar(lx, o.x - d.w + 1, o.x + o.w - 1, [o.x, o.x + o.w - d.w])
            dene(o.x - d.w, yy); dene(o.x + o.w, yy)        // sol / sağ
            dene(xx, o.y - d.h); dene(xx, o.y + o.h)        // üst / alt
        })
        if (!en) return
        d.x = en.x; d.y = en.y
        var hepsi = digerleri.concat([d])
        var mx = Math.min.apply(null, hepsi.map(function (r) { return r.x })), my = Math.min.apply(null, hepsi.map(function (r) { return r.y }))
        Sistem.ekranlarAyarla(hepsi.map(function (r) { return "output." + r.ad + ".position." + (r.x - mx) + "," + (r.y - my) }))
    }
    function anaYap(ad) {
        Sistem.ayarla("ana_ekran", ad)
        Sistem.ekranlarAyarla(["output." + ad + ".primary"])
    }

    Column {
        width: parent.width; spacing: 18

        // Onay çubuğu
        Rectangle {
            visible: k.geriAlinacak !== null
            width: parent.width; height: 56; radius: 12
            color: Tema.koyu ? "#3A2E12" : "#FFF4D6"; border.color: Tema.turuncu
            Text { x: 14; anchors.verticalCenter: parent.verticalCenter; width: parent.width - 240
                   text: "Bu ekran ayarı kalsın mı? " + k.kalanSure + " saniye içinde eski hâline dönecek."
                   color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 13; wrapMode: Text.Wrap }
            Row { anchors.right: parent.right; anchors.rightMargin: 12; anchors.verticalCenter: parent.verticalCenter; spacing: 8
                Dugme { yazi: "Geri Al"; onTiklandi: k.geriAl() }
                Dugme { yazi: "Kalsın"; birincil: true; onTiklandi: k.kalsin() } }
        }
        Text { visible: k.hata !== ""; width: parent.width; text: k.hata; color: Tema.kirmizi; wrapMode: Text.Wrap
               font.family: Tema.yazi; font.pixelSize: 12 }

        // ── Yerleşim (birden çok ekran) ──
        Grup {
            visible: k.coklu
            baslik: "Yerleşim"
            altyazi: k.aynada ? "Ekranlar aynı görüntüyü gösteriyor." : "Ekranları birbirine göre yerleştirmek için sürükleyin. Menü çubuğunun çizildiği ekran ana ekrandır."
            Item {
                id: yer
                visible: !k.aynada
                width: parent.width; height: 230
                readonly property var etkinler: k.ekranlar.filter(function (e) { return e.etkin && e.ayna === "" })
                readonly property var kutu: {
                    var l = etkinler
                    if (!l.length) return { x: 0, y: 0, w: 1, h: 1 }
                    var x0 = 1e9, y0 = 1e9, x1 = -1e9, y1 = -1e9
                    l.forEach(function (e) { x0 = Math.min(x0, e.x); y0 = Math.min(y0, e.y); x1 = Math.max(x1, e.x + e.genislik); y1 = Math.max(y1, e.y + e.yukseklik) })
                    return { x: x0, y: y0, w: Math.max(1, x1 - x0), h: Math.max(1, y1 - y0) }
                }
                readonly property real olcek: Math.min((width - 60) / kutu.w, (height - 40) / kutu.h, 0.12)
                readonly property real ox: (width - kutu.w * olcek) / 2 - kutu.x * olcek
                readonly property real oy: (height - kutu.h * olcek) / 2 - kutu.y * olcek
                Rectangle { anchors.fill: parent; radius: 10; color: Tema.koyu ? "#14FFFFFF" : "#0A000000" }
                Repeater {
                    model: yer.etkinler
                    delegate: Rectangle {
                        id: ek
                        required property var modelData
                        readonly property real hx: yer.ox + modelData.x * yer.olcek
                        readonly property real hy: yer.oy + modelData.y * yer.olcek
                        x: hx; y: hy
                        width: modelData.genislik * yer.olcek; height: modelData.yukseklik * yer.olcek
                        radius: 4; clip: true
                        color: "#000"
                        border.width: surukle.drag.active ? 2 : 1; border.color: surukle.drag.active ? Tema.vurgu : (Tema.koyu ? "#55FFFFFF" : "#40000000")
                        z: surukle.drag.active ? 10 : 1
                        Image { anchors.fill: parent; anchors.margins: 1; fillMode: Image.PreserveAspectCrop; asynchronous: true; sourceSize.width: 320
                                opacity: 0.85
                                source: { var m = Sistem.ayarlar.duvar_ekran || {}, y = m[ek.modelData.ad] || Sistem.ayarlar.duvar; return y ? "file://" + y : "" } }
                        // Ana ekran: üstte menü çubuğu şeridi
                        Rectangle { visible: ek.modelData.birincil; width: parent.width; height: Math.max(4, parent.height * 0.07); color: "#E6FFFFFF" }
                        Column { anchors.centerIn: parent; spacing: 0
                            Text { anchors.horizontalCenter: parent.horizontalCenter; text: k.numara(ek.modelData.ad); color: "white"
                                   font.family: Tema.yazi; font.pixelSize: 22; font.weight: Font.Bold; style: Text.Raised; styleColor: "#80000000" }
                            Text { anchors.horizontalCenter: parent.horizontalCenter; text: k.ekranAdi(ek.modelData); color: "white"; width: ek.width - 8
                                   horizontalAlignment: Text.AlignHCenter; elide: Text.ElideRight
                                   font.family: Tema.yazi; font.pixelSize: 11; style: Text.Raised; styleColor: "#80000000" } }
                        MouseArea {
                            id: surukle
                            anchors.fill: parent
                            cursorShape: drag.active ? Qt.ClosedHandCursor : Qt.OpenHandCursor
                            drag.target: ek
                            onPressed: k.tanitBaslat()
                            onReleased: {
                                if (drag.active || Math.abs(ek.x - ek.hx) + Math.abs(ek.y - ek.hy) > 2)
                                    k.yerlestir(ek.modelData.ad, (ek.x - yer.ox) / yer.olcek, (ek.y - yer.oy) / yer.olcek)
                                ek.x = Qt.binding(function () { return ek.hx }); ek.y = Qt.binding(function () { return ek.hy })
                            }
                        }
                    }
                }
            }
            Satir { baslik: "Ana ekran"; aciklama: "Dock ve dosyalar bu ekranda"
                Secici { width: 220
                         secenekler: k.ekranlar.map(function (e, i) { return { ad: (i + 1) + " · " + k.ekranAdi(e), deger: e.ad } })
                         currentIndex: { var a = Sistem.ayarlar.ana_ekran; for (var i = 0; i < k.ekranlar.length; i++) if (k.ekranlar[i].ad === a) return i
                                         for (var j = 0; j < k.ekranlar.length; j++) if (k.ekranlar[j].birincil) return j; return 0 }
                         onActivated: (i) => k.anaYap(k.ekranlar[i].ad) } }
            Satir { visible: k.aynaVar; baslik: "Kullanım"; aciklama: k.aynada ? "Tüm ekranlar ana ekranın aynısını gösteriyor" : "Her ekran masaüstünün bir parçası"
                Sekmeler { secenekler: ["Genişlet", "Yansıt"]; secili: k.aynada ? 1 : 0
                           onSecildi: (i) => {
                               var ana = k.ekranlar.filter(function (e) { return e.birincil })[0] || k.ekranlar[0]
                               if (i === 1) k.ekranlar.forEach(function (e) { if (e.ad !== ana.ad) Sistem.ekranAyna(ana.ad, e.ad) })
                               else Sistem.ekranAyna("", "")
                           } } }
            Satir { baslik: "Ekranları Tanıt"; aciklama: "Her ekranda numarasını ve adını gösterir"; cizgi: false
                Dugme { yazi: "Tanıt"; simge: Tema.i.ekran; onTiklandi: k.tanitBaslat() } }
        }

        // ── Her ekranın ayarları ──
        Repeater {
            model: k.ekranlar
            Grup {
                id: g
                required property var modelData
                required property int index
                readonly property var e: modelData
                readonly property var coz: e.cozunurlukler.filter(function (c) { return c.ad === e.gecerli })[0] || null
                readonly property bool yansitma: e.ayna !== ""
                baslik: (k.coklu ? (index + 1) + " · " : "") + k.ekranAdi(e) + (e.birincil && k.coklu ? " (ana ekran)" : "")
                altyazi: yansitma ? "Bu ekran " + k.ekranAdi(k.ekranlar.filter(function (x) { return x.ad === e.ayna })[0]) + " ekranını yansıtıyor." : ""
                Satir { visible: k.coklu && !e.birincil; baslik: "Bu ekranı kullan"
                    Anahtar { acik: e.etkin
                              onDegisti: (x) => k.degistir(["output." + g.e.ad + (x ? ".enable" : ".disable")], ["output." + g.e.ad + (x ? ".disable" : ".enable")]) } }
                Satir { visible: e.etkin; baslik: "Çözünürlük"; aciklama: e.tercih && e.tercih === e.gecerli ? "Bu ekran için önerilen" : (e.tercih ? "Önerilen: " + e.tercih.replace("x", " × ") : "")
                    Secici { width: 220
                             secenekler: g.e.cozunurlukler.map(function (c) { return c.ad.replace("x", " × ") + (c.ad === g.e.tercih ? "  (önerilen)" : "") })
                             currentIndex: g.e.cozunurlukler.map(function (c) { return c.ad }).indexOf(g.e.gecerli)
                             onActivated: (i) => {
                                 var c = g.e.cozunurlukler[i]
                                 // Aynı yenileme hızı varsa korunur, yoksa en yükseği
                                 var h = c.hizlar.filter(function (x) { return Math.abs(x.hz - g.e.hz) < 0.6 })[0] || c.hizlar[0]
                                 k.degistir(["output." + g.e.ad + ".mode." + h.id], ["output." + g.e.ad + ".mode." + g.e.gecerliId])
                             } } }
                Satir { visible: e.etkin && !!g.coz && g.coz.hizlar.length > 0; baslik: "Yenileme hızı"
                        aciklama: g.coz && g.coz.hizlar.length > 1 ? "Yüksek hız hareketi daha akıcı gösterir" : ""
                    Secici { width: 220
                             secenekler: g.coz ? g.coz.hizlar.map(function (h) { return k.hzYazi(h.hz) }) : []
                             currentIndex: g.coz ? g.coz.hizlar.map(function (h) { return h.id }).indexOf(g.e.gecerliId) : -1
                             onActivated: (i) => k.degistir(["output." + g.e.ad + ".mode." + g.coz.hizlar[i].id], ["output." + g.e.ad + ".mode." + g.e.gecerliId]) } }
                Satir { visible: e.etkin && !g.yansitma; baslik: "Ölçek"; aciklama: "Metin ve öğelerin boyutu"
                    Sekmeler { secenekler: ["%100", "%125", "%150", "%175", "%200"]
                               secili: { var i = k.olcekler.indexOf(g.e.olcek); return i < 0 ? 0 : i }
                               onSecildi: (i) => k.degistir(["output." + g.e.ad + ".scale." + k.olcekler[i]], ["output." + g.e.ad + ".scale." + g.e.olcek]) } }
                Satir { visible: e.etkin; baslik: "Döndürme"; cizgi: false
                    Secici { width: 220
                             secenekler: ["Normal", "90°", "180°", "270°"]
                             currentIndex: Math.max(0, k.donmeler.indexOf(g.e.dondurme))
                             onActivated: (i) => k.degistir(["output." + g.e.ad + ".rotation." + k.donmeAdlari[k.donmeler[i]]],
                                                            ["output." + g.e.ad + ".rotation." + k.donmeAdlari[g.e.dondurme]]) } }
            }
        }
        // ── Ekran Boyutu (tablet): iPadOS "Ekran Yakınlaştırma" gibi; önizleme kartları ──
        Grup {
            visible: k.mobil
            baslik: "Ekran Boyutu"
            altyazi: k.boyut !== k._acilistakiBoyut
                     ? "Yeni boyut, uygulamalar kapatılıp yeniden açılınca görünür. Ana ekranın da değişmesi için tableti yeniden başlatın."
                     : "Daha fazla alan: ekrana daha çok şey sığar. Daha büyük: yazılar ve düğmeler büyür."
            Row {
                id: boyutlar
                width: parent.width
                spacing: 12
                topPadding: 12; bottomPadding: 8; leftPadding: Math.max(12, (width - kartG * 3 - spacing * 2) / 2)
                readonly property real kartG: Math.min(220, (width - 24 - spacing * 2) / 3)
                Repeater {
                    model: [{ k: "alan", ad: "Daha Fazla Alan", f: 0.875 }, { k: "varsayilan", ad: "Varsayılan", f: 1 },
                            { k: "buyuk", ad: "Daha Büyük", f: 1.125 }]
                    Item {
                        id: kart
                        required property var modelData
                        readonly property bool secili: k.boyut === modelData.k
                        width: boyutlar.kartG; height: onizleme.height + 30
                        // Önizleme: ekranın küçük bir kopyası; simgeler ve yazı satırları seçilen boyuta göre ölçeklenir
                        Rectangle {
                            id: onizleme
                            width: parent.width; height: Math.round(width * 0.625)
                            radius: 10; clip: true
                            color: Tema.koyu ? "#1C1C1E" : "#F2F2F7"
                            border.width: kart.secili ? 2.5 : 1
                            border.color: kart.secili ? Tema.vurgu : Tema.cizgi
                            readonly property real o: width * kart.modelData.f / 960     // 1 mantıksal px → önizleme px
                            Grid {
                                x: 8; y: 8
                                columns: Math.floor((onizleme.width - 16 + 6) / (60 * onizleme.o + 6))
                                spacing: 6
                                Repeater {
                                    model: 18
                                    Rectangle {
                                        width: 60 * onizleme.o; height: width; radius: width * 0.24
                                        color: [Tema.vurgu, Tema.turuncu, "#34C759", "#0A84FF", "#AF52DE", "#FF9F0A"][index % 6]
                                        opacity: 0.85
                                    }
                                }
                            }
                            Rectangle {      // Dock
                                anchors.horizontalCenter: parent.horizontalCenter; anchors.bottom: parent.bottom
                                anchors.bottomMargin: 5
                                width: parent.width * 0.6; height: 64 * onizleme.o; radius: height * 0.3
                                color: Tema.koyu ? "#40FFFFFF" : "#30000000"
                            }
                        }
                        Text {
                            anchors.top: onizleme.bottom; anchors.topMargin: 8
                            width: parent.width; horizontalAlignment: Text.AlignHCenter
                            text: kart.modelData.ad; elide: Text.ElideRight
                            color: kart.secili ? Tema.vurgu : Tema.metin
                            font.family: Tema.yazi; font.pixelSize: 13; font.weight: kart.secili ? Font.DemiBold : Font.Normal
                        }
                        MouseArea {
                            anchors.fill: parent
                            Accessible.role: Accessible.RadioButton
                            Accessible.name: kart.modelData.ad
                            Accessible.checked: kart.secili
                            onClicked: Sistem.ayarla("ekran_boyutu", kart.modelData.k)
                        }
                    }
                }
            }
            Satir { baslik: "Yazı Boyutu"; aciklama: "Ana ekran ve uygulamalardaki yazılar"; cizgi: false
                Sekmeler { secenekler: ["A−", "A", "A+", "A++"]
                           secili: Sistem.ayarlar.yazi_boyutu === undefined ? 1 : Number(Sistem.ayarlar.yazi_boyutu)
                           onSecildi: (i) => Sistem.ayarla("yazi_boyutu", i) } }
        }
        Grup {
            visible: Sistem.durum.parlaklik >= 0
            Satir { baslik: "Parlaklık"; cizgi: false
                    Kaydirici { width: 260; solSimge: Tema.i.parlak; id: ekParlak; onSurukleniyor: (d) => Sistem.parlaklikAyarla(Math.round(d * 100))
                                Binding on deger { when: !ekParlak.basili; value: Sistem.durum.parlaklik / 100 } } }
        }
        Grup {
            baslik: "Gece Işığı"
            altyazi: "Ekran renklerini daha sıcak tonlara kaydırarak akşamları gözü yormaz."
            Satir { simge: Tema.i.ay; simgeRenk: Tema.turuncu; baslik: "Gece Işığı"
                    Anahtar { acik: k.gece.acik; onDegisti: (x) => { Ayar.geceIsigiAyarla(x, k.gece.sicaklik); k.gece = Ayar.geceIsigi() } } }
            Satir { baslik: "Renk sıcaklığı"; cizgi: false
                    Kaydirici { width: 240; deger: (6500 - k.gece.sicaklik) / 3500
                                onBirakildi: (d) => { Ayar.geceIsigiAyarla(k.gece.acik, Math.round(6500 - d * 3500)); k.gece = Ayar.geceIsigi() } } }
        }
        Text { visible: k.ekranlar.length === 0 && !k.mobil; text: "Ekran bilgisi okunuyor…"; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 13 }
    }
}
