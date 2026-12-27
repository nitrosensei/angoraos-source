import QtQuick
import QtQuick.Window
import QtQuick.Controls.Basic as C
import org.kde.layershell as LS
import Angora
import "../uygulamalar/ev" as EvUyg
import "klasor.js" as Klasor

// Açılır katman: menüler, Denetim Merkezi, Wi‑Fi/Ses/Pil panelleri, Bildirim Merkezi, Bugün, widget galerisi,
// Uygulamalar (launchpad), Spotlight.
// Yalnız bir panel açıkken görünür; boş yere tıklamak paneli kapatır. Panelin açıldığı ekranda çizilir
// (kabuk.panelEkrani; ekran değişirken Kabuk katmanı önce kapatır, layer-shell yüzeyi yeni ekranda kurulur).
Window {
    id: w
    screen: kabuk.ekran(kabuk.panelEkrani)
    visible: kabuk.panel !== ""
    color: "transparent"
    title: "Angora Katman"
    LS.Window.layer: LS.Window.LayerOverlay
    LS.Window.anchors: LS.Window.AnchorTop | LS.Window.AnchorBottom | LS.Window.AnchorLeft | LS.Window.AnchorRight
    LS.Window.exclusionZone: -1
    LS.Window.keyboardInteractivity: (kabuk.panel === "launchpad" || kabuk.panel === "spotlight" || kabuk.panel === "galeri" || kabuk.panel === "widget-ayar") ? LS.Window.KeyboardInteractivityExclusive : LS.Window.KeyboardInteractivityOnDemand
    LS.Window.scope: "angora-katman"

    readonly property string p: kabuk.panel
    readonly property int ust: kabuk.ustYukseklik + 4

    // ── Buzlu cam: açık panellerin (Cam) arkası KWin'de bulanıklaşır; Launchpad'de tüm ekran ──
    // Paneller kayarak / büyüyerek açıldığı için bölge kısa aralıklarla yeniden ölçülür (değişmediyse gönderilmez).
    Bulanik { id: kbul; pencere: w; yaricap: 12; etkin: bolgeler.length > 0; onVar_Changed: Tema.bulanik = var_ }
    function _camlar(oge, l, derinlik) {
        for (var i = 0; i < oge.children.length; i++) {
            var c = oge.children[i]
            if (!c.visible || c.opacity <= 0.05 || c.width <= 0) continue
            if (c.koyuZorla !== undefined) {
                var q = c.mapToItem(null, 0, 0)
                l.push(Qt.rect(Math.round(q.x), Math.round(q.y), Math.round(c.width * c.scale), Math.round(c.height * c.scale)))
            }
            if (derinlik < 5) _camlar(c, l, derinlik + 1)
        }
        return l
    }
    property string _sonBolge: ""
    Timer {
        interval: 90; repeat: true; running: w.visible && kbul.var_
        onTriggered: {
            var l = launchpad.visible ? [Qt.rect(0, 0, w.width, w.height)] : w._camlar(w.contentItem, [], 0)
            var s = JSON.stringify(l.map(function (r) { return [r.x, r.y, r.width, r.height] }))
            if (s !== w._sonBolge) { w._sonBolge = s; kbul.bolgeler = l }
        }
        onRunningChanged: if (!running) { w._sonBolge = ""; kbul.bolgeler = [] }
    }
    function sagaHizala(gen) { return Math.max(8, Math.min(kabuk.panelX, w.width - gen - 8)) }

    // Menü çubuğu menüsü açıkken çubuk fareye açık kalır: yandaki başlığa geçince ya da tıklayınca o menü açılır
    readonly property bool cubukMenusu: kabuk.cubukMenusuMu(p)
    function _maskele() { if (cubukMenusu) Sistem.maske(w, 0, kabuk.ustYukseklik, w.width, w.height - kabuk.ustYukseklik); else Sistem.maskeKaldir(w) }
    onCubukMenusuChanged: _maskele()
    onWidthChanged: _maskele()
    onHeightChanged: _maskele()

    onPChanged: {
        if (p === "menu") Qt.callLater(function () { menu.goster(kabuk.menuYeri.x, kabuk.menuYeri.y, kabuk.menuOgeleri, kabuk.menuHiza) })
        else if (menu.opened) menu.close()
        if (p === "launchpad") { lpAra.text = ""; Qt.callLater(lpAra.forceActiveFocus) }
        if (p === "spotlight") { spAra.text = ""; tarayici = Sistem.varsayilanTarayici(); Qt.callLater(spAra.forceActiveFocus) }
        if (p === "wifi" && Sistem.durum.wifiVar) Sistem.wifiTara()
        if (p === "logo") sonKullanilan = Sistem.sonKullanilanlar()
        if (p === "bt") Sistem.btEslesikler()
        if (p === "ses") sesAygit = Sistem.sesAygitlari()
        if (p === "denetim") { Sistem.medyaOku(); Sistem.ekranlariOku() }
        if (p === "zorla") zorlaSecili = ""
    }
    // Panellere görünürken canlı tutulan durum
    property var sesAygit: ({ cikislar: [], girisler: [] })
    property var btAygitlar: []
    property var medya: ({ var: false })
    property var ekranlarListe: []
    property string hakkindaId: ""
    property string zorlaSecili: ""
    property var acikGruplar: []          // Bildirim Merkezi'nde açılmış uygulama yığınları
    Connections { target: Sistem
        function onBtListesi(l) { w.btAygitlar = l }
        function onMedyaDegisti(m) { w.medya = m }
        function onEkranListesi(l) { w.ekranlarListe = l } }
    Timer { interval: 2000; repeat: true; running: w.p === "denetim"; onTriggered: Sistem.medyaOku() }

    MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons; onPressed: kabuk.kapat() }
    Item { anchors.fill: parent; focus: true; Keys.onEscapePressed: kabuk.kapat() }

    // ── Genel bağlam menüsü (masaüstü, Dock, menü çubuğu) ─────
    AcilirMenu { id: menu; onClosed: if (kabuk.panel === "menu") kabuk.kapat() }
    Component.onCompleted: kabuk.yerelMenu = menu

    // ── Menü çubuğu menüleri ──────────────────────────────────
    // Öğe alanları: yazi, eylem, kisayol, devre, tik, baslik (gri bölüm başlığı), uygSimge, alt (yan menü)
    component CubukMenu: Cam {
        id: cm
        property var ogeler: []
        property var yan: null            // açık yan menü: { ogeler, y }
        onVisibleChanged: yan = null
        // İş önce alınır: kapanınca uygulama menüsünün öğeleri (modelData) silinir, sonra okunursa iş hiç yapılmaz
        function calistir(eylem) { kabuk.kapat(); if (eylem) eylem() }
        radius: 9
        x: w.sagaHizala(width); y: w.ust
        width: 270; height: col.height + 10
        MouseArea { anchors.fill: parent }
        Column {
            id: col; x: 5; y: 5; width: parent.width - 10
            Repeater {
                model: cm.ogeler
                delegate: Item {
                    id: cmo
                    required property var modelData
                    width: col.width; height: modelData.ayrac ? 9 : modelData.baslik ? 22 : 26
                    readonly property bool secili: (ma.containsMouse || (cm.yan && cm.yan.kaynak === cmo)) && !modelData.devre && !modelData.baslik
                    Rectangle { visible: !!modelData.ayrac; width: parent.width - 16; x: 8; height: 1; anchors.verticalCenter: parent.verticalCenter; color: Tema.cizgi }
                    Rectangle {
                        visible: !modelData.ayrac; anchors.fill: parent; radius: 5
                        color: cmo.secili ? Tema.vurgu : "transparent"
                        Simge { visible: modelData.tik === true; x: 5; anchors.verticalCenter: parent.verticalCenter; kod: Tema.i.tik; boyut: 12
                                color: cmo.secili ? "white" : Tema.metin }
                        Row { x: modelData.baslik ? 10 : 22; anchors.verticalCenter: parent.verticalCenter; spacing: 7
                            UygSimge { visible: !!modelData.uygSimge; ad: modelData.uygSimge || ""; boyut: 16; anchors.verticalCenter: parent.verticalCenter }
                            Text { text: modelData.yazi || ""; anchors.verticalCenter: parent.verticalCenter
                                   width: Math.min(implicitWidth, col.width - 90); elide: Text.ElideMiddle
                                   color: modelData.baslik ? Tema.metin2 : modelData.devre ? Tema.metin3 : cmo.secili ? "white" : Tema.metin
                                   font.family: Tema.yazi; font.pixelSize: modelData.baslik ? 11 : 13; font.weight: modelData.baslik ? Font.DemiBold : Font.Normal } }
                        Text { anchors.right: parent.right; anchors.rightMargin: 10; anchors.verticalCenter: parent.verticalCenter
                               text: modelData.alt ? Tema.ikon(Tema.i.ileri) : (modelData.kisayol || "")
                               color: cmo.secili ? "white" : Tema.metin3; font.family: modelData.alt ? Tema.mdi : Tema.yazi; font.pixelSize: modelData.alt ? 15 : 12 }
                        MouseArea { id: ma; anchors.fill: parent; hoverEnabled: true; enabled: !modelData.baslik
                                    onContainsMouseChanged: if (containsMouse) cm.yan = modelData.alt ? { ogeler: modelData.alt, y: cmo.y, kaynak: cmo } : null
                                    onClicked: if (!modelData.devre && !modelData.alt) cm.calistir(modelData.eylem) }
                    }
                }
            }
        }
        // Yan menü (ör. Son Kullanılanlar): sağa, ekrana sığmazsa sola açılır
        Cam {
            id: yanm
            visible: cm.yan !== null
            radius: 9
            width: 270; height: ycol.height + 10
            x: cm.x + cm.width + width > w.width ? -width + 4 : cm.width - 4
            y: cm.yan ? cm.yan.y : 0
            MouseArea { anchors.fill: parent }
            Column {
                id: ycol; x: 5; y: 5; width: parent.width - 10
                Repeater {
                    model: cm.yan ? cm.yan.ogeler : []
                    delegate: Item {
                        required property var modelData
                        width: ycol.width; height: modelData.ayrac ? 9 : modelData.baslik ? 22 : 26
                        readonly property bool secili: ym.containsMouse && !modelData.devre && !modelData.baslik
                        Rectangle { visible: !!modelData.ayrac; width: parent.width - 16; x: 8; height: 1; anchors.verticalCenter: parent.verticalCenter; color: Tema.cizgi }
                        Rectangle {
                            visible: !modelData.ayrac; anchors.fill: parent; radius: 5
                            color: parent.secili ? Tema.vurgu : "transparent"
                            Row { x: 10; anchors.verticalCenter: parent.verticalCenter; spacing: 7
                                UygSimge { visible: !!modelData.uygSimge; ad: modelData.uygSimge || ""; boyut: 16; anchors.verticalCenter: parent.verticalCenter }
                                Text { text: modelData.yazi || ""; anchors.verticalCenter: parent.verticalCenter
                                       width: Math.min(implicitWidth, ycol.width - 46); elide: Text.ElideMiddle
                                       color: modelData.baslik || modelData.devre ? Tema.metin2 : parent.parent.parent.secili ? "white" : Tema.metin
                                       font.family: Tema.yazi; font.pixelSize: modelData.baslik ? 11 : 13; font.weight: modelData.baslik ? Font.DemiBold : Font.Normal } }
                            MouseArea { id: ym; anchors.fill: parent; hoverEnabled: true; enabled: !modelData.baslik
                                        onClicked: if (!modelData.devre) cm.calistir(modelData.eylem) }
                        }
                    }
                }
            }
        }
    }

    // Etkin uygulamanın kendi menüleri (Dosya, Düzen, Görünüm…): panel adı "amenu:<sıra>"
    CubukMenu {
        readonly property int sira: w.p.indexOf("amenu:") === 0 ? Number(w.p.slice(6)) : -1
        // Ad "uygMenu": dosyadaki "id: menu" ile çakışmasın (QML'de id, özellikten önce bulunur)
        readonly property var uygMenu: sira >= 0 ? ((Sistem.uygulamaMenuleri || {})[kabuk.etkinId] || [])[sira] : null
        visible: !!uygMenu
        ogeler: !uygMenu ? [] : uygMenu.ogeler.map(function (o, j) {
            if (o.ayrac) return { ayrac: true }
            var id = kabuk.etkinId, yol = uygMenu.belirtec + ":" + sira + "/" + j
            return { yazi: o.yazi, kisayol: o.kisayol, devre: o.devre, tik: o.tik,
                     eylem: function () { kabuk.odakDonunce(function () { Sistem.menuEylem(id, yol) }) } }
        })
    }

    // Son Kullanılanlar (Apple menüsü): Sistem.sonKullanilanlar() menü açılınca okunur
    property var sonKullanilan: ({ uygulamalar: [], belgeler: [] })
    readonly property var sonOgeler: {
        var s = sonKullanilan, l = []
        if (s.uygulamalar.length) l.push({ yazi: "Uygulamalar", baslik: true })
        s.uygulamalar.forEach(function (u) { l.push({ yazi: u.ad, uygSimge: u.simge, eylem: function () { Sistem.baslat(u.id) } }) })
        if (s.belgeler.length) { if (l.length) l.push({ ayrac: true }); l.push({ yazi: "Belgeler", baslik: true }) }
        s.belgeler.forEach(function (b) { l.push({ yazi: b.ad, uygSimge: b.simge, eylem: function () { Dosya.ac(b.yol) } }) })
        if (!l.length) return [{ yazi: "Henüz bir şey yok", devre: true }]
        l.push({ ayrac: true }, { yazi: "Menüyü Temizle", eylem: function () { Sistem.sonKullanilanlariTemizle() } })
        return l
    }

    CubukMenu {
        visible: w.p === "logo"
        ogeler: [
            { yazi: "Bu Bilgisayar Hakkında", eylem: function () { Sistem.ayarlariAc("hakkinda") } },
            { ayrac: true },
            { yazi: "Sistem Ayarları…", eylem: function () { Sistem.ayarlariAc("") } },
            { yazi: "Mağaza…", eylem: function () { Sistem.baslat("angora-magaza") } },
            { ayrac: true },
            { yazi: "Son Kullanılanlar", alt: w.sonOgeler },
            { ayrac: true },
            { yazi: "Çıkmaya Zorla…", kisayol: "Meta+Alt+Esc", eylem: function () { Qt.callLater(function () { kabuk.ac("zorla") }) } },
            { ayrac: true },
            // Tablette (Masaüstü Modu) uyku ve oturum kapatma yok; kilit tablet kabuğundadır
            { yazi: "Uyut", gizli: kabuk.tablette === true, eylem: function () { Sistem.guc("uyku") } },
            { yazi: "Yeniden Başlat…", eylem: function () { w.sor("Bilgisayarı şimdi yeniden başlatmak istiyor musunuz?", "Açık uygulamalar kapatılır.", "Yeniden Başlat", function () { Sistem.guc("yeniden") }) } },
            { yazi: "Sistemi Kapat…", eylem: function () { w.sor("Bilgisayarı şimdi kapatmak istiyor musunuz?", "Açık uygulamalar kapatılır.", "Sistemi Kapat", function () { Sistem.guc("kapat") }) } },
            { ayrac: true },
            { yazi: "Ekranı Kilitle", kisayol: "Ctrl+Meta+Q", eylem: function () { if (kabuk.tablette) kabuk.tabletModunaDon(true); else Sistem.calistir(["angora-kilit"]) } },
            { yazi: Sistem.durum.tamAd + " Oturumunu Kapat…", gizli: kabuk.tablette === true, eylem: function () { w.sor("Oturumu kapatmak istiyor musunuz?", "", "Oturumu Kapat", function () { Sistem.guc("oturum") }) } },
            { yazi: "Tablet Moduna Dön", gizli: kabuk.tablette !== true, eylem: function () { kabuk.tabletModunaDon(false) } }
        ].filter(function (o) { return !o.gizli })
    }
    CubukMenu {
        visible: w.p === "uygulama"
        ogeler: kabuk.etkinPencere ? [
            { yazi: kabuk.etkinAd + " Hakkında", devre: !Sistem.uygulama(kabuk.etkinId).id,
              eylem: function () { var id = kabuk.etkinId; Qt.callLater(function () { w.hakkindaId = id; kabuk.ac("hakkinda") }) } },
            { ayrac: true },
            { yazi: "Yeni Pencere", eylem: function () { Sistem.baslat(kabuk.etkinId) } },
            { ayrac: true },
            { yazi: kabuk.etkinAd + " Uygulamasını Gizle", kisayol: "Meta+H", eylem: function () { Sistem.uygulamaGizle(kabuk.etkinId) } },
            { yazi: "Diğerlerini Gizle", eylem: function () {
                var l = Sistem.pencereler, id = kabuk.etkinId
                for (var i = 0; i < l.length; i++) if (Sistem.pencereUygulamasi(l[i]) !== id) Sistem.pencereIslem(l[i].id, "kucult") } },
            { ayrac: true },
            { yazi: kabuk.etkinAd + " Uygulamasından Çık", kisayol: "Meta+Q", eylem: function () { Sistem.uygulamaKapat(kabuk.etkinId) } }
        ] : [
            { yazi: "Yeni Dosyalar Penceresi", eylem: function () { Sistem.baslat("angora-dosyalar") } },
            { yazi: "Masaüstünü Göster", eylem: function () { var l = Sistem.pencereler; for (var i = 0; i < l.length; i++) Sistem.pencereIslem(l[i].id, "kucult") } }
        ]
    }
    CubukMenu {
        visible: w.p === "pencere"
        ogeler: {
            var p = kabuk.etkinPencere, yok = !p
            var l = [
                { yazi: "Küçült", kisayol: "Meta+M", devre: yok, eylem: function () { Sistem.pencereIslem(p.id, "kucult") } },
                { yazi: "Ekranı Doldur / Eski Boyut", devre: yok, eylem: function () { Sistem.pencereIslem(p.id, "buyut") } },
                { yazi: p && p.tam ? "Tam Ekrandan Çık" : "Tam Ekran Yap", kisayol: "Ctrl+Meta+F", devre: yok, eylem: function () { Sistem.pencereIslem(p.id, "tamekran") } },
                { ayrac: true },
                { yazi: "Ekranın Soluna Yasla", devre: yok, eylem: function () { Sistem.pencereIslem(p.id, "sola") } },
                { yazi: "Ekranın Sağına Yasla", devre: yok, eylem: function () { Sistem.pencereIslem(p.id, "saga") } },
                { ayrac: true },
                { yazi: "Pencereyi Kapat", kisayol: "Meta+W", devre: yok, eylem: function () { Sistem.pencereIslem(p.id, "kapat") } },
                { yazi: "Tüm Pencereleri Küçült", eylem: function () { var a = Sistem.pencereler; for (var i = 0; i < a.length; i++) Sistem.pencereIslem(a[i].id, "kucult") } }
            ]
            // macOS gibi: uygulamanın açık pencereleri, etkin olan işaretli
            if (p) {
                var pen = Sistem.uygulamaPencereleri(kabuk.etkinId)
                if (pen.length) l.push({ ayrac: true })
                pen.forEach(function (x) { l.push({ yazi: x.ad || kabuk.etkinAd, tik: x.id === p.id, eylem: function () { Sistem.pencereEtkinlestir(x.id) } }) })
            }
            return l
        }
    }

    // ── Wi‑Fi paneli ──────────────────────────────────────────
    property var wifiAglar: []
    Connections { target: Sistem; function onWifiListesi(l) { w.wifiAglar = l } }
    Cam {
        visible: w.p === "wifi"
        x: w.sagaHizala(width); y: w.ust
        width: 300; height: wcol.height + 20
        MouseArea { anchors.fill: parent }
        Column {
            id: wcol; x: 12; y: 10; width: parent.width - 24; spacing: 6
            Item { width: parent.width; height: 28
                Text { anchors.verticalCenter: parent.verticalCenter; text: Sistem.durum.wifiVar ? "Wi‑Fi" : "Ağ"; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 14; font.weight: Font.Bold }
                Anahtar { visible: Sistem.durum.wifiVar; anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                          acik: Sistem.durum.wifiAcik; onDegisti: (a) => { Sistem.wifiAyarla(a); if (a) Sistem.wifiTara() } } }
            Rectangle { width: parent.width; height: 1; color: Tema.cizgi }
            Text { visible: Sistem.durum.ethernetVar === true || Sistem.durum.ethernet === true
                   text: "Ethernet: " + (Sistem.durum.ethernet ? "Bağlı" : "Kablo takılı değil"); color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 13 }
            Text { visible: !Sistem.durum.wifiVar && !Sistem.durum.ethernetVar && !Sistem.durum.ethernet; text: Sistem.durum.agBagli ? "Bağlı" : "Ağ bağlantısı yok"; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 13 }
            Text { visible: Sistem.durum.wifiVar && Sistem.durum.wifiAcik; text: "Ağlar"; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 11; font.weight: Font.DemiBold }
            Repeater {
                model: Sistem.durum.wifiVar && Sistem.durum.wifiAcik ? w.wifiAglar.slice(0, 8) : []
                delegate: Rectangle {
                    required property var modelData
                    width: wcol.width; height: 32; radius: 6
                    color: wm.containsMouse ? Tema.uzerinde : "transparent"
                    Rectangle { x: 4; width: 24; height: 24; radius: 12; anchors.verticalCenter: parent.verticalCenter
                                color: modelData.bagli ? Tema.vurgu : (Tema.koyu ? "#48484A" : "#D1D1D6")
                                Simge { anchors.centerIn: parent; boyut: 14; color: modelData.bagli ? "white" : Tema.metin
                                        kod: modelData.guc > 66 ? Tema.i.wifi : modelData.guc > 33 ? Tema.i.wifi2 : Tema.i.wifi1 } }
                    Text { x: 36; anchors.verticalCenter: parent.verticalCenter; text: modelData.ad; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 13
                           width: parent.width - 64; elide: Text.ElideRight }
                    Simge { visible: modelData.kilitli; anchors.right: parent.right; anchors.rightMargin: 6; anchors.verticalCenter: parent.verticalCenter
                            kod: Tema.i.kilit; boyut: 13; color: Tema.metin2 }
                    MouseArea { id: wm; anchors.fill: parent; hoverEnabled: true
                        onClicked: {
                            if (modelData.bagli) return
                            if (modelData.kilitli) { var ad = modelData.ad; w.sor("“" + ad + "” Wi‑Fi ağı için parola gerekiyor", "", "Katıl", function (p) { Sistem.wifiBaglan(ad, p) }, { alan: true, parola: true }) }
                            else Sistem.wifiBaglan(modelData.ad, "")
                        } }
                }
            }
            Rectangle { width: parent.width; height: 1; color: Tema.cizgi }
            Text { text: "Ağ Ayarları…"; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 13
                   MouseArea { anchors.fill: parent; onClicked: { kabuk.kapat(); Sistem.ayarlariAc("wifi") } } }
        }
    }

    // ── Ses paneli ────────────────────────────────────────────
    Cam {
        visible: w.p === "ses"
        x: w.sagaHizala(width); y: w.ust
        width: 280; height: scol.height + 24
        MouseArea { anchors.fill: parent }
        Column {
            id: scol; x: 14; y: 12; width: parent.width - 28; spacing: 10
            Text { text: "Ses"; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 14; font.weight: Font.Bold }
            Kaydirici { width: parent.width; kalin: true; solSimge: Tema.i.ses
                        visible: Sistem.durum.sesVar === true
                        id: pSes; onSurukleniyor: (d) => Sistem.sesAyarla(Math.round(d * 100))
                        Binding on deger { when: !pSes.basili; value: Sistem.durum.sessiz ? 0 : Sistem.durum.ses / 100 } }
            Text { visible: Sistem.durum.sesVar === false; text: "Ses aygıtı bulunamadı"; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 12 }
            // Çıkış aygıtı seçimi (macOS: hoparlör / kulaklık listesi)
            Text { visible: (w.sesAygit.cikislar || []).length > 1; text: "Çıkış"; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 11; font.weight: Font.DemiBold }
            Repeater {
                model: (w.sesAygit.cikislar || []).length > 1 ? w.sesAygit.cikislar : []
                delegate: Rectangle {
                    required property var modelData
                    width: scol.width; height: 30; radius: 6
                    color: sam.containsMouse ? Tema.uzerinde : "transparent"
                    Rectangle { x: 2; width: 24; height: 24; radius: 12; anchors.verticalCenter: parent.verticalCenter
                                color: modelData.varsayilan ? Tema.vurgu : (Tema.koyu ? "#48484A" : "#D1D1D6")
                                Simge { anchors.centerIn: parent; boyut: 13; kod: /kulak|head/i.test(modelData.ad) ? Tema.i.kulaklik : Tema.i.hoparlor
                                        color: modelData.varsayilan ? "white" : Tema.metin } }
                    Text { x: 34; anchors.verticalCenter: parent.verticalCenter; width: parent.width - 40; elide: Text.ElideRight
                           text: modelData.ad; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 13 }
                    MouseArea { id: sam; anchors.fill: parent; hoverEnabled: true
                                onClicked: { Sistem.sesAygitiSec(modelData.id); Qt.callLater(function () { w.sesAygit = Sistem.sesAygitlari() }) } }
                }
            }
            Rectangle { width: parent.width; height: 1; color: Tema.cizgi }
            Text { text: "Ses Ayarları…"; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 13
                   MouseArea { anchors.fill: parent; onClicked: { kabuk.kapat(); Sistem.ayarlariAc("ses") } } }
        }
    }

    // ── Pil paneli: bu bilgisayar + bağlı cihazlar (kulaklık, fare, telefon…) ──
    component CihazPilleri: Column {
        spacing: 8
        Repeater {
            model: [{ ad: "Bu Bilgisayar", tur: "bilgisayar", pil: Sistem.durum.pil, sarj: Sistem.durum.sarj }].filter(function (c) { return c.pil >= 0 }).concat(Sistem.durum.cihazlar || [])
            delegate: Row {
                required property var modelData
                spacing: 10
                Rectangle { width: 30; height: 30; radius: 15; color: Tema.koyu ? "#3A3A3C" : "#E5E5EA"
                    Simge { anchors.centerIn: parent; boyut: 16; color: Tema.metin
                            kod: ({ bilgisayar: Tema.i.ekran, kulaklik: Tema.i.kulaklik, fare: Tema.i.fareKablosuz, klavye: Tema.i.klavyeKablosuz,
                                    telefon: Tema.i.telefon, tablet: Tema.i.tablet, oyun: Tema.i.oyun, hoparlor: Tema.i.hoparlor, saat: Tema.i.saatKol })[modelData.tur] || Tema.i.bt } }
                Column { anchors.verticalCenter: parent.verticalCenter; spacing: 3
                    Text { text: modelData.ad; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 12; width: 160; elide: Text.ElideRight }
                    Rectangle { width: 160; height: 5; radius: 3; color: Tema.koyu ? "#3A3A3C" : "#E5E5EA"
                        Rectangle { width: parent.width * modelData.pil / 100; height: parent.height; radius: 3
                                    color: modelData.pil <= 20 ? Tema.kirmizi : Tema.yesil } } }
                Text { anchors.verticalCenter: parent.verticalCenter; text: "%" + modelData.pil + (modelData.sarj ? " ⚡" : ""); color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 12 }
            }
        }
        Text { visible: (Sistem.durum.cihazlar || []).length === 0 && Sistem.durum.pil < 0; text: "Pil bilgisi veren cihaz yok"; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 12 }
    }
    Cam {
        visible: w.p === "pil"
        x: w.sagaHizala(width); y: w.ust
        width: 290; height: pcol.height + 24
        MouseArea { anchors.fill: parent }
        Column {
            id: pcol; x: 14; y: 12; width: parent.width - 28; spacing: 10
            Text { text: "Pil"; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 14; font.weight: Font.Bold }
            CihazPilleri { }
            Rectangle { width: parent.width; height: 1; color: Tema.cizgi }
            Text { text: "Pil Ayarları…"; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 13
                   MouseArea { anchors.fill: parent; onClicked: { kabuk.kapat(); Sistem.ayarlariAc("pil") } } }
        }
    }

    // ── Denetim Merkezi ───────────────────────────────────────
    component Karo: Rectangle {
        id: k
        property int simge
        property string baslik
        property string durum
        property bool acik: false
        signal tik
        signal ayrinti
        radius: 12
        color: Tema.koyu ? (ka.containsMouse ? "#4DFFFFFF" : "#40FFFFFF") : (ka.containsMouse ? "#CCFFFFFF" : "#B3FFFFFF")
        Rectangle { x: 10; anchors.verticalCenter: parent.verticalCenter; width: 30; height: 30; radius: 15
                    color: k.acik ? Tema.vurgu : (Tema.koyu ? "#4A4A4E" : "#D8D8DC")
                    scale: kt.pressed ? 0.9 : 1
                    Behavior on scale { NumberAnimation { duration: Tema.sure(90) } }
                    Behavior on color { ColorAnimation { duration: Tema.sure(150) } }
                    Simge { anchors.centerIn: parent; kod: k.simge; boyut: 16; color: k.acik ? "white" : Tema.metin }
                    MouseArea { id: kt; anchors.fill: parent; onClicked: k.tik() } }
        Column { x: 48; anchors.verticalCenter: parent.verticalCenter; width: parent.width - 54
            Text { text: k.baslik; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 12; font.weight: Font.DemiBold; width: parent.width; elide: Text.ElideRight }
            Text { visible: k.durum !== ""; text: k.durum; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 11; width: parent.width; elide: Text.ElideRight } }
        MouseArea { id: ka; x: 44; width: parent.width - 44; height: parent.height; hoverEnabled: true; onClicked: k.ayrinti() }
    }

    // ── Küçük ayrıntı panelleri (Denetim Merkezi karolarından ve menü çubuğundan) ──
    component AyrintiPanel: Cam {
        id: ap
        property string ad
        property string baslik
        default property alias ic: apIc.data
        visible: w.p === ad
        x: w.sagaHizala(width); y: w.ust
        width: 300; height: apCol.height + 20
        radius: 12
        MouseArea { anchors.fill: parent }
        Column {
            id: apCol; x: 12; y: 10; width: parent.width - 24; spacing: 6
            Text { text: ap.baslik; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 14; font.weight: Font.Bold; height: 26; verticalAlignment: Text.AlignVCenter }
            Rectangle { width: parent.width; height: 1; color: Tema.cizgi }
            Column { id: apIc; width: parent.width; spacing: 4 }
        }
    }
    component SecimSatiri: Rectangle {
        id: ss
        property string yazi
        property string alt
        property bool secili: false
        property int simge: 0
        signal tik
        width: parent ? parent.width : 0; height: alt ? 38 : 30; radius: 6
        color: ssm.containsMouse ? Tema.uzerinde : "transparent"
        Rectangle { visible: ss.simge !== 0; x: 2; width: 24; height: 24; radius: 12; anchors.verticalCenter: parent.verticalCenter
                    color: ss.secili ? Tema.vurgu : (Tema.koyu ? "#48484A" : "#D1D1D6")
                    Simge { anchors.centerIn: parent; boyut: 13; kod: ss.simge; color: ss.secili ? "white" : Tema.metin } }
        Simge { visible: ss.simge === 0 && ss.secili; x: 4; anchors.verticalCenter: parent.verticalCenter; kod: Tema.i.tik; boyut: 14; color: Tema.vurgu }
        Column { x: ss.simge !== 0 ? 34 : 24; anchors.verticalCenter: parent.verticalCenter; width: parent.width - x - 6
            Text { text: ss.yazi; width: parent.width; elide: Text.ElideRight; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 13 }
            Text { visible: ss.alt !== ""; text: ss.alt; width: parent.width; elide: Text.ElideRight; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 11 } }
        MouseArea { id: ssm; anchors.fill: parent; hoverEnabled: true; onClicked: ss.tik() }
    }
    component AltBaglanti: Text {
        property string bolme
        color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 13; height: 24; verticalAlignment: Text.AlignVCenter
        MouseArea { anchors.fill: parent; onClicked: { kabuk.kapat(); Sistem.ayarlariAc(parent.bolme) } }
    }

    // Bluetooth: eşleşmiş aygıtlar; tıklayınca bağlan / bağlantıyı kes
    AyrintiPanel {
        ad: "bt"; baslik: "Bluetooth"
        Item { width: parent.width; height: 28
            Text { anchors.verticalCenter: parent.verticalCenter; text: Sistem.durum.btAcik ? "Açık" : "Kapalı"; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 12 }
            Anahtar { anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                      acik: Sistem.durum.btAcik === true; onDegisti: (x) => { Sistem.btAyarla(x); if (x) Sistem.btEslesikler() } } }
        Text { visible: Sistem.durum.btAcik && w.btAygitlar.length > 0; text: "Aygıtlar"; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 11; font.weight: Font.DemiBold }
        Text { visible: Sistem.durum.btAcik && w.btAygitlar.length === 0; text: "Eşleşmiş aygıt yok"; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 12 }
        Repeater {
            model: Sistem.durum.btAcik ? w.btAygitlar.slice(0, 8) : []
            delegate: SecimSatiri { required property var modelData
                yazi: modelData.ad; alt: modelData.bagli ? "Bağlı" + (modelData.pil >= 0 ? " · %" + modelData.pil : "") : ""; secili: modelData.bagli; simge: modelData.simge || Tema.i.bt
                onTik: Sistem.btBaglan(modelData.adres, !modelData.bagli) }
        }
        Rectangle { width: parent.width; height: 1; color: Tema.cizgi }
        AltBaglanti { text: "Bluetooth Ayarları…"; bolme: "bluetooth" }
    }

    // Rahatsız Etme (Odak): süreli seçenekler
    AyrintiPanel {
        id: odakP; ad: "odak"; baslik: "Odak"
        function bitis(saat) { var d = new Date(); d.setDate(d.getDate() + (d.getHours() >= saat ? 1 : 0)); d.setHours(saat, 0, 0, 0); return d.getTime() }
        SecimSatiri { yazi: "Rahatsız Etme"; simge: Tema.i.ay; secili: kabuk.a.rahatsiz_etme === true
                      alt: secili && (kabuk.a.rahatsiz_bitis || 0) > 0 ? new Date(kabuk.a.rahatsiz_bitis).toLocaleString(Qt.locale("tr_TR"), "d MMM HH:mm") + "'e kadar" : secili ? "Açık" : ""
                      onTik: kabuk.odakAyarla(!secili, 0) }
        SecimSatiri { yazi: "1 saatliğine"; onTik: { kabuk.odakAyarla(true, Date.now() + 3600000); kabuk.kapat() } }
        SecimSatiri { yazi: "Bu akşama kadar (19:00)"; visible: new Date().getHours() < 19; onTik: { kabuk.odakAyarla(true, odakP.bitis(19)); kabuk.kapat() } }
        SecimSatiri { yazi: "Yarın sabaha kadar (07:00)"; onTik: { kabuk.odakAyarla(true, odakP.bitis(7)); kabuk.kapat() } }
        Rectangle { width: parent.width; height: 1; color: Tema.cizgi }
        AltBaglanti { text: "Bildirim Ayarları…"; bolme: "bildirim" }
    }

    // NitroDrop: kimler gönderebilir
    AyrintiPanel {
        id: nitroP; ad: "nitro"; baslik: "NitroDrop"
        readonly property bool hazir: !!Dosya.drop && Dosya.drop.hazir
        Text { visible: !nitroP.hazir; width: parent.width; wrapMode: Text.WordWrap
               text: "NitroDrop hizmeti çalışmıyor; dosya alınamıyor."; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 12 }
        SecimSatiri { visible: !nitroP.hazir; yazi: "Hizmeti Başlat"; onTik: if (Dosya.drop) Dosya.drop.baslat() }
        SecimSatiri { yazi: "Kapalı"; secili: kabuk.a.nitrodrop === false; onTik: Sistem.ayarla("nitrodrop", false) }
        SecimSatiri { yazi: "Yalnız Eşleşmiş Aygıtlar"; secili: kabuk.a.nitrodrop !== false && kabuk.a.nitrodrop_kim === 0
                      onTik: { Sistem.ayarla("nitrodrop", true); Sistem.ayarla("nitrodrop_kim", 0) } }
        SecimSatiri { yazi: "Herkes (10 dakika)"; secili: kabuk.a.nitrodrop !== false && kabuk.a.nitrodrop_kim === 1
                      onTik: { Sistem.ayarla("nitrodrop", true); Sistem.ayarla("nitrodrop_kim", 1) } }
        SecimSatiri { yazi: "Herkes"; secili: kabuk.a.nitrodrop !== false && (kabuk.a.nitrodrop_kim === undefined || kabuk.a.nitrodrop_kim === 2)
                      onTik: { Sistem.ayarla("nitrodrop", true); Sistem.ayarla("nitrodrop_kim", 2) } }
        Rectangle { width: parent.width; height: 1; color: Tema.cizgi }
        AltBaglanti { text: "NitroDrop Ayarları…"; bolme: "nitrodrop" }
    }

    // Ekran Yansıtma: ikinci ekran ana ekranın aynısını göstersin ya da genişletilsin
    AyrintiPanel {
        id: yansitP; ad: "yansit"; baslik: "Ekran Yansıtma"
        readonly property var ana: w.ekranlarListe.filter(function (e) { return e.birincil })[0] || w.ekranlarListe[0] || null
        SecimSatiri { yazi: "Genişlet (ayrı masaüstü)"; simge: Tema.i.ekran; secili: !w.ekranlarListe.some(function (e) { return !!e.ayna })
                      onTik: Sistem.ekranAyna("", "") }
        Repeater {
            model: w.ekranlarListe.filter(function (e) { return !e.birincil })
            delegate: SecimSatiri { required property var modelData
                readonly property var ana: yansitP.ana
                yazi: (modelData.model || modelData.ad) + " ekranına yansıt"; alt: ana ? (ana.model || ana.ad) + " ekranının aynısı" : ""
                simge: Tema.i.yansit; secili: !!modelData.ayna
                onTik: if (ana) Sistem.ekranAyna(ana.ad, modelData.ad) }
        }
        Rectangle { width: parent.width; height: 1; color: Tema.cizgi }
        AltBaglanti { text: "Ekran Ayarları…"; bolme: "ekran" }
    }

    // Dock'taki İndirilenler yığını (macOS Stacks, ızgara): en yeni 12 öğe, tıklayınca açılır, sürükle-bırak
    property var yiginOgeler: []
    function yiginOku() {
        var l = Dosya.liste(Dosya.ev("İndirilenler"), false, "tarih").filter(function (o) { return !/\.(part|crdownload|tmp)$/.test(o.dosyaAdi) })
        l.sort(function (a, b) { return b.tarih - a.tarih })
        w.yiginOgeler = l.slice(0, 12)
    }
    Cam {
        id: yigin
        visible: w.p === "yigin"
        onVisibleChanged: if (visible) w.yiginOku()
        readonly property int sutun: Math.max(1, Math.min(4, w.yiginOgeler.length))
        width: Math.max(220, sutun * 92 + 20); height: ycol.height + 20
        x: Math.max(8, Math.min(kabuk.panelX - width / 2, w.width - width - 8))
        y: w.height - height - kabuk.dockBoyut - 22
        radius: 14
        MouseArea { anchors.fill: parent }
        Column {
            id: ycol; x: 10; y: 10; width: parent.width - 20; spacing: 8
            Text { text: "İndirilenler"; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 14; font.weight: Font.Bold; x: 4 }
            Text { visible: w.yiginOgeler.length === 0; x: 4; text: "İndirilenler klasörü boş"; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 12 }
            Grid {
                columns: yigin.sutun; spacing: 4
                Repeater {
                    model: w.yiginOgeler
                    delegate: Rectangle {
                        required property var modelData
                        width: 88; height: 92; radius: 8
                        color: yma.containsMouse ? Tema.uzerinde : "transparent"
                        Item { id: ysim; anchors.horizontalCenter: parent.horizontalCenter; y: 6; width: 52; height: 52
                            UygSimge { anchors.centerIn: parent; boyut: 48; visible: !yres.visible; ad: modelData.simge }
                            Image { id: yres; anchors.fill: parent; visible: modelData.resim && status === Image.Ready; source: modelData.resim ? "file://" + modelData.yol : ""
                                    fillMode: Image.PreserveAspectFit; sourceSize.width: 104; asynchronous: true } }
                        Text { anchors.top: ysim.bottom; anchors.topMargin: 4; anchors.horizontalCenter: parent.horizontalCenter; width: parent.width - 8
                               text: modelData.ad; horizontalAlignment: Text.AlignHCenter; elide: Text.ElideMiddle; maximumLineCount: 2; wrapMode: Text.WrapAnywhere
                               color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 11 }
                        MouseArea { id: yma; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                    acceptedButtons: Qt.LeftButton | Qt.RightButton
                                    onClicked: (m) => {
                                        if (m.button === Qt.RightButton) {
                                            var p = mapToItem(null, m.x, m.y), yol = modelData.yol
                                            kabuk.menuGoster(p.x, p.y, [{ yazi: "Aç", eylem: function () { Dosya.ac(yol) } },
                                                                         { yazi: "Klasörde Göster", eylem: function () { Sistem.calistir(["angora-dosyalar", yol.substring(0, yol.lastIndexOf("/"))]) } },
                                                                         { ayrac: true },
                                                                         { yazi: "Çöp Sepetine Taşı", eylem: function () { Dosya.copeTasi([yol]) } }])
                                            return
                                        }
                                        kabuk.kapat(); Dosya.ac(modelData.yol)
                                    } }
                    }
                }
            }
            Rectangle { width: parent.width; height: 1; color: Tema.cizgi }
            Text { x: 4; text: "Dosyalar'da Aç"; color: Tema.vurgu; font.family: Tema.yazi; font.pixelSize: 13; height: 22; verticalAlignment: Text.AlignVCenter
                   MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: { kabuk.kapat(); Sistem.calistir(["angora-dosyalar", Dosya.ev("İndirilenler")]) } } }
        }
    }

    // Çıkmaya Zorla (macOS ⌥⌘Esc): açık uygulamalar; yanıt vermeyen kırmızı
    Cam {
        visible: w.p === "zorla"
        anchors.centerIn: parent
        width: 380; height: zcol.height + 32; radius: 14
        MouseArea { anchors.fill: parent }
        readonly property var liste: {
            var l = [], gor = {}, p = Sistem.pencereler
            for (var i = 0; i < p.length; i++) {
                var id = Sistem.pencereUygulamasi(p[i])
                if (!id || gor[id]) continue
                gor[id] = true
                var u = Sistem.uygulama(id)
                l.push({ id: id, ad: u && u.ad ? u.ad : (p[i].sinif || p[i].ad), simge: u && u.simge ? u.simge : (p[i].sinif || "").toLowerCase(),
                         donuk: Sistem.yanitVermiyor(id) })
            }
            return l
        }
        Column {
            id: zcol; x: 16; y: 16; width: parent.width - 32; spacing: 10
            Text { text: "Uygulamalardan Çıkmaya Zorla"; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 15; font.weight: Font.Bold }
            Text { width: parent.width; wrapMode: Text.WordWrap; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 12
                   text: "Bir uygulama yanıt vermiyorsa adını seçip “Zorla Çık”a tıklayın. Kaydedilmemiş değişiklikler kaybolur." }
            Rectangle {
                width: parent.width; height: Math.min(260, Math.max(1, parent.parent.liste.length) * 34 + 8); radius: 8
                color: Tema.koyu ? "#26FFFFFF" : "#0D000000"; clip: true
                Text { visible: parent.parent.parent.liste.length === 0; anchors.centerIn: parent; text: "Açık uygulama yok"; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 12 }
                ListView {
                    anchors.fill: parent; anchors.margins: 4
                    model: parent.parent.parent.liste
                    boundsBehavior: Flickable.StopAtBounds
                    delegate: Rectangle {
                        required property var modelData
                        width: ListView.view.width; height: 34; radius: 6
                        color: w.zorlaSecili === modelData.id ? Tema.vurgu : "transparent"
                        UygSimge { x: 8; anchors.verticalCenter: parent.verticalCenter; boyut: 22; ad: modelData.simge + "|application-x-executable" }
                        Text { x: 38; anchors.verticalCenter: parent.verticalCenter; width: parent.width - 46; elide: Text.ElideRight
                               text: modelData.ad + (modelData.donuk ? " (Yanıt Vermiyor)" : "")
                               color: w.zorlaSecili === modelData.id ? "white" : modelData.donuk ? Tema.kirmizi : Tema.metin
                               font.family: Tema.yazi; font.pixelSize: 13 }
                        MouseArea { anchors.fill: parent; onClicked: w.zorlaSecili = modelData.id }
                    }
                }
            }
            Row {
                anchors.right: parent.right; spacing: 8
                Dugme { yazi: "Vazgeç"; onTiklandi: kabuk.kapat() }
                Dugme { yazi: "Zorla Çık"; birincil: true; etkin: w.zorlaSecili !== ""
                        onTiklandi: { var id = w.zorlaSecili; if (!id) return
                                      var u = Sistem.uygulama(id)
                                      w.sor("“" + (u && u.ad ? u.ad : id) + "” uygulamasından çıkmaya zorlamak istiyor musunuz?",
                                            "Kaydedilmemiş değişiklikler kaybolur.", "Zorla Çık", function () { Sistem.zorlaCik(id) }) } }
            }
        }
    }

    // "X Hakkında": uygulama simgesi, adı, sürümü ve açıklaması (paket bilgisinden)
    Cam {
        visible: w.p === "hakkinda"
        readonly property var b: visible && w.hakkindaId ? Sistem.uygulamaBilgisi(w.hakkindaId) : ({})
        anchors.centerIn: parent
        width: 300; height: hcol.height + 40; radius: 14
        MouseArea { anchors.fill: parent }
        Column {
            id: hcol; x: 20; y: 24; width: parent.width - 40; spacing: 8
            UygSimge { anchors.horizontalCenter: parent.horizontalCenter; boyut: 72; plaka: true; ad: parent.parent.b.simge || "" }
            Text { width: parent.width; horizontalAlignment: Text.AlignHCenter; text: parent.parent.b.ad || ""; wrapMode: Text.WordWrap
                   color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 16; font.weight: Font.Bold }
            Text { visible: !!parent.parent.b.surum; width: parent.width; horizontalAlignment: Text.AlignHCenter
                   text: "Sürüm " + (parent.parent.b.surum || ""); color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 12 }
            Text { visible: !!parent.parent.b.aciklama; width: parent.width; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.WordWrap
                   text: parent.parent.b.aciklama || ""; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 12 }
            Text { visible: !!parent.parent.b.kaynak; width: parent.width; horizontalAlignment: Text.AlignHCenter
                   text: (parent.parent.b.kaynak || "") + (parent.parent.b.paket ? " · " + parent.parent.b.paket : ""); color: Tema.metin3
                   font.family: Tema.yazi; font.pixelSize: 11; elide: Text.ElideMiddle }
            Item { width: 1; height: 4 }
            Dugme { anchors.horizontalCenter: parent.horizontalCenter; yazi: "Tamam"; birincil: true; onTiklandi: kabuk.kapat() }
        }
    }
    Cam {
        id: denetim
        property bool gucAcik: false
        visible: w.p === "denetim"
        onVisibleChanged: if (!visible) gucAcik = false; else kabuk.panelAlt = Qt.binding(function () { return denetim.visible ? denetim.y + denetim.height : 0 })
        x: w.width - width - 8; y: w.ust
        width: 320; height: dcol.height + 24
        radius: 16
        MouseArea { anchors.fill: parent }
        Column {
            id: dcol; x: 12; y: 12; width: parent.width - 24; spacing: 10
            // Karolar: simgeye tık aç/kapat, yazıya tık ayrıntı paneli (macOS Denetim Merkezi)
            Flow {
                width: parent.width; spacing: 10
                // Ağ karoları donanıma göre: Wi‑Fi yalnız kablosuz kart varsa, Ethernet yalnız kablolu kart varsa
                Karo { visible: Sistem.durum.wifiVar === true; width: 143; height: 52; simge: Tema.i.wifi; baslik: "Wi‑Fi"
                       acik: Sistem.durum.wifiAcik
                       durum: Sistem.durum.wifiAcik ? (Sistem.durum.wifiAg || "Bağlı değil") : "Kapalı"
                       onTik: Sistem.wifiAyarla(!Sistem.durum.wifiAcik)
                       onAyrinti: kabuk.ac("wifi", w.width - 310) }
                Karo { visible: Sistem.durum.ethernetVar === true; width: 143; height: 52; simge: Tema.i.ethernet; baslik: "Ethernet"
                       acik: Sistem.durum.ethernet
                       durum: Sistem.durum.ethernet ? "Bağlı" : "Kablo takılı değil"
                       onTik: { kabuk.kapat(); Sistem.ayarlariAc("ag") }
                       onAyrinti: { kabuk.kapat(); Sistem.ayarlariAc("ag") } }
                Karo { width: 143; height: 52; simge: Tema.i.ay; baslik: "Rahatsız Etme"; acik: kabuk.a.rahatsiz_etme === true
                       durum: !acik ? "Kapalı" : (kabuk.a.rahatsiz_bitis || 0) > 0
                              ? new Date(kabuk.a.rahatsiz_bitis).toLocaleTimeString(Qt.locale("tr_TR"), "HH:mm") + "'e kadar" : "Açık"
                       onTik: kabuk.odakAyarla(!acik, 0); onAyrinti: kabuk.ac("odak", w.width - 310) }
                Karo { visible: Sistem.durum.btVar === true; width: 143; height: 52; simge: Tema.i.bt; baslik: "Bluetooth"; acik: Sistem.durum.btAcik
                       durum: Sistem.durum.btAcik ? "Açık" : "Kapalı"
                       onTik: Sistem.btAyarla(!Sistem.durum.btAcik)
                       onAyrinti: kabuk.ac("bt", w.width - 310) }
                Karo { width: 143; height: 52; simge: Tema.koyu ? Tema.i.ay : Tema.i.gunes; baslik: "Karanlık Mod"; acik: Tema.koyu
                       durum: Tema.koyu ? "Açık" : "Kapalı"
                       onTik: Sistem.ayarla("koyu", !Tema.koyu); onAyrinti: Sistem.ayarla("koyu", !Tema.koyu) }
                // NitroDrop yakındaki aygıtlara ağ (Wi‑Fi ya da kablolu) üzerinden ulaşır; ağ donanımı yoksa karo yok
                Karo { width: 143; height: 52; simge: Tema.i.paylas; baslik: "NitroDrop"
                       visible: Sistem.durum.wifiVar === true || Sistem.durum.ethernetVar === true || Sistem.durum.agBagli === true
                       readonly property bool hazir: !!Dosya.drop && Dosya.drop.hazir
                       acik: kabuk.a.nitrodrop !== false && hazir
                       durum: !hazir ? "Çalışmıyor" : kabuk.a.nitrodrop === false ? "Kapalı"
                              : kabuk.a.nitrodrop_kim === 0 ? "Yalnız eşleşmiş" : kabuk.a.nitrodrop_kim === 1 ? "Herkes (10 dk)" : "Herkes"
                       onTik: { if (!hazir && Dosya.drop) Dosya.drop.baslat(); else Sistem.ayarla("nitrodrop", kabuk.a.nitrodrop === false) }
                       onAyrinti: kabuk.ac("nitro", w.width - 310) }
                Karo { width: 143; height: 52; simge: Tema.i.yansit; baslik: "Ekran Yansıtma"
                       visible: w.ekranlarListe.length > 1 && Sistem.durum.aynaVar === true
                       acik: w.ekranlarListe.some(function (e) { return !!e.ayna })
                       durum: acik ? "Yansıtılıyor" : "Genişletilmiş"
                       onTik: kabuk.ac("yansit", w.width - 310); onAyrinti: kabuk.ac("yansit", w.width - 310) }
                Karo { width: 143; height: 52; simge: Tema.i.mikrofon; baslik: "Dikte"; acik: Sistem.durum.dikteAcik === true
                       visible: Sistem.durum.dikteVar === true && Sistem.durum.mikrofonVar === true
                       durum: acik ? "Dinliyor…" : "Meta+D"
                       onTik: Sistem.dikte()
                       onAyrinti: { kabuk.kapat(); Sistem.ayarlariAc("klavye") } }
            }
            EvUyg.EvKarosu { width: parent.width; onAcIstendi: { kabuk.kapat(); Sistem.calistir(["angora-ev"]) } }
            Rectangle {
                visible: Sistem.durum.parlaklik >= 0
                width: parent.width; height: 70; radius: 12; color: Tema.koyu ? "#40FFFFFF" : "#B3FFFFFF"
                Text { x: 12; y: 10; text: "Ekran"; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 12; font.weight: Font.DemiBold }
                Kaydirici { x: 12; y: 32; width: parent.width - 24; kalin: true; solSimge: Tema.i.parlak
                            id: kParlak; onSurukleniyor: (d) => Sistem.parlaklikAyarla(Math.round(d * 100))
                            Binding on deger { when: !kParlak.basili; value: Sistem.durum.parlaklik / 100 } }
            }
            // Ses: yalnız bir çıkış aygıtı (hoparlör, kulaklık, HDMI ses) varken
            Rectangle {
                visible: Sistem.durum.sesVar !== false
                width: parent.width; height: 70; radius: 12; color: Tema.koyu ? "#40FFFFFF" : "#B3FFFFFF"
                Text { x: 12; y: 10; text: "Ses"; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 12; font.weight: Font.DemiBold }
                Kaydirici { x: 12; y: 32; width: parent.width - 54; kalin: true; solSimge: Tema.i.ses
                            visible: Sistem.durum.sesVar === true
                            id: kSes; onSurukleniyor: (d) => Sistem.sesAyarla(Math.round(d * 100))
                            Binding on deger { when: !kSes.basili; value: Sistem.durum.sessiz ? 0 : Sistem.durum.ses / 100 } }
                // Çıkış aygıtı ve ses ayrıntıları
                Rectangle { visible: Sistem.durum.sesVar === true; anchors.right: parent.right; anchors.rightMargin: 10; y: 32
                            width: 26; height: 26; radius: 13; color: sok.containsMouse ? Tema.uzerinde : "transparent"
                    Simge { anchors.centerIn: parent; kod: Tema.i.ileri; boyut: 18; color: Tema.metin2 }
                    MouseArea { id: sok; anchors.fill: parent; hoverEnabled: true; onClicked: kabuk.ac("ses", w.width - 290) } }
            }
            // Klavye arka ışığı (yalnız ışıklı klavyede)
            Rectangle {
                visible: (Sistem.durum.klavyeIsigi === undefined ? -1 : Sistem.durum.klavyeIsigi) >= 0
                width: parent.width; height: 70; radius: 12; color: Tema.koyu ? "#40FFFFFF" : "#B3FFFFFF"
                Text { x: 12; y: 10; text: "Klavye Işığı"; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 12; font.weight: Font.DemiBold }
                Kaydirici { x: 12; y: 32; width: parent.width - 24; kalin: true; solSimge: Tema.i.klavye
                            id: kKlavye; onSurukleniyor: (d) => Sistem.klavyeIsigiAyarla(Math.round(d * 100))
                            Binding on deger { when: !kKlavye.basili; value: Math.max(0, Sistem.durum.klavyeIsigi || 0) / 100 } }
            }
            // Şimdi Çalıyor (MPRIS / playerctl): yalnız bir oynatıcı varsa
            Rectangle {
                visible: w.medya.var === true && !!(w.medya.baslik || w.medya.sanatci)
                width: parent.width; height: 64; radius: 12; color: Tema.koyu ? "#40FFFFFF" : "#B3FFFFFF"
                Rectangle { id: mkap; x: 10; anchors.verticalCenter: parent.verticalCenter; width: 44; height: 44; radius: 8; clip: true
                            color: Tema.koyu ? "#3A3A3C" : "#E5E5EA"
                    Simge { anchors.centerIn: parent; visible: mkapR.status !== Image.Ready; kod: Tema.i.muzik; boyut: 20; color: Tema.metin3 }
                    Image { id: mkapR; anchors.fill: parent; source: w.medya.kapak || ""; fillMode: Image.PreserveAspectCrop
                            sourceSize.width: 96; asynchronous: true } }
                Column { x: 62; anchors.verticalCenter: parent.verticalCenter; width: parent.width - 62 - 108
                    Text { text: w.medya.baslik || ""; width: parent.width; elide: Text.ElideRight
                           color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 13; font.weight: Font.DemiBold }
                    Text { text: w.medya.sanatci || ""; visible: text !== ""; width: parent.width; elide: Text.ElideRight
                           color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 12 } }
                Row { anchors.right: parent.right; anchors.rightMargin: 8; anchors.verticalCenter: parent.verticalCenter
                    Repeater {
                        model: [[0xF04AE, "previous"], [w.medya.oynuyor ? 0xF03E4 : 0xF040A, "play-pause"], [0xF04AD, "next"]]
                        delegate: Rectangle { required property var modelData
                            width: 32; height: 32; radius: 16; color: mma.pressed ? Tema.cizgi : mma.containsMouse ? Tema.uzerinde : "transparent"
                            Simge { anchors.centerIn: parent; kod: modelData[0]; boyut: modelData[1] === "play-pause" ? 24 : 20; color: Tema.metin }
                            MouseArea { id: mma; anchors.fill: parent; hoverEnabled: true; onClicked: Sistem.medyaKomut(w.medya.oyuncu || "", modelData[1]) } }
                    }
                }
            }
            Rectangle {
                width: parent.width; height: 52; radius: 12; color: Tema.koyu ? "#40FFFFFF" : "#B3FFFFFF"
                Row { x: 12; anchors.verticalCenter: parent.verticalCenter; spacing: 10
                    Repeater {
                        model: [[Tema.i.ekranGoruntusu, "Ekran Görüntüsü", function () { if (kabuk.tablette) Mobil.ekranResmiAl(400); else Sistem.ekranGoruntusu() }],
                                [Tema.i.kilit, "Kilitle", function () { if (kabuk.tablette) kabuk.tabletModunaDon(true); else Sistem.calistir(["angora-kilit"]) }],
                                [Tema.i.ayar, "Ayarlar", function () { Sistem.ayarlariAc("") }],
                                [Tema.i.guc, "Güç", null]]
                        delegate: Rectangle { required property var modelData
                            width: 62; height: 34; radius: 8
                            color: km.containsMouse || (modelData[2] === null && denetim.gucAcik) ? Tema.uzerinde : "transparent"
                            Accessible.role: Accessible.Button; Accessible.name: modelData[1]
                            Simge { anchors.centerIn: parent; kod: modelData[0]; boyut: 19 }
                            // Güç: logo menüsüne atlamak yerine seçenekler burada açılır (0.9 geri bildirimi)
                            MouseArea { id: km; anchors.fill: parent; hoverEnabled: true
                                        onClicked: { if (modelData[2] === null) denetim.gucAcik = !denetim.gucAcik
                                                     else { kabuk.kapat(); modelData[2]() } } } }
                    }
                }
            }
            // Güç seçenekleri: uyut, yeniden başlat, kapat, oturumu kapat. Yeniden başlatma ve kapatma onay ister.
            Rectangle {
                visible: denetim.gucAcik
                width: parent.width; height: gucCol.height + 12; radius: 12; color: Tema.koyu ? "#40FFFFFF" : "#B3FFFFFF"
                Column {
                    id: gucCol; x: 6; y: 6; width: parent.width - 12
                    Repeater {
                        model: [[Tema.i.uyku, "Uyut", kabuk.tablette !== true, function () { kabuk.kapat(); Sistem.guc("uyku") }],
                                [Tema.i.yenidenBaslat, "Yeniden Başlat…", true, function () { w.sor("Bilgisayarı şimdi yeniden başlatmak istiyor musunuz?", "Açık uygulamalar kapatılır.", "Yeniden Başlat", function () { Sistem.guc("yeniden") }) }],
                                [Tema.i.guc, "Sistemi Kapat…", true, function () { w.sor("Bilgisayarı şimdi kapatmak istiyor musunuz?", "Açık uygulamalar kapatılır.", "Sistemi Kapat", function () { Sistem.guc("kapat") }) }],
                                [Tema.i.kapat, "Oturumu Kapat…", kabuk.tablette !== true, function () { w.sor("Oturumu kapatmak istiyor musunuz?", "", "Oturumu Kapat", function () { Sistem.guc("oturum") }) }]]
                        delegate: Rectangle { required property var modelData
                            visible: modelData[2]
                            width: gucCol.width; height: visible ? 34 : 0; radius: 8; color: gm.containsMouse ? Tema.uzerinde : "transparent"
                            Accessible.role: Accessible.Button; Accessible.name: modelData[1]
                            Simge { x: 10; anchors.verticalCenter: parent.verticalCenter; kod: modelData[0]; boyut: 17 }
                            Text { x: 38; anchors.verticalCenter: parent.verticalCenter; text: modelData[1]
                                   color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 13 }
                            MouseArea { id: gm; anchors.fill: parent; hoverEnabled: true; onClicked: modelData[3]() } }
                    }
                }
            }
        }
    }

    // ── Bildirim Merkezi (macOS): sağda yüzen bildirim kartları ve altında widget'lar ──
    Flickable {
        id: merkez
        visible: w.p === "merkez"
        x: w.width - width - 12 + kayma; y: w.ust + 4
        width: 338; height: w.height - y - 8
        contentHeight: mcol.height + 20
        boundsBehavior: Flickable.StopAtBounds
        clip: true
        property real kayma: 0
        onVisibleChanged: if (visible) { contentY = 0; kayma = 40; kayma = 0 } else w.acikGruplar = []
        Behavior on kayma { NumberAnimation { duration: Tema.sure(280); easing.type: Easing.OutCubic } }
        opacity: 1 - kayma / 60
        MouseArea { width: merkez.width; height: Math.max(merkez.height, merkez.contentHeight); onPressed: (m) => { if (m.y > mcol.height + 10) kabuk.kapat() } }
        Column {
            id: mcol
            width: parent.width; spacing: 12
            Item {
                visible: kabuk.gecmis.length > 0
                width: parent.width; height: 24
                Text { x: 4; anchors.verticalCenter: parent.verticalCenter; text: "Bildirimler"; color: "white"; style: Text.Raised; styleColor: "#66000000"
                       font.family: Tema.yazi; font.pixelSize: 15; font.weight: Font.Bold }
                Rectangle {
                    anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                    width: ty.implicitWidth + 20; height: 24; radius: 12; color: Tema.koyu ? "#E6303033" : "#EBF5F5F7"
                    Text { id: ty; anchors.centerIn: parent; text: "Temizle"; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 12; font.weight: Font.Medium }
                    MouseArea { anchors.fill: parent; onClicked: kabuk.gecmis = [] }
                }
            }
            // Uygulamaya göre yığınlar (macOS): en yeni bildirim üstte, arkada yığın gölgesi; tıklayınca yığın açılır
            Repeater {
                model: {
                    var gruplar = [], ix = {}
                    kabuk.gecmis.forEach(function (b) {
                        var k = b.uygulama || b.baslik
                        if (ix[k] === undefined) { ix[k] = gruplar.length; gruplar.push({ ad: b.uygulama || "", anahtar: k, ogeler: [] }) }
                        gruplar[ix[k]].ogeler.push(b)
                    })
                    return gruplar.slice(0, 8)
                }
                delegate: Column {
                    id: grup
                    required property var modelData
                    readonly property bool acikGrup: w.acikGruplar.indexOf(modelData.anahtar) >= 0
                    readonly property var gorunen: acikGrup ? modelData.ogeler.slice(0, 12) : modelData.ogeler.slice(0, 1)
                    width: mcol.width; spacing: 6
                    // Açık yığının başlığı: uygulama adı, "Daha az göster", grubu temizle
                    Item {
                        visible: grup.acikGrup && grup.modelData.ogeler.length > 1
                        width: parent.width; height: 26
                        Text { x: 4; anchors.verticalCenter: parent.verticalCenter; text: grup.modelData.ad || "Bildirimler"; color: "white"
                               style: Text.Raised; styleColor: "#66000000"; font.family: Tema.yazi; font.pixelSize: 14; font.weight: Font.Bold }
                        Row { anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; spacing: 6
                            Rectangle { width: dg.implicitWidth + 18; height: 24; radius: 12; color: Tema.koyu ? "#E6303033" : "#EBF5F5F7"
                                Text { id: dg; anchors.centerIn: parent; text: "Daha Az Göster"; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 11; font.weight: Font.Medium }
                                MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                            onClicked: w.acikGruplar = w.acikGruplar.filter(function (x) { return x !== grup.modelData.anahtar }) } }
                            Rectangle { width: 24; height: 24; radius: 12; color: Tema.koyu ? "#E6303033" : "#EBF5F5F7"
                                Text { anchors.centerIn: parent; text: "×"; color: Tema.metin; font.pixelSize: 15; font.family: Tema.yazi }
                                MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: kabuk.gecmisGrupSil(grup.modelData.anahtar) } } }
                    }
                    Repeater {
                        model: grup.gorunen
                        delegate: Item {
                            id: kart
                            required property var modelData
                            required property int index
                            readonly property bool yigin: !grup.acikGrup && grup.modelData.ogeler.length > 1
                            width: grup.width; height: 64 + (yigin ? 8 : 0)
                            property real surukle: 0
                            Behavior on surukle { enabled: !km2.pressed; NumberAnimation { duration: Tema.sure(200); easing.type: Easing.OutCubic } }
                            // Yığın gölgeleri (arkadaki bildirimler)
                            Cam { visible: kart.yigin; x: 16; y: 8; width: parent.width - 32; height: 64; radius: 16; opacity: 0.6 }
                            Cam {
                                id: kk
                                x: kart.surukle; width: parent.width; height: 64; radius: 18
                                opacity: 1 - Math.min(0.8, kart.surukle / 260)
                                UygSimge { x: 12; anchors.verticalCenter: parent.verticalCenter; boyut: 34; ad: (kart.modelData.simge || "") + "|dialog-information" }
                                Column { x: 56; anchors.verticalCenter: parent.verticalCenter; width: parent.width - 68
                                    Item { width: parent.width; height: 16
                                        Text { text: kart.modelData.baslik; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 13; font.weight: Font.DemiBold
                                               width: parent.width - zz.width - 6; elide: Text.ElideRight }
                                        Text { id: zz; anchors.right: parent.right
                                               text: kart.yigin ? grup.modelData.ogeler.length + " bildirim" : kabuk.goreliZaman(kart.modelData.zaman)
                                               color: Tema.metin3; font.family: Tema.yazi; font.pixelSize: 11 } }
                                    Text { text: kart.modelData.govde; visible: text !== ""; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 12
                                           width: parent.width; elide: Text.ElideRight; textFormat: Text.PlainText } }
                                MouseArea {
                                    id: km2
                                    anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                    property real basX: 0
                                    onPressed: (m) => basX = m.x
                                    onPositionChanged: (m) => { if (pressed) kart.surukle = Math.max(0, m.x - basX) }
                                    onReleased: { if (kart.surukle > 110) kabuk.gecmisSil(kart.modelData.gid); else kart.surukle = 0 }
                                    onClicked: (m) => {
                                        if (Math.abs(m.x - basX) > 6) return
                                        if (kart.yigin) { w.acikGruplar = w.acikGruplar.concat([grup.modelData.anahtar]); return }
                                        // Bildirime tıklamak gönderen uygulamayı öne getirir ve bildirimi kaldırır
                                        var id = kabuk.bildirimUygulamasi(kart.modelData.uygulama)
                                        kabuk.gecmisSil(kart.modelData.gid)
                                        if (id) { kabuk.kapat(); Sistem.uygulamaOneGetir(id, false) }
                                    }
                                }
                                // Kapat (×): üstüne gelince
                                Rectangle {
                                    x: -6; y: -6; width: 20; height: 20; radius: 10
                                    visible: (km2.containsMouse || gx.containsMouse) && !kart.yigin
                                    color: Tema.koyu ? "#5A5A5E" : "#E5E5EA"
                                    Text { anchors.centerIn: parent; text: "×"; color: Tema.metin; font.pixelSize: 14; font.family: Tema.yazi }
                                    MouseArea { id: gx; anchors.fill: parent; anchors.margins: -3; hoverEnabled: true; onClicked: kabuk.gecmisSil(kart.modelData.gid) }
                                }
                            }
                        }
                    }
                }
            }
            Text {
                visible: kabuk.gecmis.length === 0
                x: 4; text: "Bildirim yok"; color: "#D9FFFFFF"; style: Text.Raised; styleColor: "#66000000"
                font.family: Tema.yazi; font.pixelSize: 13; font.weight: Font.Medium
            }
            Item { visible: kabuk.gecmis.length > 0; width: 1; height: 4 }
            WidgetSutun { width: mcol.width; hedef: "merkez"; gorunur: merkez.visible }
        }
    }

    // ── Bugün (iPadOS / eski macOS): soldaki widget'lar; iki parmakla sol kenardan kaydırma ya da Meta+W ──
    property date bugunSaat: new Date()
    Timer { interval: 1000; running: w.p === "bugun"; repeat: true; triggeredOnStart: true; onTriggered: w.bugunSaat = new Date() }
    // Soldan koyulaşan perde: başlık ve widget'lar her duvar kâğıdında okunur kalsın
    Rectangle {
        visible: w.p === "bugun"
        width: 520; height: w.height
        opacity: bugun.opacity
        gradient: Gradient { orientation: Gradient.Horizontal
            GradientStop { position: 0; color: "#66000000" }
            GradientStop { position: 0.7; color: "#26000000" }
            GradientStop { position: 1; color: "#00000000" } }
    }
    Flickable {
        id: bugun
        visible: w.p === "bugun"
        x: 12 - kayma; y: w.ust + 4
        width: 338; height: w.height - y - 8
        contentHeight: bcol.height + 20
        boundsBehavior: Flickable.StopAtBounds
        clip: true
        property real kayma: 0
        onVisibleChanged: if (visible) { contentY = 0; kayma = 40; kayma = 0 }
        Behavior on kayma { NumberAnimation { duration: 280; easing.type: Easing.OutCubic } }
        opacity: 1 - kayma / 60
        MouseArea { width: bugun.width; height: Math.max(bugun.height, bugun.contentHeight); onPressed: (m) => { if (m.y > bcol.height + 10) kabuk.kapat() } }
        Column {
            id: bcol
            width: parent.width; spacing: 14
            Column {
                x: 4; spacing: -4
                Text { text: Qt.formatTime(w.bugunSaat, "HH:mm"); color: "white"; font.family: Tema.yazi; font.pixelSize: 64; font.weight: Font.Light
                       style: Text.Raised; styleColor: "#40000000"; font.features: { "tnum": 1 } }
                Text { text: w.bugunSaat.toLocaleDateString(Qt.locale("tr_TR"), "d MMMM dddd"); color: "#E6FFFFFF"
                       font.family: Tema.yazi; font.pixelSize: 18; font.weight: Font.Medium; style: Text.Raised; styleColor: "#40000000" }
            }
            Item { width: 1; height: 2 }
            WidgetSutun { width: bcol.width; hedef: "bugun"; gorunur: bugun.visible }
        }
    }

    // ── Widget galerisi: hedefin düzenleme kipindeki görünümü + alttaki galeri ──
    Item {
        id: galeri
        visible: w.p === "galeri"
        width: w.width; height: w.height
        readonly property string hedef: kabuk.galeriHedef
        MouseArea { anchors.fill: parent; onClicked: kabuk.kapat() }
        // Masaüstü hedefi: duvar kâğıdı ve titreyen widget'lar (simgeler bu sırada gizli)
        Image {
            visible: galeri.hedef === "masaustu"
            anchors.fill: parent
            source: visible && kabuk.duvar(kabuk.panelEkrani) ? "file://" + kabuk.duvar(kabuk.panelEkrani) : ""
            sourceSize.width: w.width
            fillMode: Image.PreserveAspectCrop
            asynchronous: true
        }
        Rectangle { anchors.fill: parent; color: galeri.hedef === "masaustu" ? "#26000000" : "#73000000" }
        MasaustuWidgetlar {
            id: galeriMasaustu
            visible: galeri.hedef === "masaustu"
            anchors.fill: parent
            ekran: kabuk.panelEkrani
            duzenleme: true
            gorunur: galeri.visible && visible
        }
        Flickable {
            id: galeriSutunKay
            visible: galeri.hedef !== "masaustu"
            x: galeri.hedef === "bugun" ? 12 : w.width - width - 12; y: w.ust + 12
            width: 338; height: w.height - y - 8
            contentHeight: galeriSutun.height + 40
            boundsBehavior: Flickable.StopAtBounds
            WidgetSutun { id: galeriSutun; y: 10; width: 338; hedef: galeri.hedef === "bugun" ? "bugun" : "merkez"; duzenleme: true; gorunur: galeri.visible && galeriSutunKay.visible }
        }
        WidgetGaleri {
            anchors.fill: parent
            sutun: galeri.hedef !== "masaustu" ? galeriSutun : null
            masaustuKatmani: galeriMasaustu
            solBos: galeri.hedef === "bugun" ? galeriSutunKay.x + galeriSutunKay.width + 24 : 24
            sagBos: galeri.hedef === "merkez" ? w.width - galeriSutunKay.x + 24 : 24
            onBitti: kabuk.kapat()
        }
    }

    // ── Widget'ı Düzenle ──
    Item {
        visible: w.p === "widget-ayar"
        width: w.width; height: w.height
        Rectangle { anchors.fill: parent; color: "#80000000" }
        WidgetAyarSayfasi {
            anchors.fill: parent
            hedef: kabuk.wdAyar.hedef; k: kabuk.wdAyar.k
            onBitti: kabuk.widgetAyarKapat()
        }
    }

    // ── Uygulamalar (eski adı Launchpad; iç adlar ve ayar anahtarları "launchpad" kaldı) ──────────────
    // Sayfalar (yatay kaydırma, alttaki noktalar, ←/→ ve tekerlek), arama, sağ tık menüsü. Simge fareyle doğrudan,
    // parmakla basılı tutunca (düzenleme kipi, sallanma) sürüklenir: simgelerin arasına bırakılınca sıra değişir, başka
    // bir simgenin üstüne bırakılınca saydam klasör olur, klasörden dışarı sürüklenince çıkar. Sıra ve klasör kuralları
    // klasor.js'te. Esc, "Bitti" ya da boş yere tık düzenlemeden çıkar.
    property bool lpDuzen: false
    readonly property var lpKlasorler: kabuk.a.mobil_klasorler || ({})      // tablet ana ekranıyla ortak
    readonly property var lpIzgara: Klasor.izgara(Sistem.uygulamalar, kabuk.a.launchpad_sira || [], lpKlasorler)
    readonly property var lpSirali: {                                       // arama için: klasördekiler dahil hepsi
        var l = []
        lpIzgara.forEach(function (x) { if (x.klasor) l = l.concat(x.uygulamalar); else l.push(x) })
        return l
    }
    readonly property var lpKlasorListesi: lpIzgara.filter(function (x) { return x.klasor === true })
    function lpKimlikler() { return lpIzgara.map(function (x) { return x.id }) }
    function lpYaz(s) {
        var sf = lpSayfalar.currentIndex
        Sistem.ayarla("mobil_klasorler", s.klasorler)
        Sistem.ayarla("launchpad_sira", s.sira)
        lpSayfalar.sayfayaDon(sf)            // liste yenilenince ilk sayfaya dönmesin
    }
    function lpBirlestir(kaynak, hedef) {
        var yeni = "klasor:" + Date.now().toString(36), eski = lpKlasorler[hedef] !== undefined
        lpYaz(Klasor.birlestir(lpKimlikler(), lpKlasorler, kaynak, hedef, yeni,
                               Klasor.klasorAdi(Sistem.uygulama(hedef), Sistem.uygulama(kaynak))))
        if (!eski) lpKlasorAc(yeni, true)
    }
    function lpKlasordenCikar(id, k) { lpYaz(Klasor.birak(lpKimlikler(), lpKlasorler, id, lpKimlikler().indexOf(k) + 1)) }

    // Açık klasör
    property string lpAcik: ""
    readonly property var lpAcikOge: { for (var i = 0; i < lpKlasorListesi.length; i++) if (lpKlasorListesi[i].id === lpAcik) return lpKlasorListesi[i]; return null }
    function lpKlasorAc(k, adlandir) {
        lpAcik = k
        if (adlandir) Qt.callLater(function () { lpAd.forceActiveFocus(); lpAd.selectAll() })
    }
    function lpKlasorKapat() { if (lpAd.activeFocus) lpAd.kaydet(); lpAcik = ""; lpAra.forceActiveFocus() }

    // Sürükleme
    property var lpSuruk: null               // sürüklenen öğe (uygulama ya da klasör)
    property int lpKaynak: -1                // ızgaradaki sırası (-1: klasörün içinden geliyor)
    property int lpHedef: -1                 // bırakılacak sıra (kaynak çıkarıldıktan sonra); -1 = yok
    property string lpAday: ""               // üstünde durulan simge: bırakınca klasör olur
    property int lpBekleyen: -1              // kısa süre durulursa lpHedef olur (simgenin ortasına giderken kaçmasın)
    property point lpParmak: Qt.point(0, 0)
    function lpSurukBasla(oge, x, y) {
        lpKaynak = lpKimlikler().indexOf(oge.id)
        lpHedef = lpKaynak; lpAday = ""; lpBekleyen = -1
        lpParmak = Qt.point(x, y)
        lpSuruk = oge
    }
    function lpSurukTasi(x, y) {
        lpParmak = Qt.point(x, y)
        var s = lpSayfalar.currentIndex, sol = (launchpad.width - launchpad.sutun * 150) / 2
        var c = Math.floor((x - sol) / 150), r = Math.floor((y - lpSayfalar.y) / 140)
        if (c < 0 || c >= launchpad.sutun || r < 0 || r >= launchpad.satir) { lpAday = ""; lpBekle.stop(); return }
        var g = s * launchpad.sayfaBoyu + r * launchpad.sutun + c
        var dx = x - (sol + c * 150 + 75), dy = y - (lpSayfalar.y + r * 140 + 50)
        if (!lpSuruk.klasor && Math.abs(dx) < 32 && Math.abs(dy) < 32) {
            for (var i = 0; i < lpIzgara.length; i++)
                if (i !== lpKaynak && lpGorunen(i) === g) { lpAday = lpIzgara[i].id; lpBekle.stop(); return }
        }
        lpAday = ""
        g = Math.min(g, lpIzgara.length - (lpKaynak >= 0 ? 1 : 0))
        if (g === lpHedef) lpBekle.stop()
        else if (g !== lpBekleyen || !lpBekle.running) { lpBekleyen = g; lpBekle.restart() }
    }
    Timer { id: lpBekle; interval: 180; onTriggered: w.lpHedef = w.lpBekleyen }
    // Sürüklerken öğenin görünen yeri: kaynağın yeri kapanır, hedefte boşluk açılır
    function lpGorunen(g) {
        if (!lpSuruk) return g
        var gg = lpKaynak >= 0 && g > lpKaynak ? g - 1 : g
        return lpHedef >= 0 && gg >= lpHedef ? gg + 1 : gg
    }
    function lpSurukSifirla() { lpBekle.stop(); lpSuruk = null; lpKaynak = -1; lpHedef = -1; lpAday = ""; lpBekleyen = -1 }
    // Fare bırakılınca (olay bittikten sonra: sıra değişince simgeler yeniden kurulur)
    function lpBirak() {
        if (!lpSuruk) return
        var o = lpSuruk, aday = lpAday, hedef = lpBekle.running ? lpBekleyen : lpHedef, kaynak = lpKaynak
        lpSurukSifirla()
        lpAcik = ""                          // klasörden dışarı sürüklendiyse klasör kapanır
        if (aday) lpBirlestir(o.id, aday)
        else if (hedef >= 0 && hedef !== kaynak) lpYaz(Klasor.birak(lpKimlikler(), lpKlasorler, o.id, hedef))
    }
    // Kenarda bekleyince sayfa çevrilir
    Timer {
        interval: 650; repeat: true
        running: w.lpSuruk !== null && (w.lpParmak.x < 60 || w.lpParmak.x > w.width - 60)
        onTriggered: if (w.lpParmak.x < 60) lpSayfalar.decrementCurrentIndex(); else lpSayfalar.incrementCurrentIndex()
    }

    function lpMenu(oge, klasorde, x, y) {
        var id = oge.id
        if (oge.klasor) {
            menu.goster(x, y, [{ yazi: "Aç", eylem: function () { w.lpKlasorAc(id, false) } },
                               { yazi: "Yeniden Adlandır", eylem: function () { w.lpKlasorAc(id, true) } },
                               { ayrac: true },
                               { yazi: "Klasörü Dağıt", eylem: function () { w.lpYaz(Klasor.dagit(w.lpKimlikler(), w.lpKlasorler, id)) } }])
            return
        }
        var sabit = kabuk.dockListe.slice(), var_ = sabit.indexOf(id) >= 0
        var hedefler = lpKlasorListesi.filter(function (k) { return k.id !== klasorde })
            .map(function (k) { return { yazi: k.ad, eylem: function () { w.lpBirlestir(id, k.id) } } })
        var l = [{ yazi: "Aç", eylem: function () { Sistem.baslat(id); kabuk.kapat() } },
                 { yazi: var_ ? "Dock'tan Kaldır" : "Dock'a Ekle", eylem: function () { if (var_) sabit.splice(sabit.indexOf(id), 1); else sabit.push(id); Sistem.ayarla(kabuk.dockAnahtar, sabit) } },
                 { yazi: "Masaüstüne Ekle", eylem: function () { Sistem.masaustuneEkle(id) } },
                 { yazi: "Uygulama Ayrıntıları", eylem: function () { Sistem.uygulamaAyrintisi(id); kabuk.kapat() } },
                 { ayrac: true }]
        if (hedefler.length) l.push({ yazi: "Klasöre Taşı", alt: hedefler })
        if (klasorde) l.push({ yazi: "Klasörden Çıkar", eylem: function () { w.lpKlasordenCikar(id, klasorde) } })
        else l.push({ yazi: "Simgeleri Düzenle", eylem: function () { w.lpDuzen = true } },
                    { yazi: "Alfabetik Sırala", devre: !(kabuk.a.launchpad_sira || []).length, eylem: function () { Sistem.ayarla("launchpad_sira", []) } })
        menu.goster(x, y, l)
    }

    // Izgaradaki öğe: uygulama ya da saydam klasör. klasorde: açık klasörün içindeyse onun kimliği
    component LpOge: Item {
        id: lpo
        property var oge: ({})
        property int sira: 0
        property string klasorde: ""
        width: 150; height: 140
        Accessible.role: Accessible.Button
        Accessible.name: (oge.klasor ? "Klasör: " : "") + (oge.ad || "")
        Accessible.onPressAction: ac()
        function ac() { if (oge.klasor) w.lpKlasorAc(oge.id, false); else { Sistem.baslat(oge.id); kabuk.kapat() } }
        Item {
            width: parent.width; height: parent.height
            opacity: w.lpSuruk && w.lpSuruk.id === lpo.oge.id ? 0 : 1
            // Sallanma (düzenleme kipi)
            SequentialAnimation on rotation {
                running: w.lpDuzen && !Tema.azHareket
                loops: Animation.Infinite
                alwaysRunToEnd: true
                NumberAnimation { to: -2; duration: 110 + (lpo.sira % 3) * 15; easing.type: Easing.InOutSine }
                NumberAnimation { to: 2; duration: 110 + (lpo.sira % 3) * 15; easing.type: Easing.InOutSine }
                NumberAnimation { to: 0; duration: 60 }
            }
            LpSimge { id: lps; anchors.horizontalCenter: parent.horizontalCenter; y: 10; oge: lpo.oge
                      aday: w.lpAday !== "" && w.lpAday === lpo.oge.id && lpo.klasorde === ""
                      scale: aday ? 1.12 : lpm.pressed && !w.lpDuzen ? 0.9 : 1
                      Behavior on scale { NumberAnimation { duration: Tema.sure(90) } } }
            Text { anchors.horizontalCenter: parent.horizontalCenter; anchors.top: lps.bottom; anchors.topMargin: 8; width: parent.width - 16
                   text: lpo.oge.ad || ""; textFormat: Text.PlainText; color: "white"; horizontalAlignment: Text.AlignHCenter; elide: Text.ElideRight
                   font.family: Tema.yazi; font.pixelSize: 13; style: Text.Raised; styleColor: "#80000000" }
            // Rozet (okunmamış, güncelleme…): Dock'takiyle aynı — sağ üstte kırmızı yuvarlak, 99+; klasörde toplam
            Rectangle {
                readonly property int sayi: {
                    var r = Sistem.rozetler || {}, t = 0
                    ;(lpo.oge.klasor ? lpo.oge.uygulamalar : [lpo.oge]).forEach(function (u) { if (r[u.id] && r[u.id].sayi > 0) t += r[u.id].sayi })
                    return t
                }
                visible: sayi > 0
                x: lps.x + lps.width - width * 0.75; y: lps.y - 6
                width: Math.max(height, lpRozet.implicitWidth + 12); height: 28; radius: height / 2
                color: "#FF3B30"; border.width: 1; border.color: "#33000000"
                Text { id: lpRozet; anchors.centerIn: parent; text: parent.sayi > 99 ? "99+" : String(parent.sayi)
                       color: "white"; font.family: Tema.yazi; font.pixelSize: 16; font.weight: Font.DemiBold; font.features: { "tnum": 1 } }
            }
        }
        MouseArea {
            id: lpm
            anchors.fill: parent
            acceptedButtons: Qt.LeftButton | Qt.RightButton
            cursorShape: w.lpDuzen ? Qt.OpenHandCursor : Qt.PointingHandCursor
            pressAndHoldInterval: 550
            // Fareyle doğrudan sürüklenir; parmakla kaydırma sayfa çevirir, sürükleme basılı tutunca başlar
            property bool fare: false
            property bool suruklendi: false
            property point bas: Qt.point(0, 0)
            preventStealing: fare || w.lpDuzen
            onPressed: (m) => { fare = m.source === Qt.MouseEventNotSynthesized; suruklendi = false; bas = Qt.point(m.x, m.y) }
            onPressAndHold: if (!launchpad.aramada && !suruklendi) w.lpDuzen = true
            onPositionChanged: (m) => {
                if (!(m.buttons & Qt.LeftButton) || launchpad.aramada) return
                var q = mapToItem(launchpad, m.x, m.y)
                if (!suruklendi) {
                    if (!(fare || w.lpDuzen) || Math.abs(m.x - bas.x) + Math.abs(m.y - bas.y) < 12) return
                    suruklendi = true
                    w.lpSurukBasla(lpo.oge, q.x, q.y)
                }
                w.lpSurukTasi(q.x, q.y)
            }
            onReleased: if (suruklendi) Qt.callLater(w.lpBirak)
            onCanceled: if (suruklendi) w.lpSurukSifirla()
            onClicked: (m) => {
                if (suruklendi) return
                if (m.button === Qt.RightButton) { var p = mapToItem(null, m.x, m.y); w.lpMenu(lpo.oge, lpo.klasorde, p.x, p.y); return }
                if (w.lpDuzen && !lpo.oge.klasor) return
                lpo.ac()
            }
        }
    }
    // Simge: uygulama ya da içindekilerin küçük simgeleriyle saydam klasör; aday: üstüne bırakılınca klasör olacak
    component LpSimge: Item {
        id: lpi
        property var oge: ({})
        property bool aday: false
        width: 80; height: 80
        Rectangle {
            anchors.fill: parent; anchors.margins: lpi.aday && !lpi.oge.klasor ? -8 : 0
            visible: lpi.oge.klasor === true || lpi.aday
            radius: 19; color: lpi.aday ? "#66FFFFFF" : "#38FFFFFF"; border.color: "#40FFFFFF"
        }
        Grid {
            visible: lpi.oge.klasor === true
            readonly property bool az: !!lpi.oge.uygulamalar && lpi.oge.uygulamalar.length <= 4
            x: 11; y: 11; columns: az ? 2 : 3; spacing: az ? 4 : 5
            Repeater {
                model: lpi.oge.klasor ? lpi.oge.uygulamalar.slice(0, 9) : []
                delegate: UygSimge { required property var modelData; plaka: true; boyut: lpi.oge.uygulamalar.length <= 4 ? 27 : 16; ad: modelData.simge }
            }
        }
        UygSimge { visible: lpi.oge.klasor !== true; anchors.fill: parent; plaka: true; boyut: 80; ad: lpi.oge.simge || "" }
    }

    Rectangle {
        id: launchpad
        visible: opacity > 0
        opacity: w.p === "launchpad" ? 1 : 0
        onVisibleChanged: if (!visible) { w.lpDuzen = false; w.lpAcik = ""; w.lpSurukSifirla(); lpSayfalar.currentIndex = 0 }
        Behavior on opacity { NumberAnimation { duration: Tema.sure(220); easing.type: Easing.OutCubic } }
        anchors.fill: parent
        color: "#B3101012"
        scale: w.p === "launchpad" || Tema.azHareket ? 1 : 1.06
        Behavior on scale { NumberAnimation { duration: Tema.sure(220); easing.type: Easing.OutCubic } }
        MouseArea { anchors.fill: parent; onClicked: { if (w.lpDuzen) w.lpDuzen = false; else kabuk.kapat() } }
        readonly property bool aramada: lpAra.text.trim() !== ""
        readonly property var bulunan: {
            var q = lpAra.text.trim().toLocaleLowerCase("tr")
            if (!q) return []
            return w.uygAra(w.lpSirali, q)
        }
        // Izgara: ekrana göre sütun / satır; bir sayfaya sığan simge sayısı
        readonly property int sutun: Math.max(4, Math.min(8, Math.floor((width - 160) / 150)))
        readonly property int satir: Math.max(2, Math.min(5, Math.floor((height - 260 - kabuk.dockBoyut) / 140)))
        readonly property int sayfaBoyu: sutun * satir
        readonly property var sayfalar: {
            var l = aramada ? bulunan : w.lpIzgara, s = []
            for (var i = 0; i < l.length; i += sayfaBoyu) s.push(l.slice(i, i + sayfaBoyu))
            return s.length ? s : [[]]
        }
        Item {
            id: lpIcerik
            anchors.fill: parent
            // Açık klasörün arkasında soluklaşır (klasörden dışarı sürüklerken geri gelir)
            opacity: w.lpAcikOge && !w.lpSuruk ? 0.25 : 1
            Behavior on opacity { NumberAnimation { duration: Tema.sure(150) } }
            Alan {
                id: lpAra
                anchors.horizontalCenter: parent.horizontalCenter; y: 60
                width: 260; simge: Tema.i.ara; placeholderText: "Ara"
                color: "white"
                background: Rectangle { radius: 8; color: "#33FFFFFF"; border.color: lpAra.activeFocus ? "#80FFFFFF" : "#40FFFFFF"
                    Simge { kod: Tema.i.ara; x: 9; anchors.verticalCenter: parent.verticalCenter; boyut: 15; color: "#C0FFFFFF" } }
                placeholderTextColor: "#A0FFFFFF"
                onTextChanged: { lpSayfalar.currentIndex = 0; w.lpDuzen = false; w.lpAcik = "" }
                Keys.onEscapePressed: { if (w.lpAcik) w.lpKlasorKapat(); else if (w.lpDuzen) w.lpDuzen = false; else if (text) text = ""; else kabuk.kapat() }
                Keys.onLeftPressed: (e) => { if (!text) lpSayfalar.decrementCurrentIndex(); else e.accepted = false }
                Keys.onRightPressed: (e) => { if (!text) lpSayfalar.incrementCurrentIndex(); else e.accepted = false }
                onAccepted: if (launchpad.bulunan.length > 0) { Sistem.baslat(launchpad.bulunan[0].id); kabuk.kapat() }
            }
            // Düzenleme kipinde "Bitti"
            Rectangle {
                visible: w.lpDuzen
                anchors.right: parent.right; anchors.rightMargin: 40; y: 60
                width: bty.implicitWidth + 28; height: 30; radius: 15; color: btm.containsMouse ? "#59FFFFFF" : "#40FFFFFF"
                Text { id: bty; anchors.centerIn: parent; text: "Bitti"; color: "white"; font.family: Tema.yazi; font.pixelSize: 13; font.weight: Font.DemiBold }
                MouseArea { id: btm; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: w.lpDuzen = false }
            }
            Text {
                visible: launchpad.aramada && launchpad.bulunan.length === 0
                anchors.centerIn: parent; text: "Sonuç yok"; color: "#C0FFFFFF"; font.family: Tema.yazi; font.pixelSize: 18
            }
            ListView {
                id: lpSayfalar
                anchors.top: lpAra.bottom; anchors.topMargin: 40
                anchors.bottom: lpNoktalar.top; anchors.bottomMargin: 20
                anchors.left: parent.left; anchors.right: parent.right
                orientation: ListView.Horizontal
                snapMode: ListView.SnapOneItem
                highlightRangeMode: ListView.StrictlyEnforceRange
                highlightMoveDuration: Tema.sure(320)
                boundsBehavior: Flickable.StopAtBounds
                interactive: !w.lpSuruk
                cacheBuffer: Math.max(0, width * launchpad.sayfalar.length)      // sürüklenen simgenin sayfası silinmesin
                clip: true
                model: launchpad.sayfalar
                function sayfayaDon(s) {
                    forceLayout()
                    s = Math.max(0, Math.min(s, count - 1))
                    currentIndex = s
                    positionViewAtIndex(s, ListView.SnapPosition)
                }
                // Fare tekerleği / dokunmatik yüzey: sayfa değiştir
                WheelHandler {
                    property real birikim: 0
                    onWheel: (e) => {
                        birikim += (Math.abs(e.angleDelta.x) > Math.abs(e.angleDelta.y) ? -e.angleDelta.x : -e.angleDelta.y)
                        if (birikim > 120) { lpSayfalar.incrementCurrentIndex(); birikim = 0 }
                        else if (birikim < -120) { lpSayfalar.decrementCurrentIndex(); birikim = 0 }
                    }
                }
                delegate: Item {
                    id: sayfa
                    required property var modelData
                    required property int index
                    width: lpSayfalar.width; height: lpSayfalar.height
                    // Arama sonucu az olunca ortalanır
                    readonly property int sut: launchpad.aramada ? Math.max(1, Math.min(launchpad.sutun, modelData.length)) : launchpad.sutun
                    readonly property real sol: (width - sut * 150) / 2
                    Repeater {
                        model: sayfa.modelData
                        delegate: LpOge {
                            required property var modelData
                            required property int index
                            oge: modelData; sira: index
                            // Sürüklerken yer açılır; başka sayfaya kayan öğe o sayfanın yerinde çizilir
                            readonly property int yer: launchpad.aramada ? index : w.lpGorunen(sayfa.index * launchpad.sayfaBoyu + index) - sayfa.index * launchpad.sayfaBoyu
                            readonly property int sf: Math.floor(yer / launchpad.sayfaBoyu)
                            readonly property int ic: yer - sf * launchpad.sayfaBoyu
                            x: sf * sayfa.width + sayfa.sol + (ic % sayfa.sut) * 150
                            y: Math.floor(ic / sayfa.sut) * 140
                            Behavior on x { enabled: w.lpSuruk !== null; NumberAnimation { duration: Tema.sure(180); easing.type: Easing.OutCubic } }
                            Behavior on y { enabled: w.lpSuruk !== null; NumberAnimation { duration: Tema.sure(180); easing.type: Easing.OutCubic } }
                        }
                    }
                }
            }
            // Sayfa noktaları
            Row {
                id: lpNoktalar
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.bottom: parent.bottom; anchors.bottomMargin: kabuk.dockBoyut + 40
                spacing: 10
                opacity: launchpad.sayfalar.length > 1 ? 1 : 0
                height: 10
                Repeater {
                    model: launchpad.sayfalar.length
                    delegate: Rectangle {
                        required property int index
                        width: 8; height: 8; radius: 4
                        color: index === lpSayfalar.currentIndex ? "white" : "#66FFFFFF"
                        Behavior on color { ColorAnimation { duration: Tema.sure(150) } }
                        MouseArea { anchors.fill: parent; anchors.margins: -5; cursorShape: Qt.PointingHandCursor; onClicked: lpSayfalar.currentIndex = index }
                    }
                }
            }
        }
        // Açık klasör: dışarı sürüklenirken görünmez olur ama yerinde durur (fareyi içindeki simge tutuyor)
        Item {
            anchors.fill: parent
            visible: w.lpAcikOge !== null
            opacity: w.lpSuruk ? 0 : 1
            MouseArea { anchors.fill: parent; onClicked: w.lpKlasorKapat(); onWheel: (e) => { e.accepted = true } }
            Rectangle {
                id: lpPanel
                readonly property int adet: w.lpAcikOge ? w.lpAcikOge.uygulamalar.length : 0
                readonly property int sut: Math.max(2, Math.min(4, launchpad.sutun, adet))
                readonly property int sat: Math.ceil(adet / sut)
                width: sut * 150 + 40; height: Math.min(sat * 140 + 30, launchpad.height - 320)
                anchors.centerIn: parent
                radius: 28; color: "#38FFFFFF"; border.color: "#40FFFFFF"
                MouseArea { anchors.fill: parent }
                Flickable {
                    anchors.fill: parent; anchors.margins: 20; anchors.bottomMargin: 10
                    contentHeight: lpPanel.sat * 140; clip: contentHeight > height
                    interactive: contentHeight > height && !w.lpSuruk
                    Grid {
                        columns: lpPanel.sut
                        Repeater {
                            model: w.lpAcikOge ? w.lpAcikOge.uygulamalar : []
                            delegate: LpOge { required property var modelData; required property int index
                                              oge: modelData; sira: index; klasorde: w.lpAcik }
                        }
                    }
                }
            }
            C.TextField {
                id: lpAd
                anchors.horizontalCenter: parent.horizontalCenter
                y: lpPanel.y - height - 14; width: 360
                horizontalAlignment: TextInput.AlignHCenter
                text: w.lpAcikOge ? w.lpAcikOge.ad : ""
                maximumLength: 40; selectByMouse: true
                color: "white"; selectionColor: Tema.secim; font.family: Tema.yazi; font.pixelSize: 24; font.weight: Font.DemiBold
                Accessible.name: "Klasör adı"
                background: Rectangle { radius: 9; color: lpAd.activeFocus ? "#40FFFFFF" : lpAd.hovered ? "#22FFFFFF" : "transparent" }
                function kaydet() {
                    var ad = text.trim(), o = w.lpAcikOge
                    if (o && ad && ad !== o.ad) Sistem.ayarla("mobil_klasorler", Klasor.adlandir(w.lpKlasorler, o.id, ad))
                    text = Qt.binding(function () { return w.lpAcikOge ? w.lpAcikOge.ad : "" })
                }
                onAccepted: { kaydet(); lpAra.forceActiveFocus() }
                onActiveFocusChanged: if (!activeFocus) kaydet()
                Keys.onEscapePressed: w.lpKlasorKapat()
            }
        }
        // Sürüklenen simge
        LpSimge {
            visible: w.lpSuruk !== null
            oge: w.lpSuruk || ({})
            x: w.lpParmak.x - 40; y: w.lpParmak.y - 40
            scale: w.lpAday ? 0.7 : 1.05
            Behavior on scale { NumberAnimation { duration: Tema.sure(120) } }
        }
    }

    // ── Spotlight ─────────────────────────────────────────────
    property var spSonuc: {
        var q = spAra.text.trim()
        if (!q) return []
        var l = []
        // Hesap makinesi
        if (/^[\d\s+\-*/().,%^]+$/.test(q) && /\d/.test(q) && /[+\-*/^%]/.test(q)) {
            try { var s = Function('"use strict"; return (' + q.replace(/,/g, ".").replace(/\^/g, "**") + ')')()
                  if (isFinite(s)) l.push({ tur: "hesap", ad: String(Math.round(s * 1e10) / 1e10).replace(".", ","), alt: q + " =", kod: Tema.i.hesap }) } catch (e) {}
        }
        var bd = w.birimCevir(q)
        if (bd) l.push(bd)
        var k = q.toLocaleLowerCase("tr")
        var u = w.uygAra(Sistem.uygulamalar, k)
        u = u.concat(Sistem.uygulamalar.filter(function (x) { return w.uygPuan(x, k) < 0 && x.id.toLowerCase().indexOf(k) >= 0 }))
        for (var i = 0; i < u.length && l.length < 8; i++)
            l.push({ tur: "uyg", ad: u[i].ad, alt: "Uygulama", simge: u[i].simge, id: u[i].id })
        var ayarlar = [["Wi‑Fi", "wifi"], ["Bluetooth", "bluetooth"], ["Ses", "ses"], ["Ekran", "ekran"], ["Duvar Kâğıdı", "duvar"],
                       ["Görünüm", "gorunum"], ["Dock", "dock"], ["Klavye", "klavye"], ["Tarih ve Saat", "saat"], ["Kullanıcılar", "kullanici"],
                       ["Pil", "pil"], ["Bildirimler", "bildirim"], ["Gizlilik ve Güvenlik", "gizlilik"], ["Yazılım Güncelleme", "guncelleme"],
                       ["Hakkında", "hakkinda"], ["Depolama", "depolama"], ["Fare ve Dokunmatik Yüzey", "fare"], ["Erişilebilirlik", "erisim"]]
        // Donanıma göre: Wi‑Fi / Bluetooth / Ses yalnız aygıtı varsa; pilsiz bilgisayarda "Güç", dokunmatik yüzeysizde "Fare"
        var dd = Sistem.durum
        ayarlar = ayarlar.filter(function (a) {
            return !(a[1] === "wifi" && !dd.wifiVar) && !(a[1] === "bluetooth" && !dd.btVar)
                && !(a[1] === "ses" && dd.sesVar === false && dd.mikrofonVar !== true)
        }).map(function (a) {
            if (a[1] === "pil" && !(dd.pil >= 0)) return ["Güç", "pil"]
            if (a[1] === "fare" && dd.dokunmatikVar !== true) return ["Fare", "fare"]
            return a
        })
        for (var j = 0; j < ayarlar.length; j++)
            if (ayarlar[j][0].toLocaleLowerCase("tr").indexOf(k) >= 0) l.push({ tur: "ayar", ad: ayarlar[j][0], alt: "Sistem Ayarları", simge: "angora-ayarlar", id: ayarlar[j][1] })
        var dosyalar = Sistem.dosyaAra(q)
        for (var m = 0; m < dosyalar.length; m++) l.push({ tur: "dosya", ad: dosyalar[m].ad, alt: dosyalar[m].konum, simge: dosyalar[m].simge, id: dosyalar[m].yol })
        var t = w.tarayici
        l.push({ tur: "web", ad: "“" + q + "” için web'de ara", alt: t.ad || "Web", simge: t.simge || "", kod: t.simge ? 0 : Tema.i.ara, id: q })
        return l
    }
    // Birim dönüştürme (çevrimdışı, sabit katsayılar): "5 km mil", "100 f c", "3 kg to lb", "2 saat dakika"
    // Kur dönüştürme yok: güncel kur verisi olmadan uydurma sonuç gösterilmez.
    readonly property var birimler: ({
        uzunluk: { mm: 0.001, cm: 0.01, m: 1, km: 1000, inc: 0.0254, in: 0.0254, ft: 0.3048, fit: 0.3048, ayak: 0.3048,
                   yd: 0.9144, yarda: 0.9144, mil: 1609.344, mi: 1609.344, deniz_mili: 1852, nmi: 1852, metre: 1, kilometre: 1000,
                   santimetre: 0.01, milimetre: 0.001 },
        kutle: { mg: 1e-6, g: 0.001, gr: 0.001, gram: 0.001, kg: 1, kilo: 1, kilogram: 1, ton: 1000, t: 1000,
                 lb: 0.45359237, lbs: 0.45359237, pound: 0.45359237, libre: 0.45359237, oz: 0.028349523, ons: 0.028349523 },
        hacim: { ml: 0.001, cl: 0.01, dl: 0.1, l: 1, lt: 1, litre: 1, m3: 1000, gal: 3.785411784, galon: 3.785411784,
                 floz: 0.0295735296, bardak: 0.2365882365, cup: 0.2365882365 },
        sure: { ms: 0.001, sn: 1, s: 1, saniye: 1, dk: 60, dakika: 60, min: 60, sa: 3600, saat: 3600, h: 3600, gun: 86400, gün: 86400,
                hafta: 604800, ay: 2629800, yil: 31557600, yıl: 31557600 },
        veri: { b: 1, bayt: 1, kb: 1000, mb: 1e6, gb: 1e9, tb: 1e12, kib: 1024, mib: 1048576, gib: 1073741824, tib: 1099511627776 },
        hiz: { "km/sa": 1 / 3.6, "kmh": 1 / 3.6, "km/h": 1 / 3.6, "m/s": 1, "mph": 0.44704, "knot": 0.514444, "deniz_mili/sa": 0.514444 },
        alan: { m2: 1, km2: 1e6, cm2: 1e-4, ha: 1e4, hektar: 1e4, dekar: 1000, donum: 1000, dönüm: 1000, acre: 4046.8564224, ft2: 0.09290304 }
    })
    // Uygulama araması: adı aranan sözle başlayan önce, sonra sözcük başı, ad içi, anahtar sözcük (-1: eşleşmez)
    function uygPuan(u, k) {
        var ad = u.ad.toLocaleLowerCase("tr")
        return ad.indexOf(k) === 0 ? 0 : ad.indexOf(" " + k) >= 0 ? 1 : ad.indexOf(k) >= 0 ? 2
             : (u.anahtar || "").toLocaleLowerCase("tr").indexOf(k) >= 0 ? 3 : -1
    }
    function uygAra(liste, k) {
        return liste.map(function (u, i) { return { u: u, i: i, p: uygPuan(u, k) } }).filter(function (x) { return x.p >= 0 })
            .sort(function (a, b) { return a.p - b.p || a.i - b.i }).map(function (x) { return x.u })
    }
    function birimCevir(q) {
        var m = q.toLocaleLowerCase("tr").replace(/\s+(?:to|in|ise|kaç|kac|=|->|→)\s+/, " ").replace(/\s+/g, " ")
                 .match(/^(-?[\d.,]+)\s*([a-zçğıöşü°\/0-9_]+?)\s+([a-zçğıöşü°\/0-9_']+)$/)
        if (!m) return null
        var n = parseFloat(m[1].replace(/\./g, m[1].indexOf(",") >= 0 ? "" : ".").replace(",", "."))
        if (!isFinite(n)) return null
        var a = m[2], b = m[3].replace(/'.*$/, "")
        // Türkçe yönelme eki ("mile", "litreye"): birim bulunamazsa ek atılıp yeniden denenir
        var bilinir = function (x) { for (var t in birimler) if (birimler[t][x] !== undefined) return true; return /^(°?[cfk]|santigrat|celsius|fahrenheit|kelvin)$/.test(x) }
        if (!bilinir(b)) { var kok = b.replace(/(ye|ya|ne|na|e|a)$/, ""); if (bilinir(kok)) b = kok }
        var sicak = { c: "c", "°c": "c", santigrat: "c", celsius: "c", f: "f", "°f": "f", fahrenheit: "f", k: "k", kelvin: "k" }
        var sonuc = null, birimAdi = b
        if (sicak[a] && sicak[b]) {
            var c = sicak[a] === "c" ? n : sicak[a] === "f" ? (n - 32) * 5 / 9 : n - 273.15
            sonuc = sicak[b] === "c" ? c : sicak[b] === "f" ? c * 9 / 5 + 32 : c + 273.15
            birimAdi = sicak[b] === "k" ? "K" : "°" + sicak[b].toUpperCase()
        } else {
            for (var t in birimler) {
                var tab = birimler[t]
                if (tab[a] !== undefined && tab[b] !== undefined) { sonuc = n * tab[a] / tab[b]; break }
            }
        }
        if (sonuc === null) return null
        var yaz = Number(sonuc.toPrecision(10)).toLocaleString(Qt.locale("tr_TR"), "f", Math.abs(sonuc) >= 100 ? 2 : 4).replace(/,?0+$/, "")
        return { tur: "hesap", ad: yaz + " " + birimAdi, alt: m[1] + " " + a + " =", kod: Tema.i.hesap }
    }
    property int spSecili: 0
    // Varsayılan tarayıcı (xdg-settings): Spotlight açılınca okunur (onPChanged)
    property var tarayici: ({ ad: "", simge: "" })
    function spCalistir(s) {
        if (!s) return
        if (s.tur === "uyg") Sistem.baslat(s.id)
        else if (s.tur === "ayar") Sistem.ayarlariAc(s.id)
        else if (s.tur === "dosya") Dosya.ac(s.id)
        else if (s.tur === "web") Sistem.ac("https://duckduckgo.com/?q=" + encodeURIComponent(s.id))
        else if (s.tur === "hesap") Sistem.panoyaYaz(s.ad)
        kabuk.kapat()
    }
    // Meta+Enter / Ctrl+Enter (macOS Cmd+Enter): dosyanın bulunduğu klasörü aç
    function spKonumAc(s) {
        if (!s || s.tur !== "dosya") return false
        Sistem.calistir(["angora-dosyalar", s.id.substring(0, s.id.lastIndexOf("/")) || "/"])
        kabuk.kapat()
        return true
    }
    Cam {
        visible: w.p === "spotlight"
        anchors.horizontalCenter: parent.horizontalCenter
        y: w.height * 0.22
        width: 640; height: 56 + (w.spSonuc.length ? spListe.contentHeight + 12 : 0)
        radius: 14
        MouseArea { anchors.fill: parent }
        Simge { x: 18; y: 16; kod: Tema.i.ara; boyut: 24; color: Tema.metin2 }
        C.TextField {
            id: spAra
            x: 52; y: 8; width: parent.width - 64; height: 40
            background: null; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 22
            placeholderText: "Spotlight'ta Ara"; placeholderTextColor: Tema.metin3
            onTextChanged: w.spSecili = 0
            Keys.onEscapePressed: kabuk.kapat()
            Keys.onDownPressed: w.spSecili = Math.min(w.spSecili + 1, w.spSonuc.length - 1)
            Keys.onUpPressed: w.spSecili = Math.max(w.spSecili - 1, 0)
            Keys.onPressed: (e) => {
                if ((e.key === Qt.Key_Return || e.key === Qt.Key_Enter) && (e.modifiers & (Qt.MetaModifier | Qt.ControlModifier))) {
                    w.spKonumAc(w.spSonuc[w.spSecili]); e.accepted = true
                } else if (e.key === Qt.Key_Tab) { w.spSecili = (w.spSecili + 1) % Math.max(1, w.spSonuc.length); e.accepted = true }
            }
            onAccepted: w.spCalistir(w.spSonuc[w.spSecili])
        }
        Rectangle { visible: w.spSonuc.length > 0; y: 56; width: parent.width; height: 1; color: Tema.cizgi }
        ListView {
            id: spListe
            x: 6; y: 62; width: parent.width - 12; height: contentHeight
            interactive: false
            model: w.spSonuc
            delegate: Rectangle {
                required property var modelData
                required property int index
                width: spListe.width; height: 40; radius: 8
                color: index === w.spSecili ? Tema.vurgu : "transparent"
                UygSimge { visible: !modelData.kod; x: 8; anchors.verticalCenter: parent.verticalCenter; boyut: 28; plaka: modelData.tur === "uyg"; ad: modelData.kod ? "" : modelData.simge }
                Simge { visible: !!modelData.kod; x: 8; width: 28; height: 28; anchors.verticalCenter: parent.verticalCenter; kod: modelData.kod || 0; boyut: 22
                        color: index === w.spSecili ? "white" : Tema.metin2 }
                Text { x: 46; anchors.verticalCenter: parent.verticalCenter; text: modelData.ad; color: index === w.spSecili ? "white" : Tema.metin
                       font.family: Tema.yazi; font.pixelSize: 14; width: parent.width - 220; elide: Text.ElideRight }
                Text { anchors.right: parent.right; anchors.rightMargin: 12; anchors.verticalCenter: parent.verticalCenter; text: modelData.alt
                       color: index === w.spSecili ? "#D0FFFFFF" : Tema.metin2; font.family: Tema.yazi; font.pixelSize: 12; width: 160; horizontalAlignment: Text.AlignRight; elide: Text.ElideMiddle }
                MouseArea { anchors.fill: parent; hoverEnabled: true; onEntered: w.spSecili = index; onClicked: w.spCalistir(modelData) }
            }
        }
    }

    // Menüden açılan sorular: menü kapanınca katman görünür kalsın diye "soru" paneline geçilir.
    function sor(b, m, onay, fn, sec) { kabuk.panel = "soru"; gucSor.soru(b, m, onay, fn, sec) }
    Iletisim { id: gucSor; onClosed: if (kabuk.panel === "soru") kabuk.kapat() }
}
